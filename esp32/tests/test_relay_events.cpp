// g++ -std=c++17 -Wall -Wextra -Werror -I../SmartFarm_ESP32_5F test_relay_events.cpp
#include <cstdio>
#include <cstring>
#include "RelayEventFormat.h"

using namespace relayev;
static int fails = 0;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

int main() {
  Tracker t; Event ev[8];
  auto src = [](uint8_t ch) { return ch == 7 ? Src::Mist : (ch == 0 ? Src::Ai : Src::Manual); };
  CHECK(t.feed(100, 1765500000, 0b10000001, src, ev) == 0);
  CHECK(t.isOn(0) && t.isOn(7) && t.onSince(0, 130) == 30);
  CHECK(t.feed(145, 1765500045, 0b00000001, src, ev) == 1);
  CHECK(ev[0].ch == 7 && ev[0].dur == 45 && ev[0].src == Src::Mist && ev[0].start == 1765500000);
  CHECK(t.feed(460, 1765500360, 0, src, ev) == 1);
  CHECK(ev[0].ch == 0 && ev[0].dur == 360 && ev[0].src == Src::Ai);
  char b[64];
  CHECK(formatEvent(b, sizeof(b), ev[0]) > 0 && strcmp(b, "1765500000,360,1,ai\n") == 0);
  CHECK(formatEvent(b, 5, ev[0]) == 0);
  // เปิด-ปิดในวินาทีเดียวกัน = ไม่บันทึก (ระยะ 0)
  CHECK(t.feed(500, 1, 0b10, src, ev) == 0); CHECK(t.feed(500, 1, 0, src, ev) == 0);
  if (fails == 0) printf("test_relay_events PASS\n");
  return fails ? 1 : 0;
}
