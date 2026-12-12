#pragma once
// บันทึกเหตุการณ์เปิด-ปิดรีเลย์ (ไม่ผูกฮาร์ดแวร์ ทดสอบบนคอมได้)
// หนึ่งแถว CSV ต่อการเปิดหนึ่งครั้ง: start_epoch_local,duration_s,channel(1-8),source
// source: ai | mist | schedule | manual  (ตัดสินตอนเริ่มเปิด)
#include <stdint.h>
#include <stdio.h>

namespace relayev {

enum class Src : uint8_t { Manual, Schedule, Ai, Mist };
inline const char *srcText(Src s) {
  switch (s) { case Src::Ai: return "ai"; case Src::Mist: return "mist"; case Src::Schedule: return "schedule"; default: return "manual"; }
}

struct Event { uint32_t start = 0; uint32_t dur = 0; uint8_t ch = 0; Src src = Src::Manual; };

inline size_t formatEvent(char *buf, size_t n, const Event &e) {
  const int w = snprintf(buf, n, "%lu,%lu,%u,%s\n", (unsigned long)e.start, (unsigned long)e.dur,
                         (unsigned)(e.ch + 1), srcText(e.src));
  return (w < 0 || (size_t)w >= n) ? 0 : (size_t)w;
}

// ติดตามการเปลี่ยนสถานะทุกวินาที คืนเหตุการณ์ที่ปิดแล้ว
class Tracker {
 public:
  // srcOf(ch) เรียกเฉพาะตอนช่องเพิ่งเปิด; out ต้องมีที่ 8 ช่อง; คืนจำนวนเหตุการณ์ที่จบ
  template <typename F>
  int feed(uint32_t nowS, uint32_t epoch, uint8_t mask, F srcOf, Event *out) {
    int n = 0;
    for (uint8_t ch = 0; ch < 8; ch++) {
      const bool on = mask & (1U << ch);
      if (on && !_on[ch]) {
        _on[ch] = true; _startS[ch] = nowS; _startEpoch[ch] = epoch; _src[ch] = srcOf(ch);
      } else if (!on && _on[ch]) {
        _on[ch] = false;
        Event e; e.ch = ch; e.src = _src[ch]; e.dur = nowS - _startS[ch];
        e.start = _startEpoch[ch];
        if (e.dur > 0) out[n++] = e;
      }
    }
    return n;
  }
  bool isOn(uint8_t ch) const { return ch < 8 && _on[ch]; }
  uint32_t onSince(uint8_t ch, uint32_t nowS) const { return isOn(ch) ? nowS - _startS[ch] : 0; }
  Src srcOf(uint8_t ch) const { return ch < 8 ? _src[ch] : Src::Manual; }

 private:
  bool _on[8] = {false};
  uint32_t _startS[8] = {0}, _startEpoch[8] = {0};
  Src _src[8] = {Src::Manual};
};

}  // namespace relayev
