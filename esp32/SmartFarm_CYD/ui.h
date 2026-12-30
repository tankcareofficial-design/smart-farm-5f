#pragma once
// หน้าจอทั้งหมด (LVGL 8, 320x240) ตามม็อคอัพ "จอ CYD Smart Farm+" — ไม่มีโค้ดฮาร์ดแวร์ รันบนคอมเพื่อถ่ายภาพได้
#include <lvgl.h>
#include "farm_model.h"

namespace ui {

enum CmdType : uint8_t { C_RELAY, C_STOP, C_RELEASE, C_HISTORY, C_RETRY, C_PAIR, C_PAIR_CANCEL };
struct Cmd { CmdType type; uint8_t ch; bool on; uint32_t seconds; };
enum Result : uint8_t { RES_OK, RES_NEED_PAIR, RES_LOCKED, RES_WATER, RES_FAILED };

struct Settings { uint8_t bright = 80; bool night = false; };
struct Host {
  void (*send)(const Cmd &);         // ส่งงานให้ส่วนเครือข่าย (ไม่บล็อก)
  void (*settings)(const Settings &);  // ปรับแสง + จำค่า
};

enum Page : uint8_t { P_HOME, P_VALUES, P_DEVICES, P_TIMER, P_RUNNING, P_GRAPH, P_ALERTS, P_WEATHER, P_SETTINGS, P_PAIR,
                      P_SHOW, P_STOPPED, P_OFFLINE };

void begin(const Host &host, const Settings &s);
void setState(const farm::State &s);    // ได้ข้อมูลใหม่จากกล่อง
void setHistory(const farm::History &h);
void setLink(bool online, bool searching);
void onResult(const Cmd &cmd, Result r);
void onPaired();
void tick();                            // เรียกทุก ~200 ms
void open(Page p, int arg = 0);         // ใช้ตอนถ่ายภาพ/ทดสอบ
Page page();

}  // namespace ui
