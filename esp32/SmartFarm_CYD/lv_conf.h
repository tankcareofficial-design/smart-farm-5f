// ค่าตั้ง LVGL 8.3 ของจอ (CI คัดลอกไปวางข้างโฟลเดอร์ไลบรารี lvgl)
#ifndef LV_CONF_H
#define LV_CONF_H
#include <stdint.h>
#define LV_COLOR_DEPTH 16
#define LV_COLOR_16_SWAP 1  // ส่ง DMA ตรงได้ ไอคอนเก็บไบต์สูงก่อน
#define LV_MEM_CUSTOM 1
#define LV_MEM_CUSTOM_INCLUDE <stdlib.h>
#define LV_MEM_CUSTOM_ALLOC malloc
#define LV_MEM_CUSTOM_FREE free
#define LV_MEM_CUSTOM_REALLOC realloc
#define LV_DISP_DEF_REFR_PERIOD 25
#define LV_INDEV_DEF_READ_PERIOD 25
#define LV_TICK_CUSTOM 0
#define LV_DPI_DEF 143
#define LV_DRAW_COMPLEX 1
#define LV_USE_LOG 0
#define LV_USE_USER_DATA 1
#define LV_FONT_MONTSERRAT_14 1
#define LV_TXT_ENC LV_TXT_ENC_UTF8
#define LV_BUILD_EXAMPLES 0
#define LV_USE_THEME_DEFAULT 0
#define LV_USE_THEME_BASIC 0
#define LV_USE_THEME_MONO 0
#define LV_USE_ANIMIMG 0
#define LV_USE_CALENDAR 0
#define LV_USE_CHART 0
#define LV_USE_COLORWHEEL 0
#define LV_USE_IMGBTN 0
#define LV_USE_KEYBOARD 0
#define LV_USE_LED 0
#define LV_USE_LIST 0
#define LV_USE_MENU 0
#define LV_USE_METER 0
#define LV_USE_MSGBOX 0
#define LV_USE_SPAN 0
#define LV_USE_SPINBOX 0
#define LV_USE_SPINNER 0
#define LV_USE_TABVIEW 0
#define LV_USE_TILEVIEW 0
#define LV_USE_WIN 0
#endif
