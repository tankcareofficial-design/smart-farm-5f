// g++ -std=c++17 -Wall -Wextra -Werror -I../SmartFarm_ESP32_5F test_brain_logic.cpp
#include <cmath>
#include <cstdio>
#include "BrainLogic.h"

using namespace brain;
static int fails = 0;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

static Config on(bool act) { Config c; c.enabled = true; c.act = act; c.crop = 0; return c; }
static Input base(float soil) { Input i; i.soilPct = soil; i.temp = 25.0f; i.hum = 60.0f; i.hour = 9; return i; }

int main() {
  // ค่าพืช: ผักบุ้ง p .35 zr .3 → TAW = 153*0.3 = 45.9 mm; 25°C ETc 4 → p_adj .39
  { Logic l; Decision d = l.step(on(false), base(80), 0);
    CHECK(d.action == Action::Ok); CHECK(fabsf(d.tawMm - 45.9f) < 0.1f); CHECK(fabsf(d.pAdj - 0.39f) < 0.001f); }
  // ร้อน 35°C → ETc 7 → p_adj .27 (รดเร็วขึ้น)
  { Logic l; Input i = base(70); i.temp = 35.0f; Decision d = l.step(on(false), i, 0);
    CHECK(fabsf(d.pAdj - 0.27f) < 0.001f); CHECK(d.action == Action::Water); }
  // โหมดเงา: ถึงจุดแล้วแนะนำ ไม่เปิดรีเลย์
  { Logic l; Decision d = l.step(on(false), base(55), 0);
    CHECK(d.action == Action::Water); CHECK(!d.relayOn);
    // นาที = 0.45*45.9/4 = 5.16 นาที, น้ำ 20.7 ลิตร
    CHECK(fabsf(d.minutes - 5.16f) < 0.05f); CHECK(fabsf(d.waterL - 20.65f) < 0.2f); }
  // โหมดจริง: รดตามนาที แล้วพักให้น้ำซึม 30 นาที
  { Logic l; Config c = on(true); Decision d = l.step(c, base(55), 1000);
    CHECK(d.action == Action::Watering && d.relayOn);
    uint32_t end = 1000 + d.remainS;
    d = l.step(c, base(60), end - 1); CHECK(d.relayOn);
    d = l.step(c, base(70), end); CHECK(!d.relayOn && d.action == Action::Soak);
    d = l.step(c, base(55), end + 100); CHECK(d.action == Action::Soak && !d.relayOn);
    d = l.step(c, base(55), end + SOAK_S); CHECK(d.action == Action::Watering); }
  // ดินเต็ม (≥95%) หยุดก่อนเวลา
  { Logic l; Config c = on(true); l.step(c, base(50), 0); Decision d = l.step(c, base(96), 30); CHECK(!d.relayOn); }
  // ฝน 70% รอ ยกเว้นแห้งมาก
  { Logic l; Input i = base(55); i.rainProb = 70; CHECK(l.step(on(true), i, 0).action == Action::HoldRain);
    Logic l2; Input j = base(30); j.rainProb = 70; CHECK(l2.step(on(true), j, 0).action == Action::Watering); }
  // กลางคืนรอ ยกเว้นแห้งมาก; นาฬิกาใช้ไม่ได้ไม่ล็อก
  { Logic l; Input i = base(55); i.hour = 22; CHECK(l.step(on(true), i, 0).action == Action::HoldNight);
    Logic l2; Input j = base(55); j.hour = -1; CHECK(l2.step(on(true), j, 0).action == Action::Watering); }
  // ล็อก: เซ็นเซอร์ไม่มี / ฉุกเฉินตัดทันที / สั่งมือ / ตารางเวลา
  { Logic l; CHECK(l.step(on(true), base(NAN), 0).action == Action::NoSensor);
    Logic l2; Config c = on(true); l2.step(c, base(50), 0); Input e = base(50); e.emergency = true;
    Decision d = l2.step(c, e, 5); CHECK(!d.relayOn && d.action == Action::LockEmergency);
    Input m = base(50); m.manual = true; CHECK(l2.step(c, m, 6).action == Action::LockManual);
    Input b = base(50); b.busy = true; CHECK(l2.step(c, b, 7).action == Action::LockBusy); }
  // ความมั่นใจ: ห่างจุดมาก = สูง, ใกล้จุด = ~50
  { Logic l; CHECK(l.step(on(false), base(95), 0).confidence >= 95);
    Logic l2; Decision d = l2.step(on(false), base(61.5f), 0); CHECK(d.confidence <= 52); }
  // ค่าเพี้ยนถูกบีบ: ช่อง/พืชเกิน, อัตราไหล 0
  { Config c; c.channel = 20; c.crop = 99; c.flowLpm = 0; clamp(c); CHECK(c.channel == 0 && c.crop == 0 && c.flowLpm == 4.0f); }
  // นาทีมีเพดาน 20
  { Logic l; Config c = on(false); c.crop = 4; c.flowLpm = 0.5f; Decision d = l.step(c, base(10), 0); CHECK(d.minutes == 20.0f); }
  // changed เฉพาะตอนเปลี่ยน
  { Logic l; CHECK(l.step(on(false), base(80), 0).changed); CHECK(!l.step(on(false), base(80), 1).changed); }
  // รด 3 รอบแล้วดินไม่ชื้นขึ้น -> หยุดให้คนตรวจปั๊ม; พัก 6 ชม. แล้วลองใหม่ได้
  { Logic l; Config c = on(true); uint32_t t = 0; int waters = 0; Decision d;
    for (; t < 4 * 3600; t += 5) { d = l.step(c, base(40), t); if (d.changed && d.action == Action::Watering) waters++; }
    CHECK(waters == 3); CHECK(d.action == Action::CheckPump && !d.relayOn);
    for (; t < 9 * 3600; t += 5) { d = l.step(c, base(40), t); if (d.changed && d.action == Action::Watering) waters++; }
    CHECK(waters == 4);
    l.userChanged(); d = l.step(c, base(40), t); CHECK(d.action != Action::CheckPump); }
  // น้ำในถังหมดกลางรอบ: หยุดทันที ไม่นับเป็นรอบที่รดไม่ได้ผล เติมน้ำแล้วรดต่อได้เลยไม่ต้องรอซึม
  { Logic l; Config c = on(true); CHECK(l.step(c, base(40), 0).relayOn); Input w = base(40); w.waterLow = true;
    Decision d = l.step(c, w, 5); CHECK(d.action == Action::HoldWater && !d.relayOn); d = l.step(c, w, 7200); CHECK(!d.relayOn);
    CHECK(l.step(c, base(40), 7205).relayOn); }
  if (fails == 0) printf("test_brain_logic PASS\n");
  return fails ? 1 : 0;
}
