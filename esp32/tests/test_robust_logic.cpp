// g++ -std=c++17 -Wall -Wextra -Werror -I../SmartFarm_ESP32_5F test_robust_logic.cpp
#include <cmath>
#include <cstdio>
#include "RobustLogic.h"

using namespace robust;
static int fails = 0;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

int main() {
  // คงค่าล่าสุดเมื่ออ่านพลาด 3 ครั้ง ครั้งที่ 4 = หาย
  { HoldLast h(3); CHECK(std::isnan(h.feed(NAN))); CHECK(h.feed(30) == 30);
    for (int i = 0; i < 3; i++) CHECK(h.feed(NAN) == 30);
    CHECK(std::isnan(h.feed(NAN))); CHECK(std::isnan(h.feed(NAN))); CHECK(h.feed(28) == 28); }
  // รดแล้วดินไม่ขึ้น 3 รอบ -> พัก 1000 ms -> ลองใหม่ 1 รอบ -> ยังไม่ขึ้น พักต่อ
  { NoEffectGuard g(3, 2.0f, 1000);
    for (int i = 0; i < 3; i++) { CHECK(!g.locked(i)); g.onStart(20); g.onEnd(20.5f, 10 + i); }
    CHECK(g.locked(500)); CHECK(!g.locked(1012));
    g.onStart(20); g.onEnd(20, 1100); CHECK(g.locked(1200)); }
  // ดินค่อยๆ ขึ้นรวมกัน >= 2% นับจากรอบแรก -> ไม่ล็อก
  { NoEffectGuard g(3, 2.0f, 1000);
    g.onStart(20); g.onEnd(20.8f, 1); g.onStart(20.8f); g.onEnd(21.6f, 2);
    g.onStart(21.6f); g.onEnd(22.4f, 3); CHECK(!g.locked(4)); CHECK(g.cycles() == 0); }
  // เซ็นเซอร์หาย ไม่นับ
  { NoEffectGuard g(1, 2.0f, 1000); g.onStart(NAN); g.onEnd(20, 1); CHECK(!g.locked(2)); g.onStart(20); g.onEnd(NAN, 3); CHECK(!g.locked(4)); }
  // คืนสถานะหลังไฟดับเฉพาะช่องที่ผู้ใช้สั่งเอง
  CHECK(restorableMask(0b1011, 0b0010) == 0b1001);
  CHECK(restorableMask(0xFFFFFFFF, 0) == 0xFF);
  // รีเลย์ไม่มีเจ้าของ
  { OrphanWatch w; CHECK(w.feed(1, 0, 0) == 0); CHECK(w.feed(1, 0, 9999) == 0); CHECK(w.feed(1, 0, 10000) == 1); }
  { OrphanWatch w; w.feed(1, 0, 0); CHECK(w.feed(1, 1, 5000) == 0); CHECK(w.feed(1, 0, 11000) == 0); CHECK(w.feed(1, 0, 21000) == 1); }
  { OrphanWatch w; w.feed(4, 0, 0xFFFFF000u); CHECK(w.feed(4, 0, 0xFFFFF000u + 10000u) == 4); }  // millis ล้นรอบ
  // นาฬิกา
  CHECK(!rtcNeedsCorrection(1800000000UL, 1800000002UL)); CHECK(rtcNeedsCorrection(1800000000UL, 1800000003UL));
  CHECK(rtcNeedsCorrection(1800000100UL, 1800000000UL)); CHECK(!rtcNeedsCorrection(1800000000UL, 1000UL));
  CHECK(elapsed(0xFFFFFFF0u, 0x10u, 0x20u)); CHECK(!elapsed(100, 150, 51));
  CHECK(wifiRetryMs(0, false) == 15000 && wifiRetryMs(1, false) == 30000 && wifiRetryMs(9, false) == 60000);
  CHECK(wifiRetryMs(0, true) == 60000);
  if (!fails) printf("test_robust_logic PASS\n");
  return fails ? 1 : 0;
}
