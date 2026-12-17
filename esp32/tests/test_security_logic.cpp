// g++ -std=c++17 -Wall -Wextra -Werror -I../SmartFarm_ESP32_5F test_security_logic.cpp
#include <cstdio>
#include <cstring>
#include "SecurityLogic.h"

using namespace seclogic;
static int fails = 0;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

int main() {
  const char *k = "0123456789abcdef0123456789abcdef";
  CHECK(constTimeEquals(k, 32, k, 32));
  CHECK(!constTimeEquals(k, 32, "0123456789abcdef0123456789abcdee", 32));
  CHECK(!constTimeEquals(k, 32, "short", 5));
  CHECK(!constTimeEquals("", 0, "", 0));          // header ว่างต้องไม่ผ่าน
  CHECK(!constTimeEquals(k, 32, "", 0));

  CHECK(!pairWindowOpen(false, 0, 1000));          // ยังไม่เคยกดปุ่ม
  CHECK(pairWindowOpen(true, 1000, 1000));
  CHECK(pairWindowOpen(true, 1000, 1000 + PAIR_WINDOW_MS - 1));
  CHECK(!pairWindowOpen(true, 1000, 1000 + PAIR_WINDOW_MS));
  // millis() ล้นรอบ: เปิดที่ใกล้ค่าสูงสุดแล้วเวลาวนกลับมา
  CHECK(pairWindowOpen(true, 0xFFFFFF00u, 100));
  CHECK(!pairWindowOpen(true, 0xFFFFFF00u, PAIR_WINDOW_MS + 1000));

  CHECK(!isPairingPress(10, 5000));                // สัญญาณรบกวน
  CHECK(isPairingPress(300, 5000));
  CHECK(!isPairingPress(5000, 5000));              // กดค้าง 5 วิ = รีเซ็ต Wi-Fi ไม่ใช่จับคู่

  if (fails) { printf("%d failures\n", fails); return 1; }
  printf("security logic OK\n");
  return 0;
}
