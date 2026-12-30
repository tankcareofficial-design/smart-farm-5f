// g++ -std=c++17 -Wall -Wextra -Werror -I../SmartFarm_ESP32_5F test_security_logic.cpp
#include <string.h>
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

  // รหัส Wi-Fi: อ่านง่าย ยาว 10 ตัว (WPA2 ต้อง >= 8) และรหัสตั้งค่าใช้ได้เฉพาะก่อนล็อก/หลังกด BOOT
  { uint32_t r[AP_LEN]; for (int i = 0; i < AP_LEN; i++) r[i] = 0xFFFFFFFFu - i * 7919u; char p[AP_LEN + 1]; makeApPassword(r, p);
    CHECK(strlen(p) == 10); CHECK(strpbrk(p, "0o1li") == nullptr); }
  CHECK(setupPassword(false, false, 0, 5000, 600000)); CHECK(!setupPassword(true, false, 0, 5000, 600000));
  CHECK(setupPassword(true, true, 1000, 600000, 600000)); CHECK(!setupPassword(true, true, 1000, 601000, 600000));

  if (fails) { printf("%d failures\n", fails); return 1; }
  printf("security logic OK\n");
  return 0;
}
