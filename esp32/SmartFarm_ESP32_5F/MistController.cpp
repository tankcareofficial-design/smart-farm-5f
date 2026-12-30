#include "MistController.h"
#include "ExtraSensors.h"
#include "WeatherService.h"

namespace {
Preferences *g_prefs = nullptr;
mist::Config g_cfg;
mist::Logic g_logic;
mist::Reason g_reason = mist::Reason::Off;
bool g_driving = false;        // กล่องเป็นคนเปิดรีเลย์อยู่ (ไม่ใช่ผู้ใช้)
uint32_t g_lastTickMs = 0;
uint32_t g_sprayCount = 0;
float g_lastVpd = NAN;

void save() {
  if (!g_prefs) return;
  g_prefs->putBool("mi_en", g_cfg.enabled);
  g_prefs->putUChar("mi_ch", g_cfg.channel);
  g_prefs->putFloat("mi_t", g_cfg.tOn);
  g_prefs->putFloat("mi_v", g_cfg.vpdOn);
  g_prefs->putFloat("mi_rh", g_cfg.rhMax);
  g_prefs->putUShort("mi_sp", g_cfg.sprayS);
  g_prefs->putUShort("mi_rs", g_cfg.restS);
  g_prefs->putUShort("mi_cap", g_cfg.hourCapS);
  g_prefs->putUChar("mi_h0", g_cfg.startHour);
  g_prefs->putUChar("mi_h1", g_cfg.endHour);
  g_prefs->putBool("mi_nw", g_cfg.needWater);
  g_prefs->putFloat("mi_wm", g_cfg.waterMinPct);
}
}  // namespace

namespace MistController {

void begin(Preferences &prefs) {
  g_prefs = &prefs;
  g_cfg.enabled = prefs.getBool("mi_en", false);
  g_cfg.channel = prefs.getUChar("mi_ch", 7);
  g_cfg.tOn = prefs.getFloat("mi_t", 32.0f);
  g_cfg.vpdOn = prefs.getFloat("mi_v", 1.2f);
  g_cfg.rhMax = prefs.getFloat("mi_rh", 85.0f);
  g_cfg.sprayS = prefs.getUShort("mi_sp", 45);
  g_cfg.restS = prefs.getUShort("mi_rs", 300);
  g_cfg.hourCapS = prefs.getUShort("mi_cap", 600);
  g_cfg.startHour = prefs.getUChar("mi_h0", 8);
  g_cfg.endHour = prefs.getUChar("mi_h1", 18);
  g_cfg.needWater = prefs.getBool("mi_nw", false);
  g_cfg.waterMinPct = prefs.getFloat("mi_wm", 15.0f);
  mist::clamp(g_cfg);
}

void update(RelayManager &relays, AutomationEngine &automation, StateManager &state,
            ClockService &clock, EventLog &events, bool emergency, uint32_t scheduleMask) {
  const uint32_t nowMs = millis();
  if (nowMs - g_lastTickMs < 1000) return;
  g_lastTickMs = nowMs;

  const size_t ch = g_cfg.channel;
  mist::Input in;
  in.temp = state.temperature();
  in.hum = state.hasHumidity() ? state.humidity() : NAN;
  const ClockSnapshot snap = clock.snapshot();
  in.hour = snap.valid ? snap.hour : -1;
  in.rainSoon = WeatherService::rainProb3h() >= 60;  // พยากรณ์ Open-Meteo (−1 = ไม่มี → ไม่ล็อก)
  in.emergency = emergency;
  in.manualOverride = automation.isManualOverrideActive(ch);
  in.channelBusy = (scheduleMask & (1UL << ch)) != 0;
  in.waterPct = ExtraSensors::waterPercent();
  g_lastVpd = datalog::vpdKpa(in.temp, in.hum);

  mist::Config cfg = g_cfg;
  if (relays.blocked(ch)) { cfg.needWater = true; in.waterPct = 0.0f; }  // น้ำหมด: งดพ่นแม้ไม่ได้ตั้งให้เช็กน้ำ
  const mist::Decision d = g_logic.step(cfg, in, nowMs / 1000U);
  g_reason = d.reason;
  const bool userOwns = d.reason == mist::Reason::LockManual || d.reason == mist::Reason::LockBusy;

  if (d.relayOn && !g_driving) {
    if (relays.setTransient(ch, true)) { g_driving = true; g_sprayCount++; }
  } else if (!d.relayOn && g_driving) {
    if (!userOwns) relays.setTransient(ch, false);  // ผู้ใช้/ตารางเป็นเจ้าของช่อง ไม่แตะรีเลย์
    g_driving = false;
  }
  if (d.changed) {
    char msg[96];
    snprintf(msg, sizeof(msg), "%s ch=%u T=%.1f RH=%.0f VPD=%.2f", mist::reasonText(d.reason),
             (unsigned)(ch + 1), isnan(in.temp) ? -99.0f : in.temp, isnan(in.hum) ? -1.0f : in.hum,
             isnan(g_lastVpd) ? -1.0f : g_lastVpd);
    events.add("mist", msg);
  }
}

void writeStatus(JsonObject out) {
  out["ok"] = true;
  out["enabled"] = g_cfg.enabled;
  out["channel"] = g_cfg.channel + 1;  // แสดงเป็น 1–8
  out["tOn"] = g_cfg.tOn;
  out["vpdOn"] = g_cfg.vpdOn;
  out["rhMax"] = g_cfg.rhMax;
  out["sprayS"] = g_cfg.sprayS;
  out["restS"] = g_cfg.restS;
  out["hourCapS"] = g_cfg.hourCapS;
  out["startHour"] = g_cfg.startHour;
  out["endHour"] = g_cfg.endHour;
  out["needWater"] = g_cfg.needWater;
  out["waterMinPct"] = g_cfg.waterMinPct;
  out["spraying"] = g_driving;
  out["reason"] = mist::reasonText(g_reason);
  out["sprays"] = g_sprayCount;
  out["hourSprayS"] = g_logic.hourSprayS();
  if (!isnan(g_lastVpd)) out["vpd"] = g_lastVpd;
}

bool applyConfig(JsonObjectConst in, String &error) {
  mist::Config c = g_cfg;
  if (!in["enabled"].isNull()) c.enabled = in["enabled"].as<bool>();
  if (!in["channel"].isNull()) {
    const int v = in["channel"].as<int>();  // รับ 1–8
    if (v < 1 || v > 8) { error = "bad_channel"; return false; }
    c.channel = (uint8_t)(v - 1);
  }
  if (!in["tOn"].isNull()) c.tOn = in["tOn"].as<float>();
  if (!in["vpdOn"].isNull()) c.vpdOn = in["vpdOn"].as<float>();
  if (!in["rhMax"].isNull()) c.rhMax = in["rhMax"].as<float>();
  if (!in["sprayS"].isNull()) c.sprayS = (uint16_t)in["sprayS"].as<int>();
  if (!in["restS"].isNull()) c.restS = (uint16_t)in["restS"].as<int>();
  if (!in["hourCapS"].isNull()) c.hourCapS = (uint16_t)in["hourCapS"].as<int>();
  if (!in["startHour"].isNull()) c.startHour = (uint8_t)in["startHour"].as<int>();
  if (!in["endHour"].isNull()) c.endHour = (uint8_t)in["endHour"].as<int>();
  if (!in["needWater"].isNull()) c.needWater = in["needWater"].as<bool>();
  if (!in["waterMinPct"].isNull()) c.waterMinPct = in["waterMinPct"].as<float>();
  mist::clamp(c);
  g_cfg = c;
  save();
  return true;
}

int drivingChannel() { return g_driving ? (int)g_cfg.channel : -1; }
int configuredChannel() { return g_cfg.enabled ? (int)g_cfg.channel : -1; }

}  // namespace MistController
