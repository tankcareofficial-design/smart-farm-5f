#pragma once
// NVS จำลอง: เลียนข้อจำกัดจริง ข้อความ (putString) ยาวเกิน 4000 ไบต์บันทึกไม่ได้
#include <map>
#include "Arduino.h"
class Preferences {
 public:
  std::map<std::string, std::string> kv;
  int writes = 0;
  bool begin(const char *, bool) { return true; }
  void end() {}
  bool isKey(const char *k) { return kv.count(k) > 0; }
  bool remove(const char *k) { return kv.erase(k) > 0; }
  size_t putString(const char *k, const String &v) { if (v.length() >= 4000) return 0; ++writes; kv[k] = v.s; return v.length(); }
  String getString(const char *k, const char *d) { return kv.count(k) ? String(kv[k]) : String(d); }
  size_t putBytes(const char *k, const void *p, size_t n) { ++writes; kv[k] = std::string((const char *)p, n); return n; }
  size_t getBytesLength(const char *k) { return kv.count(k) ? kv[k].size() : 0; }
  size_t getBytes(const char *k, void *p, size_t n) { const auto &v = kv[k]; if (v.size() > n) return 0; memcpy(p, v.data(), v.size()); return v.size(); }
  size_t putUInt(const char *k, uint32_t v) { ++writes; kv[k] = std::to_string(v); return 4; }
  uint32_t getUInt(const char *k, uint32_t d) { return kv.count(k) ? (uint32_t)std::stoul(kv[k]) : d; }
  size_t putBool(const char *k, bool v) { ++writes; kv[k] = v ? "1" : "0"; return 1; }
  bool getBool(const char *k, bool d) { return kv.count(k) ? kv[k] == "1" : d; }
};
