#pragma once
// คุยกับกล่องผ่าน Wi-Fi ของกล่องเอง (SmartFarm-XXXX) ทำงานใน task แยก หน้าจอไม่ค้างแม้กล่องหาย
#include "ui.h"
namespace boxlink {
void begin();
void send(const ui::Cmd &c);  // เรียกจากหน้าจอ
void pump();                  // เรียกจากหน้าจอทุกลูป: ส่งข้อมูลใหม่/ผลคำสั่งเข้า ui
void forget();                // ลืมกล่องเดิมและรหัสจับคู่
}  // namespace boxlink
