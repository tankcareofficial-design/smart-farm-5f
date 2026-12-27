#pragma once
// จัดวรรณยุกต์/สระบนภาษาไทยให้ไม่ทับกัน (LVGL ไม่ทำให้) โดยสลับเป็นรูปอักษรพิเศษ U+F700.. ในฟอนต์ของจอ
// ลำดับรูปอักษรต้องตรงกับ PUA ใน tools/cyd_assets/make_assets.py — ไม่มีโค้ดฮาร์ดแวร์ เทสต์บนคอมได้
#include <stddef.h>
#include <stdint.h>

namespace thai {

inline int upperIndex(uint32_t c) {  // ั ิ ี ึ ื ็ ํ
  switch (c) {
    case 0xE31: return 0; case 0xE34: return 1; case 0xE35: return 2; case 0xE36: return 3;
    case 0xE37: return 4; case 0xE47: return 5; case 0xE4D: return 6; default: return -1;
  }
}
inline int toneIndex(uint32_t c) { return c >= 0xE48 && c <= 0xE4C ? (int)(c - 0xE48) : -1; }
inline bool lower(uint32_t c) { return c >= 0xE38 && c <= 0xE3A; }
inline bool tall(uint32_t c) { return c == 0xE1B || c == 0xE1D || c == 0xE1F; }  // ป ฝ ฟ

inline uint32_t next(const char *&p) {
  const uint8_t a = (uint8_t)*p;
  if (a == 0) return 0;
  p++;
  if (a < 0x80) return a;
  int more = a >= 0xF0 ? 3 : a >= 0xE0 ? 2 : a >= 0xC0 ? 1 : 0;
  uint32_t c = more == 3 ? a & 7 : more == 2 ? a & 15 : more == 1 ? a & 31 : '?';
  while (more-- > 0) {
    if (((uint8_t)*p & 0xC0) != 0x80) return '?';  // ข้อความขาดกลางตัวอักษร
    c = (c << 6) | ((uint8_t)*p++ & 63);
  }
  return c;
}

struct Out {
  char *buf; size_t cap, len = 0; bool full = false;
  void put(uint32_t c) {
    char t[4]; int n;
    if (c < 0x80) { t[0] = (char)c; n = 1; }
    else if (c < 0x800) { t[0] = (char)(0xC0 | c >> 6); t[1] = (char)(0x80 | (c & 63)); n = 2; }
    else if (c < 0x10000) { t[0] = (char)(0xE0 | c >> 12); t[1] = (char)(0x80 | ((c >> 6) & 63)); t[2] = (char)(0x80 | (c & 63)); n = 3; }
    else { t[0] = '?'; n = 1; }
    if (full || len + n + 1 > cap) { full = true; return; }  // ตัดที่ขอบตัวอักษรเสมอ
    for (int i = 0; i < n; i++) buf[len++] = t[i];
  }
};

// คืนความยาวที่เขียน (ไม่รวมตัวปิดท้าย)
inline size_t shape(const char *in, char *buf, size_t cap) {
  if (cap == 0) return 0;
  Out o{buf, cap};
  const char *p = in ? in : "";
  uint32_t c = next(p);
  while (c) {
    if (upperIndex(c) >= 0 || toneIndex(c) >= 0 || lower(c) || c < 0xE01 || c > 0xE2E) {
      if (c == 0xE33) { o.put(0xE4D); o.put(0xE32); } else o.put(c);  // ำ ลอย หรืออักษรอื่น
      c = next(p);
      continue;
    }
    // พยัญชนะ 1 ตัว + เครื่องหมายที่เกาะอยู่
    const uint32_t base = c;
    uint32_t up = 0, low = 0, tone = 0;
    bool am = false;
    for (c = next(p); c; c = next(p)) {
      if (upperIndex(c) >= 0 && !up) up = c;
      else if (toneIndex(c) >= 0 && !tone) tone = c;
      else if (lower(c) && !low) low = c;
      else break;
    }
    if (c == 0xE33 && !up) { am = true; up = 0xE4D; c = next(p); }
    const bool nar = tall(base), over = up != 0 || tone != 0;
    if (low && base == 0xE0D) o.put(0xF71B);
    else if (low && base == 0xE10) o.put(0xF71C);
    else if (over && base == 0xE2C) o.put(0xF71D);
    else o.put(base);
    if (low) o.put(low);
    if (up) o.put(nar ? 0xF700 + upperIndex(up) : up);
    if (tone) {
      const int t = toneIndex(tone);
      o.put(up ? (nar ? 0xF711 + t : up == 0xE4D || up == 0xE36 ? 0xF716 + t : 0xF70C + t) : nar ? 0xF707 + t : tone);
    }
    if (am) o.put(0xE32);
  }
  buf[o.len] = 0;
  return o.len;
}

}  // namespace thai
