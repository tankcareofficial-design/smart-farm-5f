#pragma once
#include <Arduino.h>

// รหัสประจำกล่อง (สุ่มตอนบูตครั้งแรก เก็บใน NVS) + หน้าต่างจับคู่ด้วยปุ่ม BOOT
namespace Security {
void begin();
const String &key();
void openPairWindow();
bool pairWindowOpen();
}  // namespace Security
