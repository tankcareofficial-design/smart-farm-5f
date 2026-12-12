// g++ -std=c++17 -Wall -Wextra -Werror -I../SmartFarm_ESP32_5F test_mist_logic.cpp
#include <cmath>
#include <cstdio>
#include <cstring>
#include "MistLogic.h"

using namespace mist;
static int fails = 0;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

static Input hotDry() { Input i; i.temp = 34.0f; i.hum = 50.0f; i.hour = 12; return i; }
static Config on() { Config c; c.enabled = true; return c; }

int main() {
  Logic L; Config c = on();
  // ปิดอยู่ = ไม่พ่น
  { Config off; Decision d = L.step(off, hotDry(), 100); CHECK(!d.relayOn && d.reason == Reason::Off); }
  // ร้อน+แห้ง -> เริ่มพ่น 45 วิ แล้วหยุด แล้วพัก 300 วิ
  Decision d = L.step(c, hotDry(), 1000);
  CHECK(d.relayOn && d.reason == Reason::Spray && d.changed);
  d = L.step(c, hotDry(), 1020); CHECK(d.relayOn && !d.changed);
  d = L.step(c, hotDry(), 1045); CHECK(!d.relayOn && d.reason == Reason::SprayEnd);
  d = L.step(c, hotDry(), 1100); CHECK(!d.relayOn && d.reason == Reason::Rest);
  d = L.step(c, hotDry(), 1344); CHECK(!d.relayOn && d.reason == Reason::Rest);
  d = L.step(c, hotDry(), 1346); CHECK(d.relayOn && d.reason == Reason::Spray);

  // ห้ามพ่นเมื่อ RH สูง และตัดทันทีระหว่างพ่น
  { Logic l; Input i = hotDry(); l.step(c, i, 10); i.hum = 86.0f;
    Decision x = l.step(c, i, 15); CHECK(!x.relayOn && x.reason == Reason::LockRh); }
  // ฝนใกล้มา
  { Logic l; Input i = hotDry(); i.rainSoon = true; Decision x = l.step(c, i, 10); CHECK(!x.relayOn && x.reason == Reason::LockRain); }
  // เซ็นเซอร์พัง/ค่าเพี้ยน
  { Logic l; Input i = hotDry(); i.hum = NAN; CHECK(l.step(c, i, 10).reason == Reason::LockSensor);
    i = hotDry(); i.temp = NAN; CHECK(l.step(c, i, 11).reason == Reason::LockSensor);
    i = hotDry(); i.hum = 120.0f; CHECK(l.step(c, i, 12).reason == Reason::LockSensor); }
  // ฉุกเฉิน / สั่งมือ / ช่องถูกใช้ ตัดทันที
  { Logic l; Input i = hotDry(); l.step(c, i, 10); i.emergency = true;
    CHECK(!l.step(c, i, 11).relayOn); i = hotDry(); i.manualOverride = true; CHECK(l.step(c, i, 12).reason == Reason::LockManual);
    i = hotDry(); i.channelBusy = true; CHECK(l.step(c, i, 13).reason == Reason::LockBusy); }
  // นอกเวลา / นาฬิกาใช้ไม่ได้ยังทำงานตามเกณฑ์
  { Logic l; Input i = hotDry(); i.hour = 22; CHECK(l.step(c, i, 10).reason == Reason::OutOfHours);
    i.hour = -1; CHECK(l.step(c, i, 11).relayOn); }
  // ไม่ร้อน หรือ ไม่แห้ง -> idle
  { Logic l; Input i = hotDry(); i.temp = 30.0f; CHECK(l.step(c, i, 10).reason == Reason::Idle);
    i = hotDry(); i.hum = 80.0f; CHECK(l.step(c, i, 11).reason == Reason::Idle); }
  // เพดานต่อชั่วโมง: 600 วิ / (45+พัก 300) -> ไม่เกิน cap
  { Logic l; Config k = on(); k.hourCapS = 100; k.restS = 60; uint32_t onSec = 0;
    for (uint32_t t = 0; t < 3600; t++) { if (l.step(k, hotDry(), t).relayOn) onSec++; }
    CHECK(onSec <= 100); CHECK(onSec >= 45); }
  // clamp: ค่าเพี้ยนไม่ทำให้พ่นยาว
  { Config z; z.sprayS = 60000; z.restS = 0; z.channel = 99; z.tOn = NAN; z.hourCapS = 0; clamp(z);
    CHECK(z.sprayS == 120 && z.restS == 60 && z.channel == 7 && z.tOn == 32.0f && z.hourCapS == 10); }
  // รีเซ็ตเพดานเมื่อขึ้นชั่วโมงใหม่
  { Logic l; Config k = on(); k.hourCapS = 45; k.restS = 60; l.step(k, hotDry(), 3500);
    for (uint32_t t = 3501; t < 3560; t++) l.step(k, hotDry(), t);
    CHECK(l.step(k, hotDry(), 3700).relayOn); }
  // ระดับน้ำ: needWater เปิด -> น้ำต่ำ/ไม่มีค่า = งด, น้ำพอ = พ่น, ปิด = ไม่สน
  { Logic l; Config k = on(); k.needWater = true; Input i = hotDry();
    i.waterPct = NAN; CHECK(l.step(k, i, 10).reason == Reason::LockWater);
    i.waterPct = 10.0f; CHECK(l.step(k, i, 11).reason == Reason::LockWater);
    i.waterPct = 60.0f; CHECK(l.step(k, i, 12).relayOn);
    i.waterPct = 5.0f; Decision x = l.step(k, i, 14); CHECK(!x.relayOn && x.reason == Reason::LockWater);
    Logic l2; Input j = hotDry(); j.waterPct = NAN; CHECK(l2.step(c, j, 10).relayOn); }
  if (fails == 0) printf("test_mist_logic PASS\n");
  return fails ? 1 : 0;
}
