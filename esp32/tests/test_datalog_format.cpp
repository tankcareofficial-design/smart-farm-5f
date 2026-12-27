// g++ -std=c++17 -Wall -Wextra -Werror -I../SmartFarm_ESP32_5F test_datalog_format.cpp
#include <cmath>
#include <cstdio>
#include <cstring>
#include "DataLogFormat.h"

using namespace datalog;
static int fails = 0;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

int main() {
  // VPD: 25°C / 60% ~ 1.27 kPa ; 100% = 0 ; ค่าเพี้ยน = NAN
  CHECK(fabsf(vpdKpa(25.0f, 60.0f) - 1.267f) < 0.01f);
  CHECK(fabsf(vpdKpa(30.0f, 100.0f)) < 1e-4f);
  CHECK(std::isnan(vpdKpa(NAN, 50.0f)));
  CHECK(std::isnan(vpdKpa(25.0f, 120.0f)));

  Accumulator a;
  a.add(0b00000001, 30.0f, 70.0f, NAN, false);
  a.add(0b10000001, 32.0f, NAN, NAN, false);
  a.add(0b00000000, NAN, 80.0f, NAN, true);
  char row[160];
  const size_t n = formatRow(row, sizeof(row), 1765400000UL, a);
  CHECK(n > 0);
  CHECK(strcmp(row, "1765400000,31.0,75.0,,1.12,2,0,0,0,0,0,0,1,1,,,\n") == 0);
  if (n && strcmp(row, "1765400000,31.0,75.0,,1.12,2,0,0,0,0,0,0,1,1,,,\n") != 0) printf("got: %s", row);

  // ไม่มีเซ็นเซอร์เลย: ช่องว่างแต่ยังเป็น CSV ครบคอลัมน์
  Accumulator e;
  CHECK(formatRow(row, sizeof(row), 0, e) > 0);
  CHECK(strcmp(row, "0,,,,,0,0,0,0,0,0,0,0,0,,,\n") == 0);
  // v2: แสง/แรงดัน/ระดับน้ำ
  { Accumulator x; x.add(0, 30.0f, 60.0f, NAN, false, 50000.0f, 12.1f, 80.0f); x.add(0, 30.0f, 60.0f, NAN, false, 60000.0f, 12.3f, 70.0f);
    formatRow(row, sizeof(row), 5, x); CHECK(strstr(row, ",0,55000,12.20,75\n") != nullptr); }
  // buffer เล็กเกิน -> 0 ไม่ล้น
  CHECK(formatRow(row, 10, 0, e) == 0);
  // จำนวนคอลัมน์ตรงหัวตาราง
  int commas = 0;
  for (const char *p = strchr(LOG_HEADER, '\n') + 1; *p && *p != '\n'; p++) commas += *p == ',';
  int rc = 0;
  formatRow(row, sizeof(row), 0, e);
  for (const char *p = row; *p; p++) rc += *p == ',';
  CHECK(commas == rc);

  // กราฟ 24 ชั่วโมง: เฉลี่ยรายชั่วโมง ไม่มีค่า = NAN ค่าเก่า/อนาคต/เวลาเพี้ยนไม่ปน
  {
    DayHistory d; d.now = 1766828460UL;
    char l[200];
    auto row2 = [&](uint32_t t, float soil, float temp, float water) {
      Accumulator x; x.add(0, temp, 60.0f, soil, false, NAN, NAN, water);
      formatRow(l, sizeof(l), t, x); d.addRow(l);
    };
    row2(d.now - 60, 40, 30, 70); row2(d.now - 600, 50, 32, 72);
    row2(d.now - 24 * 3600, 20, NAN, NAN); row2(d.now - 26 * 3600, 99, 99, 99);
    row2(d.now + 3600, 99, 99, 99); row2(0, 99, 99, 99);
    d.addRow("# smartfarm-log"); d.addRow("t,temp_c"); d.addRow(""); d.addRow("31.0,75.0,,1.1");
    CHECK(fabsf(d.at(0, 24) - 45.0f) < 0.01f); CHECK(fabsf(d.at(1, 24) - 31.0f) < 0.01f);
    CHECK(fabsf(d.at(2, 24) - 60.0f) < 0.01f); CHECK(fabsf(d.at(3, 24) - 71.0f) < 0.01f);
    CHECK(fabsf(d.at(0, 0) - 20.0f) < 0.01f); CHECK(std::isnan(d.at(1, 0))); CHECK(std::isnan(d.at(3, 0)));
    for (int i = 1; i < 24; i++) CHECK(std::isnan(d.at(0, i)));
  }

  printf("%s (%d failures)\n", fails ? "FAIL" : "PASS", fails);
  return fails ? 1 : 0;
}
