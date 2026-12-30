#pragma once
#include <stdint.h>
static constexpr char CYD_VERSION[] = "cyd-3";
static constexpr char BOX_PREFIX[] = "SmartFarm-";       // ต้องตรงกับ WIFI_AP_PREFIX ของกล่อง
static constexpr char BOX_PASSWORD[] = "smartfarm123";   // รหัสตั้งค่าของกล่อง; ถ้ากล่องล็อก Wi-Fi จอจะได้รหัสประจำกล่องมาเองหลังจับคู่
static constexpr char BOX_URL[] = "http://192.168.4.1";
static constexpr uint32_t POLL_MS = 2000;
static constexpr uint32_t LOST_MS = 10000;     // เงียบเกินนี้ = ขึ้นหน้า "จอยังต่อกล่องไม่ได้"
static constexpr uint32_t SEARCH_MS = 20000;   // ช่วงแรกขึ้นว่า "กำลังหากล่อง"
