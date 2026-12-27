// จอหน้าตู้ Smart Farm+ บนบอร์ด CYD (ESP32-2432S028R 2.8" 320x240 ทัชสกรีน)
// จ่ายไฟ 5V อย่างเดียว ต่อกล่องผ่าน Wi-Fi ของกล่องเอง ไม่ต้องตั้งค่า Wi-Fi ที่จอ
//
// คำสั่งทาง Serial 115200 (แก้ความต่างของจอแต่ละล็อต จำค่าไว้ให้):
//   i = กลับสีจอ   r = หมุน 180 องศา   c = ปรับจุดแตะ   b = สลับไดรเวอร์จอสำรอง   f = ลืมกล่องที่จับคู่
// แตะจอค้างไว้ตอนเสียบไฟ = เข้าหน้าปรับจุดแตะ
#include <Arduino.h>
#include <Preferences.h>
#define LGFX_AUTODETECT
#include <LovyanGFX.hpp>
#include <LGFX_AUTODETECT.hpp>
#include <lvgl.h>
#include "config.h"
#include "link.h"
#include "ui.h"

// ใช้เมื่อตรวจชนิดจอเองไม่ได้: ขาเดียวกับ ESP32-2432S028R, ไดรเวอร์ ILI9341
class BackupLcd : public lgfx::LGFX_Device {
  lgfx::Panel_ILI9341 _panel;
  lgfx::Bus_SPI _bus;
  lgfx::Light_PWM _light;
  lgfx::Touch_XPT2046 _touch;

 public:
  BackupLcd() {
    { auto c = _bus.config();
      c.spi_host = HSPI_HOST; c.spi_mode = 0; c.freq_write = 40000000; c.freq_read = 16000000; c.dma_channel = SPI_DMA_CH_AUTO;
      c.pin_sclk = 14; c.pin_mosi = 13; c.pin_miso = 12; c.pin_dc = 2;
      _bus.config(c); _panel.setBus(&_bus); }
    { auto c = _panel.config();
      c.pin_cs = 15; c.pin_rst = -1; c.pin_busy = -1; c.offset_rotation = 2; c.bus_shared = false;
      _panel.config(c); }
    { auto c = _light.config();
      c.pin_bl = 21; c.freq = 12000; c.pwm_channel = 7;
      _light.config(c); _panel.setLight(&_light); }
    { auto c = _touch.config();
      c.x_min = 300; c.x_max = 3900; c.y_min = 3700; c.y_max = 200; c.pin_int = -1; c.bus_shared = false; c.spi_host = -1;
      c.pin_sclk = 25; c.pin_mosi = 32; c.pin_miso = 39; c.pin_cs = 33;
      _touch.config(c); _panel.setTouch(&_touch); }
    setPanel(&_panel);
  }
};

static LGFX autoLcd;
static BackupLcd backupLcd;
static lgfx::LGFX_Device *lcd = &autoLcd;
static Preferences prefs;
static constexpr int W = 320, H = 240, LINES = 24;
static lv_disp_draw_buf_t drawBuf;
static lv_disp_drv_t dispDrv;
static lv_indev_drv_t touchDrv;

static void flush(lv_disp_drv_t *d, const lv_area_t *a, lv_color_t *p) {
  if (lcd->getStartCount() == 0) lcd->startWrite();
  lcd->pushImageDMA(a->x1, a->y1, a->x2 - a->x1 + 1, a->y2 - a->y1 + 1, reinterpret_cast<lgfx::swap565_t *>(p));
  lv_disp_flush_ready(d);  // LovyanGFX รอ DMA รอบก่อนให้เอง และมี 2 บัฟเฟอร์สลับกัน
}

static void readTouch(lv_indev_drv_t *, lv_indev_data_t *d) {
  static lv_coord_t x = 0, y = 0;
  int32_t tx, ty;
  if (lcd->getTouch(&tx, &ty)) {
    x = constrain(tx, 0, W - 1);
    y = constrain(ty, 0, H - 1);
    d->state = LV_INDEV_STATE_PRESSED;
  } else {
    d->state = LV_INDEV_STATE_RELEASED;
  }
  d->point.x = x;
  d->point.y = y;
}

static void applySettings(const ui::Settings &s) {
  lcd->setBrightness(map(s.bright, 0, 100, 0, 255));
  prefs.putUChar("bright", s.bright);
  prefs.putBool("night", s.night);
}

static void calibrate() {
  uint16_t cal[8];
  lcd->waitDMA();
  lcd->fillScreen(TFT_BLACK);
  lcd->setTextColor(TFT_WHITE);
  lcd->setTextDatum(textdatum_t::middle_center);
  lcd->drawString("Touch each arrow tip", W / 2, H / 2, &fonts::Font2);
  lcd->calibrateTouch(cal, TFT_GREEN, TFT_BLACK, 18);
  prefs.putBytes("cal", cal, sizeof(cal));
}

static void startLcd() {
  const bool backup = prefs.getBool("backup", false);
  if (backup || !autoLcd.init() || autoLcd.getBoard() == lgfx::board_t::board_unknown) {
    Serial.println("[lcd] using backup driver ILI9341");
    lcd = &backupLcd;
    lcd->init();
  }
  lcd->setRotation(prefs.getUChar("rot", 1));
  if (prefs.getBool("inv", false)) lcd->invertDisplay(!lcd->getInvert());
  lcd->initDMA();
  lcd->fillScreen(0xDF9C);  // สีพื้นของหน้าจอ
  lcd->setBrightness(map(prefs.getUChar("bright", 80), 0, 100, 0, 255));
  Serial.printf("[lcd] board=%d %dx%d touch=%s\n", (int)lcd->getBoard(), (int)lcd->width(), (int)lcd->height(),
                lcd->touch() ? "yes" : "NO");
  uint16_t cal[8];
  if (prefs.getBytes("cal", cal, sizeof(cal)) == sizeof(cal)) lcd->setTouchCalibrate(cal);
  int32_t x, y;
  int held = 0;
  for (int i = 0; i < 15 && lcd->getTouch(&x, &y); ++i) { ++held; delay(100); }
  if (held == 15) calibrate();
}

static void serialCommands() {
  while (Serial.available()) {
    const char c = (char)Serial.read();
    if (c == 'i') prefs.putBool("inv", !prefs.getBool("inv", false));
    else if (c == 'r') { prefs.putUChar("rot", prefs.getUChar("rot", 1) == 1 ? 3 : 1); prefs.remove("cal"); }
    else if (c == 'b') { prefs.putBool("backup", !prefs.getBool("backup", false)); prefs.remove("cal"); }
    else if (c == 'c') calibrate();
    else if (c == 'f') { boxlink::forget(); Serial.println("[link] forgot box"); continue; }
    else continue;
    Serial.println("[cyd] saved, restarting");
    delay(200);
    ESP.restart();
  }
}

void setup() {
  Serial.begin(115200);
  Serial.printf("\nSmart Farm+ CYD %s\n", CYD_VERSION);
  prefs.begin("cyd", false);
  startLcd();

  lv_init();
  auto *a = static_cast<lv_color_t *>(heap_caps_malloc(W * LINES * sizeof(lv_color_t), MALLOC_CAP_DMA));
  auto *b = static_cast<lv_color_t *>(heap_caps_malloc(W * LINES * sizeof(lv_color_t), MALLOC_CAP_DMA));
  lv_disp_draw_buf_init(&drawBuf, a, b, W * LINES);
  lv_disp_drv_init(&dispDrv);
  dispDrv.hor_res = W;
  dispDrv.ver_res = H;
  dispDrv.flush_cb = flush;
  dispDrv.draw_buf = &drawBuf;
  lv_disp_drv_register(&dispDrv);
  lv_indev_drv_init(&touchDrv);
  touchDrv.type = LV_INDEV_TYPE_POINTER;
  touchDrv.read_cb = readTouch;
  lv_indev_drv_register(&touchDrv);

  boxlink::begin();
  ui::Settings s;
  s.bright = prefs.getUChar("bright", 80);
  s.night = prefs.getBool("night", false);
  ui::begin(ui::Host{boxlink::send, applySettings}, s);
  Serial.printf("[cyd] ready, free heap %u\n", (unsigned)ESP.getFreeHeap());
}

void loop() {
  static uint32_t last = millis(), lastTick = 0, lastLog = 0;
  const uint32_t now = millis();
  lv_tick_inc(now - last);
  last = now;
  boxlink::pump();
  lv_timer_handler();
  if (now - lastTick >= 200) { lastTick = now; ui::tick(); }
  if (now - lastLog >= 60000) {
    lastLog = now;
    Serial.printf("[cyd] heap %u min %u\n", (unsigned)ESP.getFreeHeap(), (unsigned)ESP.getMinFreeHeap());
  }
  serialCommands();
  delay(2);
}
