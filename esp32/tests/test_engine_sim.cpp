// รันโค้ดจริงของกล่อง (ScheduleAutomationEngine + AutomationEngine + RelayManager) กับเวลา/เซ็นเซอร์จำลอง
#include "ArduinoJson.h"
#include <memory>
#include "AutomationEngine.h"
#include "ExtraSensors.h"
#include "Protocol.h"
#include "PumpGuard.h"
#include "ExtraLogic.h"
#include "ScheduleAutomationEngine.h"

uint32_t g_ms = 0;
int g_pin[64] = {0};
SerialStub Serial;
TwoWire Wire;

// ---- โลกจำลอง ----
static float w_soil = NAN, w_temp = NAN, w_hum = NAN, w_water = NAN, w_lux = NAN;
static ClockSnapshot w_clock;
static uint32_t w_dayStartMs = 0;  // millis ที่ตรงกับ 00:00
float StateManager::soilMoisture() const { return w_soil; }
float StateManager::temperature() const { return w_temp; }
float StateManager::humidity() const { return w_hum; }
bool StateManager::hasHumidity() const { return !isnan(w_hum); }
float StateManager::waterLevel() const { return w_water; }
namespace ExtraSensors {
float waterPercent() { return w_water; }
bool waterLow() { return false; }
float lux() { return w_lux; }
float busVolts() { return NAN; }
}
static uint32_t secOfDay() { return (g_ms - w_dayStartMs) / 1000; }
void ClockService::update() {
  const uint32_t t = secOfDay();
  _snapshot = w_clock;
  _snapshot.year = 2026; _snapshot.month = 12; _snapshot.day = 21 + t / 86400; _snapshot.dayOfWeek = 1 + (t / 86400) % 7;
  _snapshot.hour = (t / 3600) % 24; _snapshot.minute = (t / 60) % 60; _snapshot.second = t % 60;
}
uint32_t ClockService::epochLocal() const { return 1797811200UL + secOfDay(); }
int32_t ClockService::secondsUntil(uint8_t, uint8_t, uint8_t) const { return 60; }
void Protocol::sendRelayChanged(size_t, bool, const String &) {}
void Protocol::sendManualOverrideChanged(size_t, bool, bool, uint32_t) {}

static int fails = 0;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

struct Box {
  Preferences &nvs;
  RelayManager relays; EventLog log; AutomationEngine manual; ClockService clock; StateManager state;
  ScheduleAutomationEngine eng; Protocol proto; robust::OrphanWatch watch;
  bool emergency = false;
  extra::WaterGuard guard;
  explicit Box(Preferences &p) : nvs(p) {
    relays.begin(nvs); manual.begin(nvs, relays, log); clock.update();
    eng.begin(nvs, clock, relays, log, state);
    manual.adoptRestoredChannels(relays.restorePersistedManualState(eng.controlledRelayMask()), 300);
  }
  // หนึ่งรอบ loop() ลำดับเดียวกับ .ino
  void loop() {
    manual.setAutomationControlledMask(eng.controlledRelayMask());
    manual.setAutomationRunningMask(eng.runningRelayMask());
    manual.updateOverrides(proto);
    pumpguard::enforce(guard.feed(w_water, g_ms), 1u << 6, relays, manual, eng, log, proto);  // ช่อง 7 = AI
    eng.setOverrideMasks(manual.overrideOnMask(), manual.overrideOffMask());
    eng.update(emergency);
    uint32_t on = 0; for (size_t i = 0; i < 8; i++) if (relays.get(i)) on |= 1u << i;
    const uint32_t off = watch.feed(on, manual.overrideOnMask() | eng.runningRelayMask(), g_ms);
    orphans += __builtin_popcount(off);
    for (size_t i = 0; i < 8; i++) if (off & (1u << i)) relays.set(i, false);
  }
  int orphans = 0;
  uint32_t onSec[8] = {0};
  void run(uint32_t sec) {
    for (uint32_t i = 0; i < sec; i++) { loop(); for (int c = 0; c < 8; c++) if (relays.get(c)) onSec[c]++; g_ms += 1000; }
  }
  bool save(const char *json) { JsonDocument d; deserializeJson(d, json); String e; const bool ok = eng.upsertFromJson(d.as<JsonObjectConst>(), e); if (!ok) printf("  save error: %s\n", e.c_str()); return ok; }
  String reason(const char *id) { JsonDocument d; JsonArray a = d.to<JsonArray>(); eng.writeRuntimeJson(a); for (JsonObject o : a) if (o["deviceId"] == id) return o["waitingReason"].as<String>(); return "?"; }
};

static std::string plan(const char *id, int ch, const char *mode, const char *sched, const char *cond, int dur, int maxRun, int cool = 60, bool en = true) {
  char b[900];
  snprintf(b, sizeof(b), "{\"id\":\"device-%s\",\"deviceId\":\"%s\",\"name\":\"ปั๊มน้ำแปลงผักบุ้งหลังบ้าน\",\"deviceType\":\"pump\",\"controlMode\":\"%s\",\"enabled\":%s,\"priority\":300,\"conditionLogic\":\"and\","
           "\"trigger\":{\"schedule\":%s},\"conditions\":[%s],\"actions\":[{\"type\":\"relay_pulse\",\"relayChannel\":%d,\"durationSeconds\":%d}],\"safety\":{\"maxRuntimeSeconds\":%d,\"cooldownSeconds\":%d}}",
           id, id, mode, en ? "true" : "false", sched, cond, ch, dur, maxRun, cool);
  return b;
}
static const char *ALWAYS = "{\"enabled\":false,\"hour\":6,\"minute\":0,\"endHour\":6,\"endMinute\":15,\"mode\":\"always\",\"daysOfWeek\":[1,2,3,4,5,6,7]}";
static const char *WIN = "{\"enabled\":true,\"hour\":6,\"minute\":0,\"endHour\":8,\"endMinute\":0,\"mode\":\"window\",\"daysOfWeek\":[1,2,3,4,5,6,7]}";
static const char *SOIL = "{\"type\":\"sensor\",\"sensorId\":\"s\",\"metric\":\"soil_moisture\",\"operator\":\"<\",\"value\":40,\"valueHigh\":50}";
static const char *HOT = "{\"type\":\"sensor\",\"sensorId\":\"t\",\"metric\":\"temperature\",\"operator\":\">\",\"value\":32,\"valueHigh\":30}";

static void reset(uint32_t startSecOfDay = 0) {
  g_ms = 100000000u; w_dayStartMs = g_ms - startSecOfDay * 1000; w_soil = w_temp = w_hum = w_water = w_lux = NAN;
  w_clock = ClockSnapshot(); w_clock.available = w_clock.valid = true; memset(g_pin, 0, sizeof(g_pin));
}

int main() {
  // 1) ตามเซ็นเซอร์: เริ่มเองเมื่อดินแห้ง หยุดเมื่อถึงค่าหยุด และเริ่มใหม่เองรอบถัดไป
  { reset(); Preferences n; Box b(n); w_soil = 60;
    CHECK(b.save(plan("p", 0, "automatic", ALWAYS, SOIL, 120, 1800).c_str()));
    b.run(30); CHECK(!b.relays.get(0));
    w_soil = 35; b.run(3); CHECK(b.relays.get(0));
    w_soil = 51; b.run(3); CHECK(!b.relays.get(0));
    w_soil = 35; b.run(30); CHECK(!b.relays.get(0));      // พักเครื่อง 60 วินาทีนับจากตอนปิด
    b.run(40); CHECK(b.relays.get(0)); CHECK(b.orphans == 0); }
  // 2) ปั๊มเดินแต่ดินไม่ชื้นขึ้น: ต้องหยุดพัก ไม่เดินทั้งวัน
  { reset(); Preferences n; Box b(n); w_soil = 20; b.save(plan("p", 0, "automatic", ALWAYS, SOIL, 120, 1800).c_str());
    b.run(3600); CHECK(b.onSec[0] >= 1190 && b.onSec[0] <= 1220); CHECK(b.reason("p") == "soil_not_rising");
    const uint32_t before = b.onSec[0]; b.run(6 * 3600); CHECK(b.onSec[0] - before <= 6 * 125);
    DecisionResult r; b.eng.requestDevice("p", true, false, 300, false, r); b.run(2); CHECK(b.relays.get(0)); }  // ผู้ใช้กดเองได้
  // 3) ผู้ใช้กดปิด: พัก 30 นาที ไม่เปิดสวนทันที แล้วกลับมาทำงานเอง
  { reset(); Preferences n; Box b(n); w_temp = 35; b.save(plan("f", 2, "automatic", ALWAYS, HOT, 1800, 1800).c_str());
    b.run(5); CHECK(b.relays.get(2)); DecisionResult r; b.eng.requestDevice("f", false, false, 0, false, r); CHECK(!b.relays.get(2));
    b.run(1700); CHECK(!b.relays.get(2)); CHECK(b.reason("f") == "paused_by_user"); b.run(110); CHECK(b.relays.get(2)); }
  // 4) เซ็นเซอร์หลุดระหว่างรด: หยุดภายในราว 1 นาที และไม่เริ่มใหม่
  { reset(); Preferences n; Box b(n); w_soil = 30; b.save(plan("p", 0, "automatic", ALWAYS, SOIL, 1200, 1800).c_str());
    b.run(5); CHECK(b.relays.get(0)); w_soil = NAN; b.run(70); CHECK(!b.relays.get(0)); b.run(600); CHECK(!b.relays.get(0)); }
  // 5) ตารางเวลา 06:00-08:00 ครั้งเดียวต่อวัน และวันถัดไปทำใหม่
  { reset(5 * 3600 + 3590); Preferences n; Box b(n); b.save(plan("p", 1, "schedule", WIN, "", 7200, 7200).c_str());
    b.run(5); CHECK(!b.relays.get(1)); b.run(10); CHECK(b.relays.get(1)); b.run(7200); CHECK(!b.relays.get(1));
    CHECK(b.onSec[1] >= 7195 && b.onSec[1] <= 7203); b.run(86400); CHECK(b.onSec[1] >= 14390 && b.onSec[1] <= 14406); CHECK(b.orphans == 0); }
  // 6) ไฟดับ 07:00 กลับมา 07:05: ทำต่อจนครบ 08:00
  { reset(6 * 3600 - 5); Preferences n; { Box b(n); b.save(plan("p", 1, "schedule", WIN, "", 7200, 7200).c_str()); b.run(3605); CHECK(b.relays.get(1)); }
    g_ms += 300000; Box c(n); c.run(3); CHECK(c.relays.get(1)); c.run(3600); CHECK(!c.relays.get(1)); }
  // 7) ผู้ใช้ปิดกลางช่วงเวลา แล้วไฟดับ: ไม่เปิดกลับเอง
  { reset(6 * 3600 - 5); Preferences n; { Box b(n); b.save(plan("p", 1, "schedule", WIN, "", 7200, 7200).c_str()); b.run(600); DecisionResult r; b.eng.requestDevice("p", false, false, 0, false, r); b.run(60); CHECK(!b.relays.get(1)); }
    Box c(n); c.run(600); CHECK(!c.relays.get(1)); }
  // 8) สั่งเปิดเองบนช่องของตาราง: หมดเวลาแล้วต้องปิด (เดิมค้างเปิดตลอด)
  { reset(12 * 3600); Preferences n; Box b(n); b.save(plan("p", 1, "schedule", WIN, "", 7200, 7200).c_str()); b.run(5);
    b.manual.setManualRelay(1, true, 300, b.proto); b.run(299); CHECK(b.relays.get(1)); b.run(5); CHECK(!b.relays.get(1)); CHECK(b.orphans == 0); }
  // 9) สั่งปิดเองระหว่างตารางทำงาน: ปิดตามสั่ง 5 นาที แล้วกลับไปตามแผน
  { reset(6 * 3600 - 5); Preferences n; Box b(n); b.save(plan("p", 1, "schedule", WIN, "", 7200, 7200).c_str()); b.run(60); CHECK(b.relays.get(1));
    b.manual.setManualRelay(1, false, 300, b.proto); b.run(200); CHECK(!b.relays.get(1)); b.run(110); CHECK(b.relays.get(1)); }
  // 10) สั่งเปิดไฟเอง แล้วไฟดับ: กลับมาเปิดได้แต่มีเวลาปิดเสมอ
  { reset(); Preferences n; { Box b(n); b.manual.setManualRelay(3, true, 600, b.proto); b.run(60); }
    Box c(n); c.run(5); CHECK(c.relays.get(3)); c.run(300); CHECK(!c.relays.get(3)); }
  // 11) ช่องที่ระบบเปิดไว้ (ไม่ใช่ผู้ใช้) ไฟดับแล้วไม่ถูกคืนเป็นเปิดค้าง
  { reset(); Preferences n; { Box b(n); b.relays.setTransient(7, true); b.manual.setManualRelay(3, true, 600, b.proto); }
    Box c(n); CHECK(!c.relays.get(7)); CHECK(c.relays.get(3)); }
  // 12) ย้ายช่องรีเลย์/ปิดใช้งานระหว่างทำงาน: ช่องเดิมต้องปิด
  { reset(); Preferences n; Box b(n); w_soil = 30; b.save(plan("p", 0, "automatic", ALWAYS, SOIL, 120, 1800).c_str()); b.run(3); CHECK(b.relays.get(0));
    b.save(plan("p", 4, "automatic", ALWAYS, SOIL, 120, 1800).c_str()); CHECK(!b.relays.get(0)); b.run(3); CHECK(b.relays.get(4)); CHECK(!b.relays.get(0));
    b.save(plan("p", 4, "automatic", ALWAYS, SOIL, 120, 1800, 60, false).c_str()); CHECK(!b.relays.get(4)); b.run(200); CHECK(!b.relays.get(4)); }
  // 13) อุปกรณ์ 8 ตัวต้องอยู่ครบหลังไฟดับ (เดิมเกิน 4000 ไบต์แล้วบันทึกไม่ลง)
  { reset(); Preferences n; { Box b(n); for (int i = 0; i < 8; i++) { char id[40]; snprintf(id, sizeof(id), "output-17654321%05d-%d", i, i); CHECK(b.save(plan(id, i, "automatic", ALWAYS, SOIL, 120, 1800).c_str())); } }
    printf("  8 devices = %zu bytes in flash\n", n.kv["schedBlob"].size()); Box c(n); CHECK(c.eng.count() == 8); CHECK(c.eng.storageOk()); }
  // 14) อัปเกรดจากรุ่นเก่า (ข้อความ) ย้ายข้อมูลครบ
  { reset(); Preferences n; n.kv["scheduleRules"] = std::string("[") + plan("old", 5, "schedule", WIN, "", 7200, 7200) + "]"; Box b(n); CHECK(b.eng.count() == 1);
    CHECK(b.save(plan("new", 6, "manual", ALWAYS, "", 120, 1800).c_str())); CHECK(!n.isKey("scheduleRules")); Box c(n); CHECK(c.eng.count() == 2); }
  // 15) งานตามเซ็นเซอร์วนทั้งวันต้องไม่เขียนแฟลชรัว
  { reset(); Preferences n; Box b(n); b.save(plan("f", 2, "automatic", ALWAYS, HOT, 120, 1800).c_str()); const int w0 = n.writes; w_temp = 36; b.run(86400); CHECK(b.onSec[2] > 40000); CHECK(n.writes - w0 < 10); }
  // 16) ฉุกเฉินตัดทันทีและไม่เริ่มใหม่จนกว่าจะปลด
  { reset(); Preferences n; Box b(n); w_temp = 36; b.save(plan("f", 2, "automatic", ALWAYS, HOT, 1800, 1800).c_str()); b.run(5); CHECK(b.relays.get(2)); b.emergency = true; b.run(1); CHECK(!b.relays.get(2)); b.run(300); CHECK(!b.relays.get(2)); b.emergency = false; b.run(70); CHECK(b.relays.get(2)); }
  // 17) ช่วงเวลา + เซ็นเซอร์: ในช่วงเดียวกันทำซ้ำได้ นอกช่วงไม่ทำ
  { reset(6 * 3600 - 5); Preferences n; Box b(n); w_temp = 35; b.save(plan("f", 2, "schedule", WIN, HOT, 7200, 7200).c_str()); b.run(20); CHECK(b.relays.get(2)); w_temp = 29; b.run(5); CHECK(!b.relays.get(2)); w_temp = 35; b.run(120); CHECK(b.relays.get(2)); b.run(7200); CHECK(!b.relays.get(2)); }
  // 18) ระดับน้ำ/แสง ใช้เป็นเงื่อนไขได้
  { reset(); Preferences n; Box b(n); w_lux = 100; b.save(plan("l", 5, "automatic", ALWAYS, "{\"sensorId\":\"x\",\"metric\":\"light\",\"operator\":\"<\",\"value\":500,\"valueHigh\":900}", 1800, 1800).c_str()); b.run(3); CHECK(b.relays.get(5)); w_lux = 1000; b.run(3); CHECK(!b.relays.get(5)); }
  // 19) นาฬิกาเสีย: ตามเซ็นเซอร์ยังทำงาน ตารางเวลาไม่ทำ
  { reset(6 * 3600); Preferences n; Box b(n); w_clock.valid = false; w_temp = 35; b.save(plan("f", 2, "automatic", ALWAYS, HOT, 300, 1800).c_str()); b.save(plan("p", 1, "schedule", WIN, "", 7200, 7200).c_str()); b.run(10); CHECK(b.relays.get(2)); CHECK(!b.relays.get(1)); }
  // 20) เวลา millis ล้นรอบ (เปิดต่อเนื่อง 49 วัน) ไม่ค้าง
  { reset(); g_ms = 0xFFFFFFFFu - 60000u; w_dayStartMs = g_ms; Preferences n; Box b(n); w_temp = 35; b.save(plan("f", 2, "automatic", ALWAYS, HOT, 120, 1800).c_str()); b.run(130); CHECK(b.onSec[2] >= 118 && b.onSec[2] <= 122); }
  // 21) น้ำหมด: ปั๊มตามเซ็นเซอร์ดับใน 10 วิ ไม่เปิดซ้ำ เติมแล้วกลับมาเอง พัดลมไม่เกี่ยว
  { reset(); Preferences n; Box b(n); w_soil = 30; w_temp = 36; w_water = 50; b.save(plan("p", 0, "automatic", ALWAYS, SOIL, 1800, 1800).c_str());
    std::string fan = plan("f", 2, "automatic", ALWAYS, HOT, 1800, 1800); fan.replace(fan.find("\"pump\""), 6, "\"fan\""); b.save(fan.c_str());
    b.run(5); CHECK(b.relays.get(0)); CHECK(b.relays.get(2)); w_water = 8; b.run(9); CHECK(b.relays.get(0)); b.run(3); CHECK(!b.relays.get(0)); CHECK(b.relays.get(2));
    CHECK(b.reason("p") == "water_low"); b.onSec[0] = 0; b.run(7200); CHECK(b.onSec[0] == 0);
    w_water = 13; b.run(600); CHECK(!b.relays.get(0)); w_water = 60; b.run(80); CHECK(b.relays.get(0)); CHECK(b.orphans == 0); }
  // 22) น้ำหมด: สั่งเองทุกทางถูกปฏิเสธ คำสั่งที่เดินอยู่ถูกยกเลิก และเติมน้ำแล้วไม่เปิดเองย้อนหลัง
  { reset(); Preferences n; Box b(n); w_water = 50; b.save(plan("p", 1, "manual", ALWAYS, "", 600, 1800).c_str());
    CHECK(b.manual.setManualRelay(1, true, 900, b.proto)); CHECK(b.manual.setManualRelay(3, true, 900, b.proto)); b.run(3); w_water = 5; b.run(12);
    CHECK(!b.relays.get(1)); CHECK(b.relays.get(3)); CHECK((b.manual.overrideOnMask() & 2) == 0);
    CHECK(!b.manual.setManualRelay(1, true, 900, b.proto)); CHECK(!b.relays.setTransient(6, true)); CHECK(b.manual.setManualRelay(1, false, 300, b.proto));
    DecisionResult r; b.eng.requestDevice("p", true, false, 0, false, r); CHECK(!r.allowed); CHECK(r.primaryReason == "water_low");
    b.eng.requestDevice("p", true, true, 600, false, r); CHECK(!r.allowed); w_water = 80; b.run(400); CHECK(!b.relays.get(1)); CHECK(b.manual.setManualRelay(1, true, 60, b.proto)); }
  // 23) ไฟดับตอนน้ำหมด: ปั๊มที่ถูกตัดไม่ถูกคืนสถานะเป็นเปิด
  { reset(); Preferences n; { Box b(n); w_water = 5; b.save(plan("p", 1, "manual", ALWAYS, "", 600, 1800).c_str()); b.manual.setManualRelay(1, true, 900, b.proto); b.run(15); CHECK(!b.relays.get(1)); }
    Box c(n); CHECK(!c.relays.get(1)); }
  // 24) เซ็นเซอร์น้ำหลุดตอนน้ำหมด: ยังตัดต่อ
  { reset(); Preferences n; Box b(n); w_soil = 30; w_water = 5; b.save(plan("p", 0, "automatic", ALWAYS, SOIL, 1800, 1800).c_str()); b.run(15); w_water = NAN; b.run(3600); CHECK(!b.relays.get(0)); }
  if (!fails) printf("test_engine_sim PASS\n");
  return fails ? 1 : 0;
}
