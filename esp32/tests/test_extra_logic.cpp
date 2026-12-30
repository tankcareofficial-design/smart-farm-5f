// g++ -std=c++17 -Wall -Wextra -Werror -I../SmartFarm_ESP32_5F test_extra_logic.cpp
#include <cmath>
#include <cstdio>
#include "ExtraLogic.h"

using namespace extra;
static int fails = 0;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

int main() {
  // VEML7700: ต่ำกว่า 1000 lx เป็นเส้นตรง; 100 count = 184.32 lx
  CHECK(fabsf(vemlLux(100) - 184.32f) < 0.01f);
  CHECK(vemlLux(0) == 0.0f);
  // เหนือ 1000 lx ใช้พหุนามแก้: ผลต้องมากกว่าค่าเส้นตรงเล็กน้อยและเพิ่มตามค่าดิบ
  const float a = vemlLux(10000), b = vemlLux(20000);
  CHECK(a > 10000 * 1.8432f && b > a);
  CHECK(vemlLux(65535) > 100000.0f);  // แดดจัดไม่อิ่มตัวที่ 30k
  // INA226: 0x2EE0 = 12000 counts * 1.25 mV = 15.0 V
  CHECK(fabsf(ina226Volts(12000) - 15.0f) < 1e-3f);
  // JSN: 25 °C c=346.45 m/s ; 1 m ~ 5780 µs
  CHECK(fabsf(jsnDistanceCm(5780, 25.0f) - 100.1f) < 0.5f);
  CHECK(isnan(jsnDistanceCm(0, 25.0f)));       // ไม่มี echo
  CHECK(isnan(jsnDistanceCm(500, 25.0f)));     // < 20 ซม. (โซนบอด)
  CHECK(isnan(jsnDistanceCm(40000, 25.0f)));   // > 600 ซม.
  CHECK(jsnDistanceCm(5780, 35.0f) > jsnDistanceCm(5780, 15.0f));  // อากาศร้อนเสียงเร็วกว่า
  // มัธยฐาน: ตัดค่าเพี้ยน, ต้องมีค่าใช้ได้อย่างน้อย 3
  { float v[5] = {100, 101, 300, 99, 100}; CHECK(medianValid(v, 5, 3) == 100.0f); }
  { float v[5] = {100, NAN, NAN, 99, NAN}; CHECK(isnan(medianValid(v, 5, 3))); }
  { float v[5] = {NAN, NAN, NAN, NAN, NAN}; CHECK(isnan(medianValid(v, 5, 1))); }
  { float v[4] = {10, 20, 30, 40}; CHECK(medianValid(v, 4, 3) == 25.0f); }
  // ระดับน้ำ: empty=100, full=25 -> 62.5 ซม. = 50%
  CHECK(fabsf(waterPercent(62.5f, 100.0f, 25.0f) - 50.0f) < 0.01f);
  CHECK(waterPercent(10.0f, 100.0f, 25.0f) == 100.0f);
  CHECK(waterPercent(130.0f, 100.0f, 25.0f) == 0.0f);
  CHECK(isnan(waterPercent(50.0f, 30.0f, 25.0f)));  // empty/full ใกล้กันเกินไป
  CHECK(isnan(waterPercent(NAN, 100.0f, 25.0f)));
  // ความชื้นดิน: dry=3000 wet=1200
  CHECK(fabsf(soilPercent(2100, 3000, 1200) - 50.0f) < 0.01f);
  CHECK(soilPercent(4000, 3000, 1200) == 0.0f);
  CHECK(soilPercent(500, 3000, 1200) == 100.0f);
  CHECK(isnan(soilPercent(NAN, 3000, 1200)));
  CHECK(isnan(soilPercent(2000, 2000, 2000)));
  // ขา ADC ลอย (ค่าหลักสิบ) = ไม่มีเซ็นเซอร์; ค่าปกติและแห้งจัดผ่าน
  CHECK(!soilRawPlausible(26.0f)); CHECK(!soilRawPlausible(NAN)); CHECK(soilRawPlausible(1200.0f)); CHECK(soilRawPlausible(4095.0f));
  // โพรบดินหลุด: กระโดดไปสุดสเกล = หลุด (ยืนยัน 2 ครั้ง) แห้งช้า ๆ = ดินแห้งจริง
  {
    SoilProbe p; const float at = SoilProbe::openLevel(NAN); CHECK(at == 4000.0f);
    CHECK(p.feed(2500, at) == SoilProbe::OK);
    CHECK(p.feed(4095, at) == SoilProbe::SUSPECT); CHECK(p.feed(4095, at) == SoilProbe::OPEN);
    CHECK(p.feed(2500, at) == SoilProbe::OPEN); CHECK(p.feed(4095, at) == SoilProbe::OPEN);   // หน้าสัมผัสติด ๆ ดับ ๆ
    CHECK(p.feed(2500, at) == SoilProbe::OPEN); CHECK(p.feed(2500, at) == SoilProbe::OPEN); CHECK(p.feed(2500, at) == SoilProbe::OK);
    CHECK(p.feed(4095, at) == SoilProbe::SUSPECT); CHECK(p.feed(2500, at) == SoilProbe::OK);  // สัญญาณรบกวนครั้งเดียว
  }
  {
    SoilProbe p;  // แห้งลงเรื่อย ๆ ทั้งวัน ต้องไม่ถือว่าหลุด และรดแล้วกลับมาปกติ
    for (float r = 2500; r < 4095; r += 20) CHECK(p.feed(r, 4000) == SoilProbe::OK);
    for (int i = 0; i < 100; i++) CHECK(p.feed(4095, 4000) == SoilProbe::OK);
    CHECK(p.feed(2000, 4000) == SoilProbe::OK);
    CHECK(p.feed(4095, 4000) == SoilProbe::SUSPECT);
  }
  { SoilProbe p; CHECK(p.feed(4095, 4000) == SoilProbe::SUSPECT); CHECK(p.feed(4095, 4000) == SoilProbe::OPEN); }  // หลุดมาตั้งแต่เปิดเครื่อง
  CHECK(SoilProbe::openLevel(3900) == 3840.0f); CHECK(SoilProbe::openLevel(4095) == 4000.0f); CHECK(SoilProbe::openLevel(800) == 4000.0f);
  CHECK(pairOk(28, 25, false, 5)); CHECK(!pairOk(28, 25, true, 5)); CHECK(pairOk(60, 25, true, 5));
  {
    WaterGuard g;
    CHECK(!g.feed(9, 1000)); CHECK(!g.feed(9, 10900)); CHECK(g.feed(9, 11000));          // ต่ำครบ 10 วิ
    CHECK(g.feed(12, 30000)); CHECK(g.feed(NAN, 40000)); CHECK(g.feed(20, 50000)); CHECK(!g.feed(20, 60000));
    CHECK(!g.feed(9, 70000)); CHECK(!g.feed(30, 75000)); CHECK(!g.feed(9, 81000)); CHECK(!g.feed(9, 90000));  // น้ำกระเพื่อม
    WaterGuard n; for (uint32_t t = 0; t < 100000; t += 1000) CHECK(!n.feed(NAN, t));   // ไม่มีเซ็นเซอร์ ไม่ตัด
    WaterGuard w; w.feed(5, 0xFFFFFFF0u); CHECK(w.feed(5, 10000 - 16));                  // millis ล้นรอบ
  }
  if (fails == 0) printf("test_extra_logic PASS\n");
  return fails ? 1 : 0;
}
