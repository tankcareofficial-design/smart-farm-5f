#pragma once
#include <Arduino.h>
#include <ArduinoJson.h>
#include <Preferences.h>
#include "Config.h"

struct RelayState {
  bool on;
  String name;
};

class RelayManager {
 public:
  void begin(Preferences &preferences);
  bool set(size_t channel, bool on);
  // Returns true when the channel is valid and the requested state is applied.
  // Optional changed reports whether GPIO state actually changed.
  bool setTransient(size_t channel, bool on, bool *changed = nullptr);
  // คืนสถานะช่องที่ผู้ใช้สั่งเปิดไว้ก่อนไฟดับ คืน mask ของช่องที่เปิดกลับ
  uint32_t restorePersistedManualState(uint32_t excludedChannelsMask);
  void clearPersistedChannel(size_t channel);
  // ช่องที่ห้ามเปิด (เช่น ปั๊มตอนน้ำหมด): ปิดทันทีและปฏิเสธคำสั่งเปิดทุกทาง
  void setBlocked(uint32_t mask);
  bool blocked(size_t channel) const { return channel < RELAY_COUNT && (_blockedMask & (1UL << channel)) != 0; }
  bool toggle(size_t channel);
  bool get(size_t channel) const;
  size_t count() const;
  void writeJson(JsonArray array) const;

 private:
  RelayState _relays[RELAY_COUNT];
  Preferences *_preferences = nullptr;
  uint32_t _persistedMask = 0;
  uint32_t _manualMask = 0;  // ช่องที่เปิดด้วยคำสั่งผู้ใช้ (ไม่รวมตาราง/AI/พ่นหมอก)
  uint32_t _blockedMask = 0;
  bool _hasPersistedState = false;

  void applyHardware(size_t channel);
  void persistState();
  uint32_t currentMask() const;
};
