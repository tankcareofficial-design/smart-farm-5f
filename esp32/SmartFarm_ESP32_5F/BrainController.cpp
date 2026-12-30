#include "BrainController.h"

#include "DataLogFormat.h"
#include "ExtraSensors.h"

namespace {
using namespace brain;
constexpr uint8_t N = BrainController::MAX_PLOTS;
Preferences *g_prefs = nullptr;
Config g_cfg[N];
Logic g_logic[N];
Decision g_dec[N];
bool g_driving[N] = {false};
uint32_t g_lastMs = 0;
uint32_t g_lastThinkEpoch = 0;
int g_rain = -1;
Input g_in;

struct Hist { uint32_t t; uint8_t plot; Action a; uint8_t dep; uint16_t min10; };
constexpr uint8_t HN = 24;
Hist g_hist[HN];
uint8_t g_histHead = 0, g_histCount = 0;

void key(char *b, size_t n, uint8_t i, const char *k) { snprintf(b, n, "br%u%s", i, k); }

void save(uint8_t i) {
  if (!g_prefs) return;
  char k[10];
  key(k, sizeof(k), i, "en"); g_prefs->putBool(k, g_cfg[i].enabled);
  key(k, sizeof(k), i, "ch"); g_prefs->putUChar(k, g_cfg[i].channel);
  key(k, sizeof(k), i, "cr"); g_prefs->putUChar(k, g_cfg[i].crop);
  key(k, sizeof(k), i, "ac"); g_prefs->putBool(k, g_cfg[i].act);
  key(k, sizeof(k), i, "fl"); g_prefs->putFloat(k, g_cfg[i].flowLpm);
  key(k, sizeof(k), i, "ar"); g_prefs->putFloat(k, g_cfg[i].areaM2);
}

void remember(uint8_t plot, const Decision &d, uint32_t epoch) {
  Hist &h = g_hist[g_histHead];
  h.t = epoch; h.plot = plot; h.a = d.action;
  h.dep = isnan(d.depletion) ? 255 : (uint8_t)(d.depletion * 100.0f + 0.5f);
  h.min10 = (uint16_t)(d.minutes * 10.0f + 0.5f);
  g_histHead = (g_histHead + 1) % HN;
  if (g_histCount < HN) g_histCount++;
}
}  // namespace

namespace BrainController {

void begin(Preferences &prefs) {
  g_prefs = &prefs;
  for (uint8_t i = 0; i < N; i++) {
    char k[10];
    key(k, sizeof(k), i, "en"); g_cfg[i].enabled = prefs.getBool(k, false);
    key(k, sizeof(k), i, "ch"); g_cfg[i].channel = prefs.getUChar(k, i);
    key(k, sizeof(k), i, "cr"); g_cfg[i].crop = prefs.getUChar(k, 0);
    key(k, sizeof(k), i, "ac"); g_cfg[i].act = prefs.getBool(k, false);
    key(k, sizeof(k), i, "fl"); g_cfg[i].flowLpm = prefs.getFloat(k, 4.0f);
    key(k, sizeof(k), i, "ar"); g_cfg[i].areaM2 = prefs.getFloat(k, 1.0f);
    clamp(g_cfg[i]);
  }
}

void update(RelayManager &relays, AutomationEngine &automation, StateManager &state, ClockService &clock,
            EventLog &events, bool emergency, uint32_t scheduleMask, int mistChannel, int rainProb) {
  const uint32_t nowMs = millis();
  if (nowMs - g_lastMs < 5000) return;
  g_lastMs = nowMs;
  const ClockSnapshot snap = clock.snapshot();
  const uint32_t epoch = clock.epochLocal();
  g_lastThinkEpoch = epoch;
  g_rain = rainProb;
  g_in.soilPct = ExtraSensors::soilPercent();
  g_in.temp = state.temperature();
  g_in.hum = state.hasHumidity() ? state.humidity() : NAN;
  g_in.hour = snap.valid ? snap.hour : -1;
  g_in.rainProb = rainProb;
  g_in.emergency = emergency;
  for (uint8_t i = 0; i < N; i++) {
    const uint8_t ch = g_cfg[i].channel;
    Input in = g_in;
    in.manual = automation.isManualOverrideActive(ch);
    in.waterLow = g_cfg[i].act && ExtraSensors::waterLow();
    in.busy = (scheduleMask & (1UL << ch)) != 0 || mistChannel == (int)ch;
    const Decision d = g_logic[i].step(g_cfg[i], in, nowMs / 1000U);
    g_dec[i] = d;
    const bool userOwns = d.action == Action::LockManual || d.action == Action::LockBusy;
    if (d.relayOn && !g_driving[i]) {
      if (relays.setTransient(ch, true)) g_driving[i] = true;
    } else if (!d.relayOn && g_driving[i]) {
      if (!userOwns) relays.setTransient(ch, false);
      g_driving[i] = false;
    }
    if (d.changed && g_cfg[i].enabled) {
      remember(i, d, epoch);
      char msg[96];
      snprintf(msg, sizeof(msg), "plot%u %s soil=%.0f dep=%.2f p=%.2f min=%.1f rain=%d", i + 1,
               actionText(d.action), isnan(in.soilPct) ? -1.0f : in.soilPct,
               isnan(d.depletion) ? -1.0f : d.depletion, d.pAdj, d.minutes, rainProb);
      events.add("ai", msg);
    }
  }
}

static void putNum(JsonObject o, const char *k, float v, int dec) {
  if (isnan(v)) o[k] = nullptr; else o[k] = serialized(String(v, dec));
}

void writeJson(JsonObject out) {
  out["ok"] = true;
  out["thinkEverySec"] = 5;
  out["at"] = g_lastThinkEpoch;
  out["rainProb"] = g_rain;
  JsonObject env = out["env"].to<JsonObject>();
  putNum(env, "soil", g_in.soilPct, 1);
  putNum(env, "temp", g_in.temp, 1);
  putNum(env, "hum", g_in.hum, 0);
  putNum(env, "vpd", datalog::vpdKpa(g_in.temp, g_in.hum), 2);
  env["hour"] = g_in.hour;
  JsonArray plots = out["plots"].to<JsonArray>();
  for (uint8_t i = 0; i < N; i++) {
    const Config &c = g_cfg[i];
    const Decision &d = g_dec[i];
    JsonObject p = plots.add<JsonObject>();
    p["i"] = i;
    p["enabled"] = c.enabled;
    p["channel"] = c.channel + 1;
    p["crop"] = CROPS[c.crop].key;
    p["act"] = c.act;
    p["flowLpm"] = c.flowLpm;
    p["areaM2"] = c.areaM2;
    if (!c.enabled) continue;
    p["action"] = actionText(d.action);
    p["relayOn"] = d.relayOn;
    putNum(p, "depletion", d.depletion, 3);
    putNum(p, "pBase", d.pBase, 2);
    putNum(p, "pAdj", d.pAdj, 3);
    putNum(p, "etc", d.etcEst, 1);
    putNum(p, "taw", d.tawMm, 1);
    putNum(p, "minutes", d.minutes, 1);
    putNum(p, "waterL", d.waterL, 1);
    p["confidence"] = d.confidence;
    p["remainS"] = d.remainS;
  }
  JsonArray hist = out["history"].to<JsonArray>();
  for (uint8_t k = 0; k < g_histCount; k++) {  // ใหม่สุดก่อน
    const Hist &h = g_hist[(g_histHead + HN - 1 - k) % HN];
    JsonObject o = hist.add<JsonObject>();
    o["t"] = h.t;
    o["plot"] = h.plot;
    o["action"] = actionText(h.a);
    if (h.dep != 255) o["dep"] = h.dep;
    o["min"] = h.min10 / 10.0f;
  }
}

bool applyPlot(JsonObjectConst in, String &error) {
  if (in["i"].isNull()) { error = "missing_i"; return false; }
  const int i = in["i"].as<int>();
  if (i < 0 || i >= (int)N) { error = "bad_i"; return false; }
  Config c = g_cfg[i];
  if (!in["enabled"].isNull()) c.enabled = in["enabled"].as<bool>();
  if (!in["channel"].isNull()) {
    const int ch = in["channel"].as<int>();
    if (ch < 1 || ch > 8) { error = "bad_channel"; return false; }
    c.channel = (uint8_t)(ch - 1);
  }
  if (!in["crop"].isNull()) {
    const String k = in["crop"].as<String>();
    bool found = false;
    for (uint8_t j = 0; j < CROP_COUNT; j++) if (k == CROPS[j].key) { c.crop = j; found = true; }
    if (!found) { error = "bad_crop"; return false; }
  }
  if (!in["act"].isNull()) c.act = in["act"].as<bool>();
  if (!in["flowLpm"].isNull()) c.flowLpm = in["flowLpm"].as<float>();
  if (!in["areaM2"].isNull()) c.areaM2 = in["areaM2"].as<float>();
  clamp(c);
  for (uint8_t j = 0; j < N; j++) {
    if (j != i && g_cfg[j].enabled && c.enabled && g_cfg[j].channel == c.channel) { error = "channel_in_use"; return false; }
  }
  g_cfg[i] = c;
  g_logic[i].userChanged();
  save((uint8_t)i);
  return true;
}

uint32_t configuredMask() {
  uint32_t mask = 0;
  for (uint8_t i = 0; i < N; i++) if (g_cfg[i].enabled && g_cfg[i].act) mask |= 1UL << g_cfg[i].channel;
  return mask;
}

bool drives(uint8_t channel) {
  for (uint8_t i = 0; i < N; i++) if (g_driving[i] && g_cfg[i].channel == channel) return true;
  return false;
}

}  // namespace BrainController
