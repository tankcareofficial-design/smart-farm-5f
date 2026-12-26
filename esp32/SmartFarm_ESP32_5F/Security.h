#pragma once
#include <Arduino.h>

// รหัสประจำกล่อง (สุ่มตอนบูตครั้งแรก เก็บใน NVS) + หน้าต่างจับคู่ด้วยปุ่ม BOOT
namespace Security {
void begin();
const String &key();
void openPairWindow();
bool pairWindowOpen();
// กล่องใหม่/เพิ่งรีเซ็ตโรงงาน ยังไม่เคยให้รหัสใคร: จับคู่เครื่องแรกได้โดยไม่ต้องกดปุ่ม
bool neverPaired();
void markPaired();
}  // namespace Security
