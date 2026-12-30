#include "ExtraSensors.h"

#include <Wire.h>

#include "Config.h"
#include "ExtraLogic.h"

namespace {
Preferences *g_prefs = nullptr;
float g_soilDry = SOIL_ADC_DRY, g_soilWet = SOIL_ADC_WET;
bool g_drySet = false, g_wetSet = false;
extra::SoilProbe g_probe;
extra::WaterGuard g_guard;
bool g_guardOn = true;
float g_tankEmpty = 100.0f, g_tankFull = 25.0f;
bool g_emptySet = false, g_fullSet = false;

float g_soilRaw = NAN, g_soilPct = NAN;
bool g_soilPresent = false;
float g_dist[5] = {NAN, NAN, NAN, NAN, NAN};
uint8_t g_distIdx = 0;
float g_distMed = NAN;
uint32_t g_distLastGoodMs = 0;
float g_lux = NAN, g_vbus = NAN;
bool g_vemlOk = false, g_inaOk = false;
uint32_t g_lastMs = 0, g_lastSlowMs = 0;

constexpr uint8_t VEML_ADDR = 0x10, INA_ADDR = 0x40;

bool i2cWrite16(uint8_t addr, uint8_t reg, uint16_t v, bool lsbFirst) {
  Wire.beginTransmission(addr);
  Wire.write(reg);
  if (lsbFirst) { Wire.write(v & 0xFF); Wire.write(v >> 8); }
  else { Wire.write(v >> 8); Wire.write(v & 0xFF); }
  return Wire.endTransmission() == 0;
}

bool i2cRead16(uint8_t addr, uint8_t reg, bool lsbFirst, uint16_t &out) {
  Wire.beginTransmission(addr);
  Wire.write(reg);
  if (Wire.endTransmission(false) != 0) return false;
  if (Wire.requestFrom((int)addr, 2) != 2) return false;
  const uint8_t a = Wire.read(), b = Wire.read();
  out = lsbFirst ? (uint16_t)(a | (b << 8)) : (uint16_t)((a << 8) | b);
  return true;
}

void readSoil() {
  if (SOIL_SENSOR_ADC_PIN < 0) return;
  if (SOIL_POWER_PIN >= 0) { digitalWrite(SOIL_POWER_PIN, HIGH); delay(30); }  // จ่ายไฟเฉพาะตอนอ่าน ถนอมขาโลหะ
  uint32_t sum = 0;
  for (int i = 0; i < 8; i++) { sum += analogRead(SOIL_SENSOR_ADC_PIN); delayMicroseconds(200); }
  if (SOIL_POWER_PIN >= 0) digitalWrite(SOIL_POWER_PIN, LOW);
  g_soilRaw = sum / 8.0f;
  g_soilPresent = extra::soilRawPlausible(g_soilRaw);
  if (!g_soilPresent) { g_probe.reset(); g_soilPct = NAN; return; }
  switch (g_probe.feed(g_soilRaw, extra::SoilProbe::openLevel(g_drySet ? g_soilDry : NAN))) {
    case extra::SoilProbe::OPEN: g_soilPct = NAN; break;
    case extra::SoilProbe::SUSPECT: break;  // คงค่าเดิมไว้ 1 รอบ
    default: g_soilPct = extra::soilPercent(g_soilRaw, g_soilDry, g_soilWet);
  }
}

void pingWater(float airTempC) {
  if (JSN_TRIG_PIN < 0 || JSN_ECHO_PIN < 0) return;
  digitalWrite(JSN_TRIG_PIN, LOW); delayMicroseconds(4);
  digitalWrite(JSN_TRIG_PIN, HIGH); delayMicroseconds(15);
  digitalWrite(JSN_TRIG_PIN, LOW);
  const uint32_t us = pulseIn(JSN_ECHO_PIN, HIGH, 30000UL);
  g_dist[g_distIdx] = extra::jsnDistanceCm(us, airTempC);
  g_distIdx = (g_distIdx + 1) % 5;
  g_distMed = extra::medianValid(g_dist, 5, 3);
  if (!isnan(g_distMed)) g_distLastGoodMs = millis();
}
}  // namespace

namespace ExtraSensors {

void begin(Preferences &prefs) {
  g_prefs = &prefs;
  g_soilDry = prefs.getFloat("sl_dry", SOIL_ADC_DRY);
  g_soilWet = prefs.getFloat("sl_wet", SOIL_ADC_WET);
  g_drySet = prefs.isKey("sl_dry");
  g_wetSet = prefs.isKey("sl_wet");
  g_tankEmpty = prefs.getFloat("tk_e", 100.0f);
  g_tankFull = prefs.getFloat("tk_f", 25.0f);
  g_emptySet = prefs.isKey("tk_e");
  g_fullSet = prefs.isKey("tk_f");
  g_guardOn = prefs.getBool("wg_on", true);
  if (SOIL_SENSOR_ADC_PIN >= 0) {
    analogSetPinAttenuation(SOIL_SENSOR_ADC_PIN, ADC_11db);
    pinMode(SOIL_SENSOR_ADC_PIN, INPUT);
  }
  if (SOIL_POWER_PIN >= 0) { pinMode(SOIL_POWER_PIN, OUTPUT); digitalWrite(SOIL_POWER_PIN, LOW); }
  if (JSN_TRIG_PIN >= 0 && JSN_ECHO_PIN >= 0) { pinMode(JSN_TRIG_PIN, OUTPUT); pinMode(JSN_ECHO_PIN, INPUT); }
  g_vemlOk = i2cWrite16(VEML_ADDR, 0x00, extra::VEML_CONFIG, true);
  uint16_t id = 0;
  g_inaOk = i2cRead16(INA_ADDR, 0xFE, false, id) && id == 0x5449;  // รหัสผู้ผลิต TI
  Serial.printf("[Extra] VEML7700=%s INA226=%s soilPin=%d trig=%d echo=%d\n", g_vemlOk ? "OK" : "-",
                g_inaOk ? "OK" : "-", SOIL_SENSOR_ADC_PIN, JSN_TRIG_PIN, JSN_ECHO_PIN);
}

void update(float airTempC) {
  const uint32_t now = millis();
  if (now - g_lastMs < 1000) return;
  g_lastMs = now;
  g_guard.feed(waterPercent(), now);
  pingWater(airTempC);  // 1 ครั้ง/วินาที (บล็อกไม่เกิน 30 ms)
  if (now - g_lastSlowMs < 3000) return;
  g_lastSlowMs = now;
  readSoil();
  uint16_t raw;
  if (g_vemlOk || i2cWrite16(VEML_ADDR, 0x00, extra::VEML_CONFIG, true)) {
    g_vemlOk = i2cRead16(VEML_ADDR, 0x04, true, raw);
    g_lux = g_vemlOk ? extra::vemlLux(raw) : NAN;
  }
  g_inaOk = i2cRead16(INA_ADDR, 0x02, false, raw);
  g_vbus = g_inaOk ? extra::ina226Volts(raw) : NAN;
}

float soilPercent() { return g_soilPct; }
bool soilProbeOpen() { return g_soilPresent && g_probe.state() == extra::SoilProbe::OPEN; }
float waterPercent() {
  if (!g_emptySet || !g_fullSet) return NAN;  // ยังไม่รู้ขนาดถัง ไม่เดาเปอร์เซ็นต์
  if (millis() - g_distLastGoodMs > 10000UL || isnan(g_distMed)) return NAN;
  return extra::waterPercent(g_distMed, g_tankEmpty, g_tankFull);
}
bool waterLow() { return g_guardOn && g_guard.low(); }
float lux() { return g_lux; }
float busVolts() { return g_vbus; }

static void putF(JsonObject o, const char *k, float v, int dec = 1) {
  if (isnan(v)) o[k] = nullptr; else o[k] = serialized(String(v, dec));
}

void writeJson(JsonObject out) {
  out["ok"] = true;
  JsonObject s = out["soil"].to<JsonObject>();
  s["pin"] = SOIL_SENSOR_ADC_PIN;
  s["present"] = g_soilPresent;
  s["probe"] = !g_soilPresent ? "none" : soilProbeOpen() ? "open" : "ok";
  putF(s, "raw", g_soilRaw, 0);
  putF(s, "pct", g_soilPct);
  s["dry"] = (int)g_soilDry;
  s["wet"] = (int)g_soilWet;
  s["drySet"] = g_drySet;
  s["wetSet"] = g_wetSet;
  s["calibrated"] = g_drySet && g_wetSet;
  JsonObject w = out["water"].to<JsonObject>();
  const bool fresh = !isnan(g_distMed) && millis() - g_distLastGoodMs <= 10000UL;
  w["ok"] = fresh;
  putF(w, "cm", fresh ? g_distMed : NAN);
  putF(w, "pct", waterPercent());
  w["emptyCm"] = (int)g_tankEmpty;
  w["fullCm"] = (int)g_tankFull;
  w["guard"] = g_guardOn;
  w["pumpCut"] = waterLow();
  w["emptySet"] = g_emptySet;
  w["fullSet"] = g_fullSet;
  w["calibrated"] = g_emptySet && g_fullSet;
  JsonObject l = out["light"].to<JsonObject>();
  l["ok"] = g_vemlOk;
  putF(l, "lux", g_lux, 0);
  JsonObject p = out["power"].to<JsonObject>();
  p["ok"] = g_inaOk;
  putF(p, "volts", g_vbus, 2);
}

bool calibrate(const String &what, String &error) {
  if (!g_prefs) { error = "not_ready"; return false; }
  if (what == "guard_on" || what == "guard_off") {
    g_guardOn = what == "guard_on";
    g_guard.reset();  // เริ่มวัดใหม่
    g_prefs->putBool("wg_on", g_guardOn);
    return true;
  }
  if (what == "soil_dry" || what == "soil_wet") {
    if (!g_soilPresent) { error = "no_soil_reading"; return false; }
    const bool dry = what == "soil_dry";
    if (!extra::pairOk(g_soilRaw, dry ? g_soilWet : g_soilDry, dry ? g_wetSet : g_drySet, 100.0f)) {
      error = "dry_wet_too_close";
      return false;
    }
    if (dry) { g_soilDry = g_soilRaw; g_drySet = true; } else { g_soilWet = g_soilRaw; g_wetSet = true; }
    g_prefs->putFloat(dry ? "sl_dry" : "sl_wet", g_soilRaw);
    if (!isnan(g_soilPct)) g_soilPct = extra::soilPercent(g_soilRaw, g_soilDry, g_soilWet);
    return true;
  }
  if (what == "tank_empty" || what == "tank_full") {
    if (isnan(g_distMed)) { error = "no_water_reading"; return false; }
    const bool empty = what == "tank_empty";
    const float e = empty ? g_distMed : g_tankEmpty, f = empty ? g_tankFull : g_distMed;
    if ((empty ? g_fullSet : g_emptySet) && !(e > f + 5.0f)) { error = "empty_must_be_farther_than_full"; return false; }
    if (empty) { g_tankEmpty = e; g_emptySet = true; } else { g_tankFull = f; g_fullSet = true; }
    g_prefs->putFloat(empty ? "tk_e" : "tk_f", g_distMed);
    g_guard.reset();
    return true;
  }
  error = "bad_target";
  return false;
}

}  // namespace ExtraSensors
