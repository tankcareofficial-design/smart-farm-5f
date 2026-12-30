// วาดทุกหน้าของจอ CYD เป็นไฟล์ PPM บนคอม + ตรวจกติกา (ใช้โค้ดหน้าจอชุดเดียวกับที่ลงบอร์ด)
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>
#include "../../esp32/SmartFarm_CYD/thai_shape.h"
#include "../../esp32/SmartFarm_CYD/ui.h"

static lv_color_t fb[320 * 240], buf[320 * 24];
static std::vector<ui::Cmd> sent;
static int fails = 0, px = 0, py = 0;
static bool down = false;
static ui::Settings saved;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

static void flush(lv_disp_drv_t *d, const lv_area_t *a, lv_color_t *p) {
  for (int y = a->y1; y <= a->y2; y++) for (int x = a->x1; x <= a->x2; x++) fb[y * 320 + x] = *p++;
  lv_disp_flush_ready(d);
}
static void touch(lv_indev_drv_t *, lv_indev_data_t *d) {
  d->point.x = px; d->point.y = py;
  d->state = down ? LV_INDEV_STATE_PRESSED : LV_INDEV_STATE_RELEASED;
}
static void run(int ms) {
  for (int t = 0; t < ms; t += 5) { lv_tick_inc(5); lv_timer_handler(); if (t % 200 == 0) ui::tick(); }
}
static void press(int x, int y, int ms) { px = x; py = y; down = true; run(ms); down = false; run(80); }
static void tap(int x, int y) { press(x, y, 80); }
static void shot(const char *dir, const char *name) {
  lv_refr_now(nullptr);
  FILE *f = fopen((std::string(dir) + "/" + name + ".ppm").c_str(), "wb");
  fprintf(f, "P6 320 240 255\n");
  for (lv_color_t c : fb) { const uint32_t v = lv_color_to32(c); fputc(v >> 16 & 255, f); fputc(v >> 8 & 255, f); fputc(v & 255, f); }
  fclose(f);
}
static farm::State load(const char *json) {
  JsonDocument d;
  CHECK(!deserializeJson(d, json));
  farm::State s;
  CHECK(farm::parseState(d, s));
  return s;
}
static void feed(const farm::State &s) { ui::setLink(true, false); ui::setState(s); run(250); }

#define CH_REST "{\"on\":false},{\"on\":false},{\"on\":false},{\"on\":false}]"
static const char *GOOD = R"({"ok":true,"em":false,"t":1798364460,"net":true,"s":{"soil":46,"temp":33.4,"hum":61,"water":72,"lux":18400,"volt":12.3},"ch":[
{"n":"ปั๊มน้ำหลังบ้าน","ty":"pump","on":false,"m":"manual"},{"n":"รดน้ำผักบุ้ง","ty":"valve","on":false,"m":"sensor","cm":"soil_moisture","co":"<","cv":30},
{"n":"พัดลมโรงเรือน","ty":"fan","on":true,"m":"sensor","cm":"temperature","co":">","cv":32},{"n":"ไฟแปลงเพาะ","ty":"light","on":false,"m":"time","at":1080},)" CH_REST
R"(,"wx":{"now":33,"code":3,"rain":60,"p":[[29,1,10],[33,61,60],[27,1,20]]}})";

int main(int argc, char **argv) {
  const char *dir = argc > 1 ? argv[1] : ".";
  setvbuf(stdout, nullptr, _IONBF, 0);
  lv_init();
  static lv_disp_draw_buf_t db;
  lv_disp_draw_buf_init(&db, buf, nullptr, 320 * 24);
  static lv_disp_drv_t dd;
  lv_disp_drv_init(&dd);
  dd.hor_res = 320; dd.ver_res = 240; dd.flush_cb = flush; dd.draw_buf = &db;
  lv_disp_drv_register(&dd);
  static lv_indev_drv_t id;
  lv_indev_drv_init(&id);
  id.type = LV_INDEV_TYPE_POINTER; id.read_cb = touch;
  lv_indev_drv_register(&id);
  ui::Host h{[](const ui::Cmd &c) { sent.push_back(c); }, [](const ui::Settings &s) { saved = s; }};
  ui::begin(h, {80, false});
  run(300);
  CHECK(ui::page() == ui::P_OFFLINE);
  shot(dir, "searching");
  ui::setLink(false, false);
  run(300);
  shot(dir, "offline");

  farm::State good = load(GOOD);
  farm::History hi;
  static const float soil[] = {47, 44, 41, 39, 55, 54, 53, 52, 51, 50, 49, 48, 46};
  for (int m = 0; m < farm::GRAPHS; m++) for (int i = 0; i < farm::POINTS; i++) hi.d[m][i] = (soil[i / 2] + soil[(i + 1) / 2]) / 2;
  hi.ok = true; hi.epoch = good.epoch;
  feed(good);
  CHECK(ui::page() == ui::P_HOME);
  struct { const char *n; ui::Page p; int arg; } all[] = {
      {"home", ui::P_HOME, 0}, {"values", ui::P_VALUES, 0}, {"devices", ui::P_DEVICES, 0}, {"devices2", ui::P_DEVICES, 1},
      {"timer", ui::P_TIMER, 0}, {"graph", ui::P_GRAPH, 0}, {"alerts", ui::P_ALERTS, 0}, {"weather", ui::P_WEATHER, 0},
      {"settings", ui::P_SETTINGS, 0}, {"pair", ui::P_PAIR, 0}, {"show", ui::P_SHOW, 0}, {"running_auto", ui::P_RUNNING, 2}};
  for (int night = 0; night < 2; night++) {
    if (night) { ui::open(ui::P_SETTINGS); tap(160, 90); CHECK(saved.night); }
    for (auto &a : all) {
      ui::open(a.p, a.arg);
      if (a.p == ui::P_GRAPH) ui::setHistory(hi);
      run(20);
      shot(dir, (std::string(a.n) + (night ? "_dark" : "")).c_str());
      run(7000);  // ให้ภาพเคลื่อนไหวเดินครบรอบ
    }
  }
  ui::open(ui::P_SETTINGS); tap(160, 90); CHECK(!saved.night);
  tap(55, 90); CHECK(saved.bright == 100); tap(55, 90); CHECK(saved.bright == 20);

  // เดินจริงด้วยการแตะ: เมนู -> อุปกรณ์ -> ปั๊ม -> 15 นาที -> กล่องตอบ -> ปิด
  ui::open(ui::P_HOME); sent.clear();
  tap(160, 85); CHECK(ui::page() == ui::P_DEVICES);
  tap(60, 90); CHECK(ui::page() == ui::P_TIMER);
  tap(265, 90); CHECK(ui::page() == ui::P_RUNNING);
  CHECK(sent.size() == 1 && sent[0].type == ui::C_RELAY && sent[0].ch == 0 && sent[0].on && sent[0].seconds == 900);
  ui::onResult(sent[0], ui::RES_OK);
  shot(dir, "running_wait");
  farm::State on = good;
  on.ch[0].on = on.ch[0].hand = true; on.ch[0].left = 840;
  feed(on); CHECK(ui::page() == ui::P_RUNNING);
  shot(dir, "running");
  ui::open(ui::P_HOME); run(20); shot(dir, "home_pump");
  ui::open(ui::P_RUNNING, 0); sent.clear();
  tap(160, 208); CHECK(ui::page() == ui::P_DEVICES && sent.size() == 1 && !sent[0].on);
  feed(good);

  // จอยังไม่จับคู่: พาไปหน้าจับคู่ แล้วทำคำสั่งเดิมต่อ
  ui::open(ui::P_TIMER, 0); sent.clear(); tap(160, 90);
  ui::Cmd c5 = sent[0]; ui::onResult(c5, ui::RES_NEED_PAIR); run(250);
  CHECK(ui::page() == ui::P_PAIR && sent.back().type == ui::C_PAIR);
  shot(dir, "pair_screen");
  ui::onPaired(); run(250); CHECK(sent.back().type == ui::C_RELAY && sent.back().seconds == 300 && ui::page() == ui::P_RUNNING);
  shot(dir, "paired");
  run(9000); CHECK(ui::page() == ui::P_DEVICES);  // กล่องไม่เปิดให้ -> ไม่ค้างหน้าเดิม
  shot(dir, "no_answer");
  run(4000);

  // ปุ่มหยุด: ห้ามขึ้นว่าหยุดแล้วก่อนกล่องยืนยัน
  sent.clear(); tap(286, 24);
  CHECK(sent.size() == 1 && sent[0].type == ui::C_STOP && ui::page() == ui::P_STOPPED);
  shot(dir, "stopping");
  ui::onResult(sent[0], ui::RES_FAILED); run(250); shot(dir, "stop_failed");
  sent.clear(); tap(160, 200); CHECK(sent.size() == 1 && sent[0].type == ui::C_STOP);
  ui::onResult(sent[0], ui::RES_OK);
  farm::State em = good; em.stopped = true;
  feed(em); CHECK(ui::page() == ui::P_STOPPED); shot(dir, "stopped");
  sent.clear(); press(160, 200, 1000); CHECK(sent.empty());   // แตะสั้นไม่ปลด
  press(160, 200, 2300); CHECK(sent.size() == 1 && sent[0].type == ui::C_RELEASE);
  feed(good); CHECK(ui::page() == ui::P_HOME);

  // โหมดโชว์: แตะค้าง 2 วินาทีจึงออก
  ui::open(ui::P_SHOW); press(120, 215, 900); CHECK(ui::page() == ui::P_SHOW);
  press(120, 215, 2300); CHECK(ui::page() == ui::P_HOME);

  // น้ำใกล้หมด -> เติมแล้ว
  farm::State low = good; low.v[farm::WATER] = 9; low.v[farm::SOIL] = 21;
  feed(low); shot(dir, "low");
  ui::open(ui::P_ALERTS); run(20); shot(dir, "alerts_low");
  ui::open(ui::P_VALUES); run(20); shot(dir, "values_low");
  ui::open(ui::P_SHOW); run(20); shot(dir, "show_low");
  farm::State back = good; feed(back); ui::open(ui::P_ALERTS); run(20); shot(dir, "alerts_done");

  // น้ำหมด: แตะปั๊มแล้วบอกเหตุผล ไม่ส่งคำสั่ง
  farm::State wl = good; wl.v[farm::WATER] = 7; strcpy(wl.ch[0].why, "water_low");
  feed(wl); ui::open(ui::P_DEVICES); sent.clear(); tap(60, 90);
  CHECK(ui::page() == ui::P_DEVICES && sent.empty()); shot(dir, "water_low");
  run(4000); ui::open(ui::P_TIMER, 0); tap(160, 90); ui::onResult(sent[0], ui::RES_WATER); run(250);
  CHECK(ui::page() == ui::P_DEVICES); shot(dir, "water_refused"); run(4000);

  // โพรบดินหลุด -> เสียบกลับ
  farm::State pb = load(R"({"ok":true,"em":false,"t":1798364460,"net":true,"probe":"open","s":{"temp":31,"hum":61,"water":72},"ch":[{"n":"รดน้ำผักบุ้ง","ty":"valve","on":false,"m":"sensor","cm":"soil_moisture","co":"<","cv":30,"w":"sensor_unavailable:soil_moisture"},{"on":false},{"on":false},{"on":false},)" CH_REST "}");
  CHECK(pb.probeOpen); feed(pb);
  ui::open(ui::P_HOME); run(20); shot(dir, "probe_home");
  ui::open(ui::P_VALUES); run(20); shot(dir, "probe_values");
  ui::open(ui::P_ALERTS); run(20); shot(dir, "probe_alerts");
  ui::open(ui::P_SHOW); run(20); shot(dir, "probe_show");
  feed(good); ui::open(ui::P_ALERTS); run(20); shot(dir, "probe_fixed");

  // ไม่มีเซ็นเซอร์/นาฬิกา/เน็ตเลย + ชื่อยาว
  farm::State none = load(R"({"ok":true,"em":false,"t":0,"net":false,"s":{},"ch":[{"n":"ปั๊มน้ำหยดแปลงผักสวนครัวหลังบ้านคุณยายตัวที่หนึ่ง","ty":"pump","on":true,"left":7300,"hand":true,"m":"manual"},{"on":true},{"n":"พ่นหมอก","ty":"fogger","on":true,"m":"mist"},{"n":"AI","ty":"pump","on":false,"m":"ai","w":"clock_invalid"},)" CH_REST "}");
  feed(none);
  struct { const char *n; ui::Page p; int arg; } bare[] = {{"none_home", ui::P_HOME, 0}, {"none_values", ui::P_VALUES, 0}, {"none_devices", ui::P_DEVICES, 0},
      {"none_running", ui::P_RUNNING, 0}, {"none_weather", ui::P_WEATHER, 0}, {"none_show", ui::P_SHOW, 0}, {"none_alerts", ui::P_ALERTS, 0}};
  for (auto &a : bare) { ui::open(a.p, a.arg); run(20); shot(dir, a.n); }
  ui::setLink(false, false); run(250); CHECK(ui::page() == ui::P_OFFLINE);

  // กติกาข้อมูล
  char t[96];
  farm::dateText(good.epoch, t, sizeof(t)); CHECK(!strcmp(t, "อาทิตย์ 27 ธ.ค."));
  farm::dateText(1835395200, t, sizeof(t)); CHECK(strstr(t, "29 ก.พ."));  // 2028-02-29
  farm::clockText(good.epoch, t, sizeof(t)); CHECK(!strcmp(t, "09:41"));
  farm::leftText(4800, t, sizeof(t)); CHECK(!strcmp(t, "1:20 ชม."));
  farm::Alerts a; farm::State s; s.v[farm::WATER] = 14; a.feed(s); CHECK(a.count() == 1);
  s.v[farm::WATER] = 17; a.feed(s); CHECK(a.count() == 1);  // ยังไม่พ้นระยะกันแกว่ง
  s.v[farm::WATER] = 21; a.feed(s); CHECK(a.count() == 0 && a.done[0].kind == farm::A_WATER);
  s.v[farm::WATER] = 5; a.feed(s); s.v[farm::WATER] = NAN; a.feed(s); CHECK(a.count() == 0);
  char sb[8]; CHECK(thai::shape("กี่กี่กี่", sb, sizeof(sb)) < sizeof(sb));  // บัฟเฟอร์เล็กไม่ล้น
  { JsonDocument d; deserializeJson(d, "{\"ok\":false}"); CHECK(!farm::parseState(d, s)); deserializeJson(d, "{\"ok\":true}"); CHECK(!farm::parseState(d, s)); }
  printf("cyd_sim %s (%d failures)\n", fails ? "FAIL" : "PASS", fails);
  return fails != 0;
}
