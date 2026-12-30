#include "ui.h"
#include "src/assets/assets.h"
#include "thai_shape.h"

using namespace farm;

namespace ui {
namespace {

// ---------- สี (ตามม็อคอัพ) ----------
struct Theme {
  uint32_t bg, card, ink, muted, off, onCard, alertBg, alertInk, tint, tab;
  uint32_t pill[4], pillInk[4];  // OK WARN BAD NONE
};
constexpr Theme LIGHT = {0xDFF1E5, 0xFFFFFF, 0x10331D, 0x4A6353, 0xDDE9E1, 0xC9F2D6, 0xFFE9E4, 0x9B2A16, 0, 0xB9E8C9,
                         {0xD8F3E3, 0xFFF0D1, 0xC62B1B, 0xDDE9E1}, {0x11633A, 0x7A4F00, 0xFFFFFF, 0x4A6353}};
constexpr Theme DARK = {0x0E1A13, 0x1E3126, 0xF1F7F2, 0xA9BDAF, 0x33493B, 0x1C5B34, 0x4A201B, 0xFFB4A6, 0x294235, 0x1C5B34,
                        {0x1E5A35, 0x5A3F0E, 0xC62B1B, 0x33493B}, {0xD9F7E3, 0xFFE3A8, 0xFFFFFF, 0xA9BDAF}};
constexpr uint32_t GREEN = 0x1E8A47, RED = 0xC62B1B, WHITE = 0xFFFFFF, DEEP = 0x143D22;

Host host{};
Settings cfg;
State st;
History hist;
Alerts alerts;
Page cur = P_HOME, shown = P_HOME;
uint32_t stateMs = 0, historyMs = 0, openMs = 0;
bool haveState = false, online = false, searching = true, pairing = false, dirty = true, queued = false;
enum StopPhase : uint8_t { S_NONE, S_SENDING, S_SENT, S_FAILED } stopPhase = S_NONE;
bool releasing = false;
uint32_t stopMs = 0, releaseMs = 0;
int pick = 0, devPage = 0, metric = SOIL;
uint32_t waitOnMs = 0;       // เพิ่งสั่งเปิด รอผลจากกล่อง
int32_t runTotal = 0;
Cmd held{};                  // คำสั่งที่รอจับคู่
bool hasHeld = false;
uint32_t signature = 0;

const Theme &th() { return cfg.night ? DARK : LIGHT; }
lv_color_t hex(uint32_t c) { return lv_color_hex(c); }

// ---------- ชิ้นส่วนพื้นฐาน ----------
const lv_img_dsc_t *icon(icon_id_t id, int size) {
  for (int i = 0; i < icon_count; i++) if (icon_table[i].id == id && icon_table[i].size == size) return &icon_table[i].img;
  return nullptr;
}

lv_obj_t *box(lv_obj_t *p, int x, int y, int w, int h, int r, uint32_t color) {
  lv_obj_t *o = lv_obj_create(p);
  lv_obj_remove_style_all(o);
  lv_obj_set_pos(o, x, y);
  lv_obj_set_size(o, w, h);
  lv_obj_set_style_radius(o, r, 0);
  lv_obj_set_style_bg_color(o, hex(color), 0);
  lv_obj_set_style_bg_opa(o, LV_OPA_COVER, 0);
  lv_obj_clear_flag(o, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_clear_flag(o, LV_OBJ_FLAG_CLICKABLE);
  return o;
}

void paint(lv_obj_t *o, uint32_t color) {
  lv_obj_set_style_bg_color(o, hex(color), 0);
  lv_obj_set_style_bg_color(o, lv_color_mix(hex(0x10331D), hex(color), 40), LV_STATE_PRESSED);
}

lv_obj_t *button(lv_obj_t *p, int x, int y, int w, int h, int r, uint32_t color, lv_event_cb_t cb, intptr_t arg = 0) {
  lv_obj_t *o = box(p, x, y, w, h, r, color);
  paint(o, color);
  lv_obj_add_flag(o, LV_OBJ_FLAG_CLICKABLE);
  if (cb) lv_obj_add_event_cb(o, cb, LV_EVENT_CLICKED, reinterpret_cast<void *>(arg));
  return o;
}

void set(lv_obj_t *l, const char *s) {  // เขียนใหม่เฉพาะเมื่อข้อความเปลี่ยน
  uint32_t h = 2166136261u;
  for (const char *c = s; *c; c++) h = (h ^ (uint8_t)*c) * 16777619u;
  if ((uintptr_t)lv_obj_get_user_data(l) == (uintptr_t)h) return;
  lv_obj_set_user_data(l, reinterpret_cast<void *>((uintptr_t)h));
  char buf[256];
  thai::shape(s, buf, sizeof(buf));
  lv_label_set_text(l, buf);
}

lv_obj_t *text(lv_obj_t *p, int x, int y, int w, int line, const lv_font_t *f, uint32_t color, const char *s,
               lv_text_align_t al = LV_TEXT_ALIGN_LEFT) {
  lv_obj_t *l = lv_label_create(p);
  lv_obj_set_pos(l, x, y + (line - f->line_height) / 2);
  lv_obj_set_width(l, w);
  lv_obj_set_style_text_font(l, f, 0);
  lv_obj_set_style_text_color(l, hex(color), 0);
  lv_obj_set_style_text_align(l, al, 0);
  lv_obj_set_style_text_line_space(l, line - f->line_height, 0);
  bool two = strchr(s, '\n') != nullptr;
  lv_label_set_long_mode(l, LV_LABEL_LONG_DOT);
  lv_obj_set_height(l, f->line_height + (two ? line : 0));
  set(l, s);
  return l;
}

int width(const char *s, const lv_font_t *f) {
  char buf[256];
  thai::shape(s, buf, sizeof(buf));
  return lv_txt_get_width(buf, strlen(buf), f, 0, LV_TEXT_FLAG_NONE);
}

lv_obj_t *image(lv_obj_t *p, int x, int y, icon_id_t id, int size) {
  lv_obj_t *i = lv_img_create(p);
  lv_img_set_src(i, icon(id, size));
  lv_obj_set_pos(i, x, y);
  return i;
}

// ---------- การเคลื่อนไหว ----------
struct Key { uint16_t t; int8_t y; int8_t deg; };
int ease(int a, int b, int t0, int t1, int t) {  // ค่า x100
  if (t1 <= t0) return b * 100;
  const int k = (t - t0) * 256 / (t1 - t0);
  const int s = k * k / 256 * (768 - 2 * k) / 256;  // smoothstep
  return a * 100 + (b - a) * 100 * s / 256;
}
void play(lv_obj_t *o, const Key *k, int n, int t) {
  int i = 0;
  while (i + 1 < n - 1 && t >= k[i + 1].t) i++;
  lv_img_set_angle(o, (int16_t)(((ease(k[i].deg, k[i + 1].deg, k[i].t, k[i + 1].t, t) / 10) + 3600) % 3600));
  const int base = (int)(intptr_t)lv_obj_get_user_data(o);
  const int y = base + (ease(k[i].y, k[i + 1].y, k[i].t, k[i + 1].t, t) - 50) / 100;
  if (lv_obj_get_style_y(o, 0) != y) lv_obj_set_y(o, y);
}
void hopCb(void *o, int32_t t) {
  static const Key k[] = {{0, 0, 0}, {4800, 0, 0}, {5160, -6, -7}, {5460, 0, 5}, {5700, -3, -2}, {6000, 0, 0}};
  play((lv_obj_t *)o, k, 6, t);
}
void ringCb(void *o, int32_t t) {
  static const Key k[] = {{0, 0, 0}, {960, 0, 0}, {1056, 0, 15}, {1152, 0, -15}, {1248, 0, 15}, {1344, 0, -15}, {1600, 0, 0}};
  play((lv_obj_t *)o, k, 7, t);
}
void swayCb(void *o, int32_t t) {
  static const Key k[] = {{0, 0, -4}, {1600, 0, 4}, {3200, 0, -4}};
  play((lv_obj_t *)o, k, 3, t);
}
void spinCb(void *o, int32_t a) { lv_img_set_angle((lv_obj_t *)o, (int16_t)a); }
void workCb(void *o, int32_t t) {
  lv_obj_t *i = (lv_obj_t *)o;
  const int up = t < 350 ? ease(0, 100, 0, 350, t) / 100 : ease(100, 0, 350, 700, t) / 100;
  lv_img_set_zoom(i, (uint16_t)(256 + up / 10));
  const int y = (int)(intptr_t)lv_obj_get_user_data(i) - (up + 25) / 50;
  if (lv_obj_get_style_y(i, 0) != y) lv_obj_set_y(i, y);
}
void animate(lv_obj_t *o, lv_anim_exec_xcb_t cb, int to, int ms, int delay = 0) {
  lv_obj_set_user_data(o, reinterpret_cast<void *>((intptr_t)lv_obj_get_style_y(o, 0)));
  lv_anim_t a;
  lv_anim_init(&a);
  lv_anim_set_var(&a, o);
  lv_anim_set_exec_cb(&a, cb);
  lv_anim_set_values(&a, 0, to);
  lv_anim_set_time(&a, ms);
  lv_anim_set_delay(&a, delay);
  lv_anim_set_repeat_count(&a, LV_ANIM_REPEAT_INFINITE);
  lv_anim_start(&a);
}
void sway(lv_obj_t *o) { animate(o, swayCb, 3200, 3200); }

icon_id_t typeIcon(const Channel &c) {
  if (!c.used) return IC_DEVICE;
  switch (c.type) {
    case T_PUMP: return IC_PUMP; case T_VALVE: return IC_DRIP; case T_FAN: return IC_FAN_BASE;
    case T_LIGHT: return IC_LAMP; case T_FOGGER: return IC_MIST; default: return IC_DEVICE;
  }
}
void deviceImage(lv_obj_t *p, int x, int y, int size, const Channel &c, bool on) {
  const icon_id_t id = typeIcon(c);
  lv_obj_t *i = image(p, x, y, id, size);
  if (id == IC_FAN_BASE) {
    lv_obj_t *b = image(p, x, y, IC_FAN_BLADE, size);
    lv_img_set_pivot(b, (lv_coord_t)(size / 2), (lv_coord_t)((size * 422 + 500) / 1000));
    if (on) animate(b, spinCb, 3600, 900);
  } else if (on) animate(i, workCb, 700, 700);
}

// ---------- เปลี่ยนหน้า ----------
void rebuild();
void applyCb(void *) { queued = false; rebuild(); }
void later() {  // ห้ามลบปุ่มระหว่างที่ปุ่มกำลังส่งเหตุการณ์
  dirty = true;
  if (!queued) { queued = true; lv_async_call(applyCb, nullptr); }
}
void go(Page p) { cur = p; openMs = lv_tick_get(); later(); }
void send(CmdType t, int ch = 0, bool on = false, uint32_t s = 0) {
  if (host.send) host.send(Cmd{t, (uint8_t)ch, on, s});
}
void goCb(lv_event_t *e) {
  const Page p = (Page)(intptr_t)lv_event_get_user_data(e);
  if (cur == P_PAIR && pairing) { pairing = false; hasHeld = false; releasing = false; send(C_PAIR_CANCEL); }
  if (p == P_DEVICES && cur == P_HOME) devPage = 0;
  go(p);
}
void wantHistory() { historyMs = lv_tick_get(); send(C_HISTORY); }

void beginStop() {
  stopPhase = S_SENDING;
  stopMs = lv_tick_get();
  releasing = false;
  pairing = false;
  hasHeld = false;
  send(C_STOP);
  later();
}
void stopCb(lv_event_t *) { beginStop(); }

int32_t elapsed() { return (int32_t)((lv_tick_get() - stateMs) / 1000); }
int32_t leftOf(const Channel &c) {
  if (c.left < 0) return -1;
  const int32_t l = c.left - elapsed();
  return l > 0 ? l : 0;
}
uint32_t epochNow() { return st.epoch ? st.epoch + (uint32_t)elapsed() : 0; }
Channel live(int i) { Channel c = st.ch[i]; c.left = leftOf(c); return c; }
void nameOf(int i, char *out, size_t n) {
  if (st.ch[i].used) copyText(out, n, st.ch[i].name);
  else snprintf(out, n, st.ch[i].on ? "ช่อง %d" : "ช่อง %d ว่าง", i + 1);
}

// ---------- ป้ายบอกผล (หายเอง) ----------
lv_obj_t *toastBox = nullptr;
void toastGone(lv_timer_t *) { if (toastBox) { lv_obj_del(toastBox); toastBox = nullptr; } }
void toast(const char *s) {
  toastGone(nullptr);
  toastBox = box(lv_layer_top(), 20, 196, 280, 36, 12, DEEP);
  lv_obj_set_style_border_width(toastBox, 1, 0);
  lv_obj_set_style_border_color(toastBox, hex(0x2FBF6B), 0);
  text(toastBox, 6, 7, 266, 22, &th700_15, WHITE, s, LV_TEXT_ALIGN_CENTER);
  lv_timer_t *t = lv_timer_create(toastGone, 3000, nullptr);
  lv_timer_set_repeat_count(t, 1);
}

// ---------- หน้า ----------
struct Refs {
  lv_obj_t *clock, *strip, *stripSide, *a[8], *b[8], *c[8], *d[8], *bar, *main, *note;
} r;
lv_obj_t *root = nullptr;

void stopButton(int x, int y) {
  lv_obj_t *b = button(root, x, y, 58, 38, 11, RED, stopCb);
  text(b, 0, 8, 58, 22, &th700_16, WHITE, "หยุด", LV_TEXT_ALIGN_CENTER);
}
void header(icon_id_t ic, const char *title, Page back = P_HOME, int titleW = 178) {
  lv_obj_t *b = button(root, 5, 5, 62, 38, 11, th().card, goCb, back);
  lv_obj_t *c = lv_img_create(b);
  lv_img_set_src(c, &img_back);
  lv_obj_set_style_img_recolor(c, hex(th().ink), 0);
  lv_obj_set_style_img_recolor_opa(c, LV_OPA_COVER, 0);
  lv_obj_set_pos(c, 3, 8);
  image(b, 25, 3, ic, 31);
  text(root, 73, 12, titleW, 24, &th700_17, th().ink, title);
  stopButton(257, 5);
}
void pill(lv_obj_t *p, int right, int y, int h, int pad, const lv_font_t *f, const char *s, uint32_t bg, uint32_t ink) {
  const int w = width(s, f) + pad * 2;
  lv_obj_t *b = box(p, right - w, y, w, h, h / 2, bg);
  text(b, 0, 0, w, h, f, ink, s, LV_TEXT_ALIGN_CENTER);
}
icon_id_t bellIcon() { return alerts.count() ? IC_BELL : IC_BELL_QUIET; }
icon_id_t moodIcon() { return alerts.count() ? IC_THIRSTY : IC_PLANT; }
icon_id_t alertIcon(int k) { return k == A_WATER ? IC_TANK : k == A_SOIL || k == A_PROBE ? IC_SOIL : IC_TEMP; }

void buildHome() {
  lv_obj_t *m = box(root, 5, 5, 38, 38, 11, th().card);
  image(m, 2, 2, moodIcon(), 33);
  text(root, 49, 12, 122, 24, &th700_17, th().ink, "สวนของฉัน");
  if (st.internet) image(root, 173, 13, IC_WIFI, 23);
  r.clock = text(root, 199, 12, 50, 24, &th700_17, th().ink, "", LV_TEXT_ALIGN_RIGHT);
  stopButton(257, 5);
  static const struct { const char *t; icon_id_t ic; uint32_t tint; Page p; } menu[6] = {
      {"ค่าในสวน", IC_PLANT, 0xDDF5E2, P_VALUES}, {"อุปกรณ์", IC_DEVICE, 0xD6F3E3, P_DEVICES}, {"กราฟ", IC_CHART, 0xECE8FB, P_GRAPH},
      {"แจ้งเตือน", IC_BELL, 0xFFEFD0, P_ALERTS}, {"อากาศ", IC_WEATHER, 0xDFF0FC, P_WEATHER}, {"ตั้งค่า", IC_GEAR, 0xEAEFF3, P_SETTINGS}};
  for (int i = 0; i < 6; i++) {
    const bool hot = i == 3 && alerts.count() > 0;
    const int x = 5 + (i % 3) * 105, y = i < 3 ? 48 : 126, h = 72;
    lv_obj_t *b = button(root, x, y, 100, h, 14, hot ? th().alertBg : th().card, goCb, menu[i].p);
    box(b, 19, 3, 62, 48, 13, th().tint ? th().tint : hot ? 0xFFD3C9 : menu[i].tint);
    lv_obj_t *im = image(b, 27, 4, i == 0 ? moodIcon() : i == 3 ? bellIcon() : menu[i].ic, 45);
    if (hot) animate(im, ringCb, 1600, 1600);
    else animate(im, hopCb, 6000, 6000, i * 350);
    text(b, 0, 51, 100, 21, &th700_15, th().ink, menu[i].t, LV_TEXT_ALIGN_CENTER);
    if (hot) {
      char n[4];
      snprintf(n, sizeof(n), "%d", alerts.count());
      lv_obj_t *g = box(b, 74, 5, 21, 21, 11, RED);
      text(g, 0, 0, 21, 21, &th700_14, WHITE, n, LV_TEXT_ALIGN_CENTER);
    }
  }
  const Strip s = stripOf(st, alerts);
  lv_obj_t *b = button(root, 5, 203, 310, 32, 14, th().card, goCb, s.alert >= 0 ? P_ALERTS : P_VALUES);
  image(b, 10, 5, s.alert >= 0 ? alertIcon(s.alert) : IC_OK, 22);
  r.strip = text(b, 39, 6, 200, 20, &th700_14, th().ink, "");
  r.stripSide = text(b, 200, 6, 100, 20, &th700_14, th().muted, "", LV_TEXT_ALIGN_RIGHT);
}
void freshHome() {
  char t[16];
  clockText(epochNow(), t, sizeof(t));
  set(r.clock, t);
  State now = st;
  for (Channel &c : now.ch) c.left = leftOf(c);
  const Strip s = stripOf(now, alerts);
  set(r.strip, s.text);
  set(r.stripSide, s.side);
}

void graphCb(lv_event_t *e) {
  const int m = (int)(intptr_t)lv_event_get_user_data(e);
  metric = m;
  if (!hist.ok || lv_tick_get() - historyMs > 60000 || cur != P_GRAPH) wantHistory();
  go(P_GRAPH);
}
void buildValues() {
  header(IC_PLANT, "ค่าในสวน");
  static const struct { const char *label, *unit; icon_id_t ic; } v[METRICS] = {
      {"ดินชื้น", "%", IC_SOIL}, {"อากาศ", "°C", IC_TEMP}, {"อากาศชื้น", "%", IC_HUM},
      {"น้ำในถัง", "%", IC_TANK}, {"แสงแดด", "klx", IC_SUN}, {"ไฟเข้า", "V", IC_POWER}};
  for (int i = 0; i < METRICS; i++) {
    lv_obj_t *b = button(root, 5 + (i % 3) * 105, i < 3 ? 48 : 144, 100, 91, 14, th().card, i < GRAPHS ? graphCb : nullptr, i);
    if (i >= GRAPHS) lv_obj_clear_flag(b, LV_OBJ_FLAG_CLICKABLE);
    image(b, 8, 4, v[i].ic, 34);
    const Word w = i == SOIL && st.probeOpen ? Word{"หลุด", TN_BAD} : wordOf(i, st.v[i]);
    pill(b, 93, 11, 19, 7, &th700_13, w.text, th().pill[w.tone], th().pillInk[w.tone]);
    char t[16];
    valueText(i, st.v[i], t, sizeof(t));
    text(b, 8, 40, 90, 27, &th700_24, th().ink, t);
    if (!isnan(st.v[i])) text(b, 8 + width(t, &th700_24) + 4, 46, 40, 20, &th600_14, th().ink, v[i].unit);
    text(b, 8, 69, 88, 20, &th600_14, th().muted, v[i].label);
  }
}

void pagerCb(lv_event_t *) { devPage ^= 1; later(); }
void pickCb(lv_event_t *e) {
  pick = (int)(intptr_t)lv_event_get_user_data(e);
  if (!st.ch[pick].used && !st.ch[pick].on) return;
  if (!st.ch[pick].on && !strcmp(st.ch[pick].why, "water_low")) { toast("น้ำในถังไม่พอ เติมน้ำก่อน"); return; }
  waitOnMs = 0;
  runTotal = 0;
  go(st.ch[pick].on ? P_RUNNING : P_TIMER);
}
void buildDevices() {
  header(IC_DEVICE, "อุปกรณ์", P_HOME, 98);
  lv_obj_t *pg = button(root, 175, 5, 76, 38, 11, th().card, pagerCb);
  text(pg, 0, 9, 76, 20, &th700_14, th().ink, devPage ? "ช่อง 1-4" : "ช่อง 5-8", LV_TEXT_ALIGN_CENTER);
  for (int i = 0; i < 4; i++) {
    const int n = devPage * 4 + i;
    const Channel &c = st.ch[n];
    lv_obj_t *b = button(root, i % 2 ? 162 : 5, i < 2 ? 48 : 144, 153, 91, 14, c.on ? th().onCard : th().card, pickCb, n);
    deviceImage(b, 8, 4, 44, c, c.on);
    const char *s = c.on ? "เปิด" : c.used ? "ปิด" : "ว่าง";
    pill(b, 145, 4, 22, 11, &th700_14, s, c.on ? GREEN : th().off, c.on ? WHITE : th().ink);
    char name[96];
    nameOf(n, name, sizeof(name));
    text(b, 8, 51, 140, 20, &th700_15, th().ink, name);
    r.a[i] = text(b, 8, 71, 140, 17, &th600_13, th().ink, "");
  }
}
void freshDevices() {
  for (int i = 0; i < 4; i++) {
    char t[96];
    whyText(live(devPage * 4 + i), t, sizeof(t));
    set(r.a[i], t);
  }
}

void timeCb(lv_event_t *e) {
  const uint32_t s = (uint32_t)(intptr_t)lv_event_get_user_data(e);
  waitOnMs = lv_tick_get() | 1;
  runTotal = (int32_t)s;
  send(C_RELAY, pick, true, s);
  go(P_RUNNING);
}
void buildTimer() {
  char name[96];
  nameOf(pick, name, sizeof(name));
  header(IC_DEVICE, name, P_DEVICES);
  lv_obj_t *c = box(root, 5, 48, 100, 187, 14, th().card);
  deviceImage(c, 10, 28, 80, st.ch[pick], false);
  text(c, 0, 115, 100, 22, &th700_15, th().ink, "เปิดนาน\nแค่ไหน", LV_TEXT_ALIGN_CENTER);
  static const struct { const char *n, *u; int s; } t[4] = {{"5", "นาที", 300}, {"15", "นาที", 900}, {"30", "นาที", 1800}, {"1", "ชั่วโมง", 3600}};
  for (int i = 0; i < 4; i++) {
    lv_obj_t *b = button(root, i % 2 ? 215 : 110, i < 2 ? 48 : 144, 100, 91, 14, GREEN, timeCb, t[i].s);
    text(b, 0, 15, 100, 38, &th700_34, WHITE, t[i].n, LV_TEXT_ALIGN_CENTER);
    text(b, 0, 53, 100, 22, &th700_16, WHITE, t[i].u, LV_TEXT_ALIGN_CENTER);
  }
}
void offCb(lv_event_t *) {
  send(C_RELAY, pick, false, 0);
  waitOnMs = 0;
  go(P_DEVICES);
}
void buildRunning() {
  char name[96];
  nameOf(pick, name, sizeof(name));
  header(IC_DEVICE, name, P_DEVICES);
  lv_obj_t *c = box(root, 5, 48, 310, 128, 14, th().card);
  deviceImage(c, 8, 12, 104, st.ch[pick], st.ch[pick].on);
  r.note = text(c, 118, 22, 188, 21, &th600_15, th().muted, "", LV_TEXT_ALIGN_CENTER);
  r.main = text(c, 118, 43, 188, 54, &th700_48, th().ink, "", LV_TEXT_ALIGN_CENTER);
  lv_obj_t *track = box(c, 122, 97, 176, 9, 5, th().bg);
  lv_obj_set_style_clip_corner(track, true, 0);
  r.bar = box(track, 0, 0, 0, 9, 5, GREEN);
  lv_obj_t *b = button(root, 5, 181, 310, 54, 14, DEEP, offCb);
  text(b, 0, 14, 310, 26, &th700_19, WHITE, "ปิดเดี๋ยวนี้", LV_TEXT_ALIGN_CENTER);
}
void freshRunning() {
  const Channel c = live(pick);
  if (!c.on) {
    if (waitOnMs && lv_tick_get() - waitOnMs < 8000) {
      set(r.note, "กำลังเปิด…");
      set(r.main, "--:--");
      return;
    }
    if (waitOnMs) toast("กล่องไม่ตอบรับ ลองอีกครั้ง");
    waitOnMs = 0;
    go(P_DEVICES);
    return;
  }
  waitOnMs = 0;
  set(r.note, endsWhen(c));
  if (c.left > 0) {
    if (runTotal < c.left) runTotal = c.left;
    char t[24];
    if (c.left > 3600) snprintf(t, sizeof(t), "%d:%02d:%02d", (int)(c.left / 3600), (int)(c.left / 60 % 60), (int)(c.left % 60));
    else leftText(c.left, t, sizeof(t));
    lv_obj_set_style_text_font(r.main, c.left > 3600 ? &th700_40 : &th700_48, 0);
    set(r.main, t);
    lv_obj_set_width(r.bar, LV_MAX(4, 176 * c.left / runTotal));
  } else {
    lv_obj_set_style_text_font(r.main, &th700_34, 0);
    set(r.main, "เปิดอยู่");
    lv_obj_set_width(r.bar, 176);
  }
}

// ---------- กราฟ ----------
struct Curve { float lo, hi, mn, mx, last; bool any; uint32_t color; } curve;
void plan() {
  static const uint32_t col[GRAPHS] = {0xA8672F, 0xF0562F, 0x1A9FB4, 0x2B86C5};
  static const float span[GRAPHS] = {30, 13, 47, 100};
  curve = {0, 1, 0, 0, NAN, false, col[metric]};
  if (!hist.ok) return;
  for (int i = 0; i < POINTS; i++) {
    const float v = hist.d[metric][i];
    if (isnan(v)) continue;
    if (!curve.any) { curve.mn = curve.mx = v; curve.any = true; }
    if (v < curve.mn) curve.mn = v;
    if (v > curve.mx) curve.mx = v;
  }
  const float mid = (curve.mn + curve.mx) / 2, half = LV_MAX(span[metric], (curve.mx - curve.mn) * 1.15f) / 2;
  curve.lo = mid - half;
  curve.hi = mid + half;
  if (metric != TEMP) {  // เปอร์เซ็นต์ไม่ออกนอก 0-100
    if (curve.lo < 0) { curve.hi -= curve.lo; curve.lo = 0; }
    if (curve.hi > 100) { curve.lo = LV_MAX(0.0f, curve.lo - (curve.hi - 100)); curve.hi = 100; }
  }
}
void drawCurve(lv_event_t *e) {
  lv_draw_ctx_t *d = lv_event_get_draw_ctx(e);
  lv_area_t a;
  lv_obj_get_coords(lv_event_get_target(e), &a);
  auto yOf = [&](float v) { return (lv_coord_t)(a.y1 + 2 + lroundf((curve.hi - v) / (curve.hi - curve.lo) * 75)); };
  auto xOf = [&](int i) { return (lv_coord_t)(a.x1 + i * 289 / (POINTS - 1)); };
  if (curve.any) {
    lv_draw_rect_dsc_t f;
    lv_draw_rect_dsc_init(&f);
    f.bg_color = lv_color_mix(hex(curve.color), hex(th().card), 51);
    for (int i = 0; i + 1 < POINTS; i++) {
      const float v0 = hist.d[metric][i], v1 = hist.d[metric][i + 1];
      if (isnan(v0) || isnan(v1)) continue;
      const int x0 = xOf(i), x1 = xOf(i + 1), y0 = yOf(v0), y1 = yOf(v1);
      for (int x = x0; x < x1 + (i + 2 == POINTS); x++) {
        lv_area_t c = {(lv_coord_t)x, (lv_coord_t)(y0 + (y1 - y0) * (x - x0) / (x1 - x0)), (lv_coord_t)x, (lv_coord_t)(a.y1 + 78)};
        lv_draw_rect(d, &f, &c);
      }
    }
  }
  lv_draw_line_dsc_t l;
  lv_draw_line_dsc_init(&l);
  l.color = hex(th().bg);
  l.width = 1;
  for (int k = 0; k < 3; k++) {
    lv_point_t p = {a.x1, (lv_coord_t)(a.y1 + 1 + k * 39)}, q = {a.x2, p.y};
    lv_draw_line(d, &l, &p, &q);
  }
  l.color = hex(curve.color);
  l.width = 3;
  l.round_start = l.round_end = 1;
  for (int i = 0; curve.any && i < POINTS; i++) {
    const float v0 = hist.d[metric][i];
    if (isnan(v0)) continue;
    const bool join = i + 1 < POINTS && !isnan(hist.d[metric][i + 1]);
    const bool alone = !join && (i == 0 || isnan(hist.d[metric][i - 1]));
    if (!join && !alone) continue;
    lv_point_t p = {xOf(i), yOf(v0)};
    lv_point_t q = join ? lv_point_t{xOf(i + 1), yOf(hist.d[metric][i + 1])} : lv_point_t{(lv_coord_t)(p.x + 1), p.y};
    lv_draw_line(d, &l, &p, &q);
  }
}
void buildGraph() {
  header(IC_CHART, "กราฟ 24 ชม.");
  static const struct { const char *t; icon_id_t ic; int x; } tab[GRAPHS] = {
      {"ดิน", IC_SOIL, 15}, {"อากาศ", IC_TEMP, 3}, {"ชื้น", IC_HUM, 15}, {"น้ำ", IC_TANK, 16}};
  for (int i = 0; i < GRAPHS; i++) {
    lv_obj_t *b = button(root, 5 + i * 79, 48, i == 3 ? 73 : 74, 40, 11, i == metric ? th().tab : th().card, graphCb, i);
    image(b, tab[i].x, 8, tab[i].ic, 23);
    text(b, tab[i].x + 26, 10, 48, 20, &th700_14, th().ink, tab[i].t);
  }
  lv_obj_t *c = box(root, 5, 93, 310, 142, 14, th().card);
  plan();
  const char *u = metric == TEMP ? "°" : "%";
  const char *f = metric == TEMP ? "%.1f%s" : "%.0f%s";
  char t[96], lo[16], hi[16];
  if (isnan(st.v[metric])) snprintf(t, sizeof(t), "--");
  else snprintf(t, sizeof(t), f, st.v[metric], u);
  text(c, 10, 4, 110, 29, &th700_25, th().ink, t);
  if (curve.any) {
    snprintf(lo, sizeof(lo), f, curve.mn, u);
    snprintf(hi, sizeof(hi), f, curve.mx, u);
    snprintf(t, sizeof(t), "ต่ำสุด %s สูงสุด %s", lo, hi);
    text(c, 110, 12, 190, 20, &th600_14, th().muted, t, LV_TEXT_ALIGN_RIGHT);
  }
  lv_obj_t *g = box(c, 10, 36, 290, 80, 0, th().card);
  lv_obj_add_event_cb(g, drawCurve, LV_EVENT_DRAW_MAIN_END, nullptr);
  if (!curve.any)
    text(c, 10, 65, 290, 22, &th700_15, th().muted, hist.ok ? "ยังไม่มีข้อมูลย้อนหลัง" : "กำลังโหลด…", LV_TEXT_ALIGN_CENTER);
  text(c, 10, 121, 80, 18, &th600_13, th().muted, "เมื่อวาน");
  text(c, 220, 121, 80, 18, &th600_13, th().muted, "ตอนนี้", LV_TEXT_ALIGN_RIGHT);
  if (hist.epoch) {  // วาง "เที่ยงคืน" ตรงเวลาจริงบนแกน
    const int x = 10 + 290 - (int)(290UL * (hist.epoch % 86400UL) / 86400UL);
    if (x > 85 && x < 235) text(c, x - 40, 121, 80, 18, &th600_13, th().muted, "เที่ยงคืน", LV_TEXT_ALIGN_CENTER);
  }
}

void buildAlerts() {
  header(bellIcon(), "แจ้งเตือน");
  int row = 0;
  auto add = [&](icon_id_t ic, const char *title, const char *sub, uint32_t at, bool hot) {
    if (row >= 3) return;
    lv_obj_t *b = box(root, 5, 48 + row * 64, 310, 59, 14, hot ? th().alertBg : th().card);
    lv_obj_t *im = image(b, 8, 7, ic, 44);
    if (hot) animate(im, ringCb, 1600, 1800);
    text(b, 61, 8, at ? 196 : 240, 23, &th700_16, hot ? th().alertInk : th().ink, title);
    text(b, 61, 31, at ? 196 : 240, 20, &th600_14, th().muted, sub);
    if (at) {
      char t[16];
      clockText(at, t, sizeof(t));
      text(b, 255, 18, 45, 23, &th600_14, th().muted, t, LV_TEXT_ALIGN_RIGHT);
    }
    row++;
  };
  char t[96], s[96];
  if (!alerts.count()) add(IC_OK, "ไม่มีเรื่องค้าง", calmText(st), 0, false);
  bool fan = false;
  for (const Channel &c : st.ch) fan |= c.on && (c.type == T_FAN || c.type == T_FOGGER);
  for (int k = 0; k < ALERTS; k++) {
    if (!alerts.on[k]) continue;
    const float v = Alerts::valueOf(st, k);
    if (k == A_WATER) { snprintf(t, sizeof(t), "น้ำในถังเหลือ %.0f%%", v); snprintf(s, sizeof(s), "เติมน้ำก่อนเปิดปั๊ม"); }
    else if (k == A_PROBE) { snprintf(t, sizeof(t), "เซ็นเซอร์ดินหลุด"); snprintf(s, sizeof(s), "งดรดน้ำเองอยู่ เสียบโพรบลงดิน"); }
    else if (k == A_SOIL) { snprintf(t, sizeof(t), "ดินแห้งมาก %.0f%%", v); snprintf(s, sizeof(s), "ตรวจปั๊มรดน้ำ"); }
    else { snprintf(t, sizeof(t), "อากาศร้อนจัด %.1f°", v); snprintf(s, sizeof(s), fan ? "พัดลมเปิดให้แล้ว" : "เปิดพัดลมหรือพ่นหมอก"); }
    add(alertIcon(k), t, s, alerts.since[k], true);
  }
  for (const AlertRow &d : alerts.done) {
    if (d.kind < 0 || (alerts.count() && row >= 2)) continue;
    snprintf(t, sizeof(t), "%s", d.kind == A_WATER ? "เติมน้ำในถังแล้ว" : d.kind == A_PROBE ? "ต่อเซ็นเซอร์ดินแล้ว" : d.kind == A_SOIL ? "ดินกลับมาชื้นแล้ว" : "อากาศเย็นลงแล้ว");
    if (d.kind == A_PROBE) snprintf(s, sizeof(s), "กลับมาอ่านค่าได้ปกติ");
    else snprintf(s, sizeof(s), d.kind == A_HOT ? "จาก %.1f° เป็น %.1f°" : "จาก %.0f%% เป็น %.0f%%", d.from, d.value);
    add(alertIcon(d.kind), t, s, d.at, false);
  }
  if (alerts.count()) add(IC_OK, "เรื่องอื่นปกติดี", "ต่อกล่องอยู่", 0, false);
}

void buildWeather() {
  header(IC_WEATHER, "สภาพอากาศ");
  const Weather &w = st.wx;
  const uint32_t now = epochNow();
  const int p = rainPart(w, now);
  char t[64];
  lv_obj_t *c = box(root, 5, 48, 310, 106, 14, th().card);
  const icon_id_t big = !w.ok || w.code > 2 || w.prain[p] >= 50 ? IC_WEATHER : nightNow(now) ? IC_MOON : IC_SUN;
  sway(image(c, 12, 7, big, 92));
  if (w.ok) snprintf(t, sizeof(t), "%.0f°", w.now); else snprintf(t, sizeof(t), "--");
  text(c, 116, 9, 100, 44, &th700_40, th().ink, t);
  text(c, 116, 53, 190, 24, &th700_17, th().ink, skyText(w, now));
  if (w.ok && w.prain[p] >= 0) snprintf(t, sizeof(t), "โอกาสฝน %d%%", w.prain[p]);
  else snprintf(t, sizeof(t), "%s", w.ok ? "" : "กล่องต้องต่อเน็ตบ้าน");
  text(c, 116, 77, 190, 20, &th600_14, th().muted, t);
  if (w.ok) text(c, 200, 4, 100, 18, &th600_13, th().muted, "Open-Meteo", LV_TEXT_ALIGN_RIGHT);
  static const char *label[3] = {"เช้า", "บ่าย", "ค่ำ"};
  for (int i = 0; i < 3; i++) {
    lv_obj_t *b = box(root, 5 + i * 105, 159, 100, 76, 14, th().card);
    image(b, 12, 19, w.ok && wet(w.pcode[i], w.prain[i]) ? IC_WEATHER : i == 2 ? IC_MOON : IC_SUN, 38);
    text(b, 56, 17, 42, 19, &th600_14, th().muted, label[i]);
    if (w.ok && w.temp[i] > -90) snprintf(t, sizeof(t), "%d°", w.temp[i]); else snprintf(t, sizeof(t), "--");
    text(b, 56, 36, 42, 24, &th700_19, th().ink, t);
  }
}

void setCb(lv_event_t *e) {
  switch ((int)(intptr_t)lv_event_get_user_data(e)) {
    case 0: cfg.bright = cfg.bright >= 100 ? 20 : (uint8_t)(cfg.bright + 20); break;
    case 1: cfg.night = !cfg.night; break;
    case 2: go(P_SHOW); return;
    case 3: go(P_PAIR); return;
    default: return;
  }
  if (host.settings) host.settings(cfg);
  later();
}
void buildSettings() {
  header(IC_GEAR, "ตั้งค่า");
  char pc[8];
  snprintf(pc, sizeof(pc), "%d%%", cfg.bright);
  const struct { const char *t, *s; icon_id_t ic; } v[6] = {
      {"ความสว่าง", pc, IC_BRIGHT}, {"จอกลางคืน", cfg.night ? "เปิด" : "ปิด", IC_NIGHT}, {"โหมดโชว์", "ล็อกหน้าจอ", IC_SHOW},
      {"จับคู่มือถือ", "ใช้กับแอป", IC_PHONE}, {"Wi-Fi", st.internet ? "ต่ออยู่" : "ยังไม่ต่อเน็ต", IC_WIFI}, {"กล่องควบคุม", "ออนไลน์", IC_BOX}};
  for (int i = 0; i < 6; i++) {
    lv_obj_t *b = button(root, 5 + (i % 3) * 105, i < 3 ? 48 : 144, 100, 91, 14, th().card, setCb, i);
    if (i > 3) lv_obj_clear_flag(b, LV_OBJ_FLAG_CLICKABLE);
    image(b, 28, 5, v[i].ic, 44);
    text(b, 0, 51, 100, 19, &th700_14, th().ink, v[i].t, LV_TEXT_ALIGN_CENTER);
    text(b, 0, 71, 100, 17, &th600_13, th().muted, v[i].s, LV_TEXT_ALIGN_CENTER);
  }
}

void buildPair() {  // ใช้หน้าเดียวกันทั้งจับคู่มือถือ และจับคู่ตัวจอเอง
  header(IC_PHONE, pairing ? "จับคู่จอนี้" : "จับคู่มือถือ", pairing ? P_HOME : P_SETTINGS);
  lv_obj_t *a = box(root, 5, 48, 153, 150, 14, th().card);
  image(a, 37, 10, IC_BOX, 78);
  text(a, 0, 94, 153, 23, &th700_16, th().ink, "1. กดปุ่ม BOOT\nที่กล่อง 1 ครั้ง", LV_TEXT_ALIGN_CENTER);
  lv_obj_t *b = box(root, 162, 48, 153, 150, 14, th().card);
  image(b, 37, 10, pairing ? IC_BOX : IC_PHONE, 78);
  text(b, 0, 94, 153, 23, &th700_16, th().ink, pairing ? "2. รอสักครู่\nจอจับคู่ให้เอง" : "2. เปิดแอป\nแล้วกดจับคู่", LV_TEXT_ALIGN_CENTER);
  lv_obj_t *c = box(root, 5, 203, 310, 32, 12, th().card);
  text(c, 0, 5, 310, 22, &th700_15, th().ink, pairing ? "กำลังรอปุ่ม BOOT ที่กล่อง…" : "ทำให้เสร็จภายใน 2 นาที", LV_TEXT_ALIGN_CENTER);
}

// ---------- แตะค้าง 2 วินาที ----------
uint32_t holdMs = 0;
void holdCb(lv_event_t *e) {
  const lv_event_code_t c = lv_event_get_code(e);
  const bool show = shown == P_SHOW;
  lv_obj_t *l = r.note;
  if (c == LV_EVENT_PRESSED) { holdMs = lv_tick_get() | 1; set(l, "แตะค้างไว้…"); }
  else if (c == LV_EVENT_PRESSING && holdMs && lv_tick_get() - holdMs >= 2000) {
    holdMs = 0;
    lv_indev_wait_release(lv_indev_get_act());  // นิ้วยังแตะอยู่ อย่าให้ไปโดนปุ่มของหน้าใหม่
    if (show) { go(P_HOME); return; }
    releasing = true;
    releaseMs = lv_tick_get();
    set(l, "กำลังเปิดใช้งาน…");
    send(C_RELEASE);
  } else if ((c == LV_EVENT_RELEASED || c == LV_EVENT_PRESS_LOST) && holdMs) {
    holdMs = 0;
    set(l, show ? "แตะค้าง 2 วินาทีเพื่อปลดล็อก" : "แตะค้าง 2 วินาที เพื่อใช้งานต่อ");
  }
}

void buildShow() {
  lv_obj_t *p = image(root, 180, 2, moodIcon(), 132);
  lv_img_set_pivot(p, 66, 119);
  sway(p);
  r.clock = text(root, 14, 6, 172, 60, &th700_56, th().ink, "");
  r.strip = text(root, 14, 66, 170, 23, &th600_16, th().muted, "");
  const Strip s = stripOf(st, alerts);
  image(root, 14, 98, s.alert >= 0 ? alertIcon(s.alert) : IC_OK, 26);
  static const char *bad[ALERTS] = {"น้ำใกล้หมด", "เซ็นเซอร์หลุด", "ดินแห้งมาก", "ร้อนจัด"};
  text(root, 46, 96, 134, 30, &th700_21, th().ink, s.alert >= 0 ? bad[s.alert] : calmText(st));
  static const struct { int m; icon_id_t ic; const char *f; } v[4] = {
      {TEMP, IC_TEMP, "%.1f°"}, {HUM, IC_HUM, "%.0f%%"}, {SOIL, IC_SOIL, "%.0f%%"}, {WATER, IC_TANK, "%.0f%%"}};
  for (int i = 0; i < 4; i++) {
    lv_obj_t *b = box(root, 5 + i * 79, 137, i == 3 ? 73 : 74, 55, 12, th().card);
    char t[16];
    if (isnan(st.v[v[i].m])) snprintf(t, sizeof(t), "--"); else snprintf(t, sizeof(t), v[i].f, st.v[v[i].m]);
    const lv_font_t *f = i == 0 ? &th700_16 : &th700_18;
    const int w = width(t, f), x = (74 - 29 - 2 - w) / 2;
    image(b, LV_MAX(0, x), 13, v[i].ic, 29);
    text(b, LV_MAX(0, x) + 31, 12, 44, 30, f, th().ink, t);
  }
  lv_obj_t *b = button(root, 5, 197, 247, 38, 11, th().card, nullptr);
  lv_obj_add_event_cb(b, holdCb, LV_EVENT_ALL, nullptr);
  image(b, 24, 7, IC_LOCK, 24);
  r.note = text(b, 52, 9, 190, 20, &th700_14, th().ink, "แตะค้าง 2 วินาทีเพื่อปลดล็อก");
  stopButton(257, 197);
}
void freshShow() {
  char t[64];
  clockText(epochNow(), t, sizeof(t));
  set(r.clock, t);
  dateText(epochNow(), t, sizeof(t));
  set(r.strip, t);
}

void retryStopCb(lv_event_t *) { beginStop(); }
void buildStopped() {
  lv_obj_set_style_bg_color(root, hex(0xA82013), 0);
  image(root, 118, 10, IC_STOP, 84);
  // ขึ้นว่า "หยุดแล้ว" เฉพาะเมื่อกล่องยืนยันเท่านั้น
  const bool sure = st.stopped && online;
  const bool failed = !sure && stopPhase == S_FAILED;
  text(root, 0, 105, 320, 36, &th700_27, WHITE, sure ? "หยุดทุกอย่างแล้ว" : failed ? "ยังหยุดไม่สำเร็จ" : "กำลังหยุด…", LV_TEXT_ALIGN_CENTER);
  text(root, 0, 141, 320, 24, &th600_16, WHITE, sure ? "ปิดทุกช่อง ระบบอัตโนมัติพักไว้" : failed ? "ถอดปลั๊กกล่องได้เลยถ้าเร่งด่วน" : "กำลังส่งคำสั่งไปที่กล่อง",
       LV_TEXT_ALIGN_CENTER);
  if (sure) {
    lv_obj_t *b = button(root, 10, 176, 300, 54, 14, WHITE, nullptr);
    lv_obj_add_event_cb(b, holdCb, LV_EVENT_ALL, nullptr);
    r.note = text(b, 0, 15, 300, 24, &th700_17, 0x8C1D18, releasing ? "กำลังเปิดใช้งาน…" : "แตะค้าง 2 วินาที เพื่อใช้งานต่อ", LV_TEXT_ALIGN_CENTER);
  } else if (failed) {
    lv_obj_t *b = button(root, 10, 176, 300, 54, 14, WHITE, retryStopCb);
    text(b, 0, 15, 300, 24, &th700_17, 0x8C1D18, "ส่งคำสั่งหยุดอีกครั้ง", LV_TEXT_ALIGN_CENTER);
  }
}

void retryCb(lv_event_t *) { searching = true; send(C_RETRY); later(); }
void buildOffline() {
  image(root, 118, 10, IC_OFFLINE, 84);
  text(root, 0, 99, 320, 32, &th700_23, th().ink, searching ? "กำลังหากล่อง…" : "จอยังต่อกล่องไม่ได้", LV_TEXT_ALIGN_CENTER);
  text(root, 0, 131, 320, 22, &th600_15, th().ink, "ตรวจว่ากล่องมีไฟและ Wi-Fi เปิดอยู่\nจอจะลองใหม่ให้เอง", LV_TEXT_ALIGN_CENTER);
  lv_obj_t *b = button(root, 10, 180, 300, 50, 14, GREEN, retryCb);
  text(b, 0, 13, 300, 24, &th700_18, WHITE, "ลองอีกครั้ง", LV_TEXT_ALIGN_CENTER);
}

// หน้าที่ต้องแสดงจริง: เรื่องความปลอดภัยและการเชื่อมต่อมาก่อนหน้าที่ผู้ใช้เปิดไว้
Page effective() {
  if (stopPhase != S_NONE) return P_STOPPED;
  if (!online || !haveState) return P_OFFLINE;
  if (pairing) return P_PAIR;
  if (st.stopped) return P_STOPPED;
  return cur;
}

// เปลี่ยนเมื่อหน้าตาต้องวาดใหม่ (ข้อความที่เดินทุกวินาทีไม่นับ)
uint32_t signatureOf(Page p) {
  uint32_t h = 2166136261u;
  auto add = [&](const void *d, size_t n) { for (size_t i = 0; i < n; i++) h = (h ^ ((const uint8_t *)d)[i]) * 16777619u; };
  auto num = [&](int32_t v) { add(&v, sizeof(v)); };
  num(p);
  num(alerts.count());
  num(st.internet);
  num(st.probeOpen);
  num(isnan(st.v[SOIL]) + 2 * isnan(st.v[TEMP]) + 4 * isnan(st.v[HUM]) + 8 * isnan(st.v[WATER]));
  if (p == P_VALUES || p == P_SHOW || p == P_GRAPH || p == P_ALERTS)
    for (float v : st.v) num(isnan(v) ? -99999 : (int32_t)lroundf(v * 10));
  if (p == P_DEVICES || p == P_RUNNING || p == P_TIMER)
    for (const Channel &c : st.ch) { num(c.on); num(c.type); add(c.name, strlen(c.name)); }
  if (p == P_ALERTS) for (const AlertRow &d : alerts.done) num((int32_t)d.at);
  if (p == P_WEATHER) { add(&st.wx.temp, sizeof(st.wx.temp)); num(isnan(st.wx.now) ? -99 : (int)lroundf(st.wx.now)); add(st.wx.prain, sizeof(st.wx.prain)); num(st.wx.code); num(partNow(epochNow())); }
  if (p == P_STOPPED) { num(st.stopped && online); num(stopPhase); }
  if (p == P_OFFLINE) num(searching);
  if (p == P_HOME || p == P_SHOW) num(alerts.first());
  return h;
}

void fresh() {
  switch (shown) {
    case P_HOME: freshHome(); break;
    case P_DEVICES: freshDevices(); break;
    case P_RUNNING: freshRunning(); break;
    case P_SHOW: freshShow(); break;
    default: break;
  }
}

void rebuild() {
  dirty = false;
  shown = effective();
  signature = signatureOf(shown);
  holdMs = 0;
  lv_obj_t *old = root;
  r = Refs{};
  root = box(lv_scr_act(), 0, 0, 320, 240, 0, th().bg);
  lv_obj_add_flag(root, LV_OBJ_FLAG_CLICKABLE);
  switch (shown) {
    case P_HOME: buildHome(); break;
    case P_VALUES: buildValues(); break;
    case P_DEVICES: buildDevices(); break;
    case P_TIMER: buildTimer(); break;
    case P_RUNNING: buildRunning(); break;
    case P_GRAPH: buildGraph(); break;
    case P_ALERTS: buildAlerts(); break;
    case P_WEATHER: buildWeather(); break;
    case P_SETTINGS: buildSettings(); break;
    case P_PAIR: buildPair(); break;
    case P_SHOW: buildShow(); break;
    case P_STOPPED: buildStopped(); break;
    case P_OFFLINE: buildOffline(); break;
  }
  if (old) lv_obj_del(old);
  fresh();
}

}  // namespace

// ---------- ส่วนที่เรียกจากภายนอก ----------
void begin(const Host &h, const Settings &s) {
  host = h;
  cfg = s;
  lv_obj_set_style_bg_color(lv_scr_act(), hex(th().bg), 0);
  lv_obj_clear_flag(lv_scr_act(), LV_OBJ_FLAG_SCROLLABLE);
  rebuild();
}

void setState(const State &s) {
  st = s;
  stateMs = lv_tick_get();
  haveState = true;
  alerts.feed(st);
  if (st.stopped && stopPhase != S_NONE) { stopPhase = S_NONE; cur = P_HOME; }
  if (!st.stopped && releasing) { releasing = false; cur = P_HOME; }
}

void setHistory(const History &h) { hist = h; if (shown == P_GRAPH) later(); }

void setLink(bool on, bool look) { online = on; searching = look; }

void onResult(const Cmd &c, Result res) {
  if (c.type == C_STOP) {
    if (stopPhase == S_SENDING) { stopPhase = res == RES_OK ? S_SENT : S_FAILED; later(); }
    return;
  }
  if (res == RES_OK) return;
  if (res == RES_NEED_PAIR) {  // จอยังไม่เคยจับคู่: พาไปหน้าจับคู่ แล้วทำคำสั่งเดิมต่อให้
    held = c;
    hasHeld = true;
    pairing = true;
    waitOnMs = 0;
    cur = c.type == C_RELAY ? P_DEVICES : P_HOME;
    send(C_PAIR);
    later();
    return;
  }
  if (c.type == C_RELEASE) releasing = false;
  if (c.type == C_RELAY) { waitOnMs = 0; go(P_DEVICES); }
  if (c.type == C_HISTORY) return;
  toast(res == RES_LOCKED ? "กล่องหยุดฉุกเฉินอยู่" : res == RES_WATER ? "น้ำในถังไม่พอ เติมน้ำก่อน" : "ส่งคำสั่งไม่สำเร็จ ลองอีกครั้ง");
  later();
}

void onPaired() {
  if (!pairing) return;
  pairing = false;
  toast("จับคู่จอสำเร็จ");
  if (hasHeld) {
    hasHeld = false;
    if (held.type == C_RELAY && held.on) { waitOnMs = lv_tick_get() | 1; cur = P_RUNNING; }
    if (host.send) host.send(held);
  }
  later();
}

void tick() {
  const uint32_t now = lv_tick_get();
  if ((stopPhase == S_SENT || stopPhase == S_SENDING) && now - stopMs > 8000) { stopPhase = S_FAILED; dirty = true; }
  if (releasing && now - releaseMs > 10000) { releasing = false; dirty = true; }
  if (shown == P_GRAPH && now - historyMs > 300000) wantHistory();
  if (holdMs) return;  // กำลังแตะค้าง อย่าเพิ่งวาดใหม่
  if (dirty || shown != effective() || signature != signatureOf(shown)) { if (!queued) rebuild(); }
  else fresh();
}

void open(Page p, int arg) {
  if (p == P_TIMER || p == P_RUNNING) pick = arg;
  if (p == P_GRAPH) metric = arg;
  if (p == P_DEVICES) devPage = arg;
  cur = p;
  rebuild();
}
Page page() { return shown; }

}  // namespace ui
