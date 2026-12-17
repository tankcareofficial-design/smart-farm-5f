#pragma once
// ตรรกะล้วน (ไม่พึ่ง Arduino) ทดสอบบนคอมพิวเตอร์ได้: esp32/tests/test_security_logic.cpp
#include <stdint.h>
#include <stddef.h>

namespace seclogic {

static constexpr uint32_t PAIR_WINDOW_MS = 120000;  // กดปุ่ม BOOT แล้วจับคู่ได้ 2 นาที

// เปรียบเทียบสตริงแบบใช้เวลาเท่ากันเสมอ (กันเดารหัสจากเวลาตอบ)
inline bool constTimeEquals(const char *a, size_t la, const char *b, size_t lb) {
  if (la != lb || la == 0) return false;
  uint8_t diff = 0;
  for (size_t i = 0; i < la; ++i) diff |= static_cast<uint8_t>(a[i]) ^ static_cast<uint8_t>(b[i]);
  return diff == 0;
}

// หน้าต่างจับคู่เปิดอยู่หรือไม่ (ทนต่อ millis() ล้นรอบ)
inline bool pairWindowOpen(bool everOpened, uint32_t openedAt, uint32_t now) {
  if (!everOpened) return false;
  return static_cast<uint32_t>(now - openedAt) < PAIR_WINDOW_MS;
}

// กดปุ่มสั้นๆ = จับคู่ (ปล่อยก่อนถึงเวลารีเซ็ต Wi-Fi และไม่ใช่สัญญาณรบกวน)
inline bool isPairingPress(uint32_t heldMs, uint32_t wifiResetHoldMs) {
  return heldMs >= 40 && heldMs < wifiResetHoldMs;
}

}  // namespace seclogic
