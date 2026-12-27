// สร้างโดย tools/cyd_assets/make_assets.py ห้ามแก้มือ
#pragma once
#include <lvgl.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef enum {
  IC_OK,
  IC_TANK,
  IC_SOIL,
  IC_TEMP,
  IC_WIFI,
  IC_HUM,
  IC_LOCK,
  IC_PLANT,
  IC_THIRSTY,
  IC_DEVICE,
  IC_CHART,
  IC_BELL,
  IC_BELL_QUIET,
  IC_WEATHER,
  IC_GEAR,
  IC_PHONE,
  IC_SUN,
  IC_POWER,
  IC_MOON,
  IC_PUMP,
  IC_DRIP,
  IC_FAN_BASE,
  IC_FAN_BLADE,
  IC_LAMP,
  IC_MIST,
  IC_BRIGHT,
  IC_NIGHT,
  IC_SHOW,
  IC_BOX,
  IC_OFFLINE,
  IC_STOP,
} icon_id_t;
typedef struct { icon_id_t id; uint8_t size; lv_img_dsc_t img; } icon_entry_t;
extern const icon_entry_t icon_table[];
extern const int icon_count;
extern const lv_img_dsc_t img_back;
extern const lv_font_t th700_13;
extern const lv_font_t th700_14;
extern const lv_font_t th700_15;
extern const lv_font_t th700_16;
extern const lv_font_t th700_17;
extern const lv_font_t th700_18;
extern const lv_font_t th700_19;
extern const lv_font_t th700_21;
extern const lv_font_t th600_13;
extern const lv_font_t th600_14;
extern const lv_font_t th600_15;
extern const lv_font_t th600_16;
extern const lv_font_t th700_23;
extern const lv_font_t th700_27;
extern const lv_font_t th700_34;
extern const lv_font_t th700_24;
extern const lv_font_t th700_25;
extern const lv_font_t th700_40;
extern const lv_font_t th700_48;
extern const lv_font_t th700_56;
#ifdef __cplusplus
}
#endif
