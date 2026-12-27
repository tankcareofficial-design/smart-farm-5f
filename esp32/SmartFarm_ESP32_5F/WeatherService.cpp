#include "WeatherService.h"

#include <HTTPClient.h>
#include <NetworkClientSecure.h>
#include <WiFi.h>

extern const uint8_t rootca_crt_bundle_start[] asm("_binary_x509_crt_bundle_start");
extern const uint8_t rootca_crt_bundle_end[] asm("_binary_x509_crt_bundle_end");

namespace {
Preferences *g_prefs = nullptr;
volatile float g_lat = 12.24f, g_lon = 102.51f;  // ค่าเริ่มต้น: ตราด
volatile int g_rain = -1;
volatile int g_hourly[3] = {-1, -1, -1};
volatile uint32_t g_okMs = 0;
volatile bool g_have = false;
volatile bool g_refresh = true;
WeatherService::Today g_today;
portMUX_TYPE g_mux = portMUX_INITIALIZER_UNLOCKED;
char g_err[48] = "not_started";
constexpr uint32_t kEveryMs = 30UL * 60UL * 1000UL;
constexpr uint32_t kStaleMs = 2UL * 60UL * 60UL * 1000UL;

bool fetchOnce() {
  char url[260];
  snprintf(url, sizeof(url),
           "https://api.open-meteo.com/v1/forecast?latitude=%.3f&longitude=%.3f"
           "&current=temperature_2m,weather_code"
           "&hourly=precipitation_probability,temperature_2m,weather_code&forecast_days=2&timezone=auto",
           (double)g_lat, (double)g_lon);
  NetworkClientSecure client;
  client.setCACertBundle(rootca_crt_bundle_start, rootca_crt_bundle_end - rootca_crt_bundle_start);
  client.setTimeout(10);
  HTTPClient http;
  http.setTimeout(10000);
  http.setUserAgent("SmartFarm-Weather");
  if (!http.begin(client, url)) { snprintf(g_err, sizeof(g_err), "begin_failed"); return false; }
  const int code = http.GET();
  if (code != 200) { snprintf(g_err, sizeof(g_err), "http_%d", code); http.end(); return false; }
  const String body = http.getString();
  http.end();
  JsonDocument filter;
  filter["hourly"]["precipitation_probability"] = true;
  filter["hourly"]["temperature_2m"] = true;
  filter["hourly"]["weather_code"] = true;
  filter["current"] = true;
  JsonDocument doc;
  if (deserializeJson(doc, body, DeserializationOption::Filter(filter))) {
    snprintf(g_err, sizeof(g_err), "json_invalid"); return false;
  }
  JsonArrayConst arr = doc["hourly"]["precipitation_probability"].as<JsonArrayConst>();
  if (arr.isNull() || arr.size() == 0) { snprintf(g_err, sizeof(g_err), "no_data"); return false; }
  // current.time = "2026-12-27T09:45" เวลาท้องถิ่นของพิกัด ตารางรายชั่วโมงเริ่ม 00:00 ของวันนี้
  const char *when = doc["current"]["time"] | "";
  if (strlen(when) < 13) { snprintf(g_err, sizeof(g_err), "no_time"); return false; }
  const size_t hourNow = (size_t)constrain(atoi(when + 11), 0, 23);
  int mx = -1;
  for (size_t i = 0; i < 3; i++) {
    const size_t at = hourNow + i;
    const int v = at < arr.size() && !arr[at].isNull() ? arr[at].as<int>() : -1;
    g_hourly[i] = v;
    if (v > mx) mx = v;
  }
  WeatherService::Today day;
  JsonArrayConst temps = doc["hourly"]["temperature_2m"].as<JsonArrayConst>();
  JsonArrayConst codes = doc["hourly"]["weather_code"].as<JsonArrayConst>();
  day.now = doc["current"]["temperature_2m"] | NAN;
  day.code = doc["current"]["weather_code"] | -1;
  static const uint8_t from[3] = {6, 12, 18}, mid[3] = {9, 14, 20}, to[3] = {12, 18, 24};
  for (int p = 0; p < 3; p++) {
    day.part[p] = temps[mid[p]] | NAN;
    day.partCode[p] = codes[mid[p]] | -1;
    for (uint8_t h = from[p]; h < to[p]; h++) {
      const int v = arr[h] | -1;
      if (v > day.partRain[p]) day.partRain[p] = v;
    }
  }
  day.ok = !isnan(day.now);
  portENTER_CRITICAL(&g_mux);
  g_today = day;
  portEXIT_CRITICAL(&g_mux);
  g_rain = mx;
  g_okMs = millis();
  g_have = true;
  g_err[0] = '\0';
  return true;
}

void worker(void *) {
  uint32_t lastTry = 0;
  for (;;) {
    const bool due = g_refresh || !g_have || millis() - lastTry >= kEveryMs;
    if (due && WiFi.status() == WL_CONNECTED) {
      g_refresh = false;
      lastTry = millis();
      if (!fetchOnce()) lastTry = millis() - kEveryMs + 5UL * 60UL * 1000UL;  // พลาด: ลองใหม่ใน 5 นาที
    }
    vTaskDelay(pdMS_TO_TICKS(5000));
  }
}
}  // namespace

namespace WeatherService {

void begin(Preferences &prefs) {
  g_prefs = &prefs;
  g_lat = prefs.getFloat("wx_lat", 12.24f);
  g_lon = prefs.getFloat("wx_lon", 102.51f);
  xTaskCreate(worker, "weather", 10240, nullptr, 1, nullptr);
}

Today today() {
  Today t;
  if (!g_have || millis() - g_okMs > kStaleMs) return t;
  portENTER_CRITICAL(&g_mux);
  t = g_today;
  portEXIT_CRITICAL(&g_mux);
  return t;
}

int rainProb3h() {
  if (!g_have || millis() - g_okMs > kStaleMs) return -1;
  return g_rain;
}

void writeJson(JsonObject out) {
  out["source"] = "Open-Meteo";
  out["lat"] = (float)g_lat;
  out["lon"] = (float)g_lon;
  out["rainProb3h"] = rainProb3h();
  JsonArray h = out["hourly"].to<JsonArray>();
  for (int i = 0; i < 3; i++) h.add((int)g_hourly[i]);
  out["ageSec"] = g_have ? (millis() - g_okMs) / 1000U : 0;
  out["error"] = g_err;
}

bool setLocation(float lat, float lon, String &error) {
  if (!(lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180)) { error = "bad_location"; return false; }
  g_lat = lat; g_lon = lon;
  if (g_prefs) { g_prefs->putFloat("wx_lat", lat); g_prefs->putFloat("wx_lon", lon); }
  g_refresh = true;
  return true;
}

void requestRefresh() { g_refresh = true; }

}  // namespace WeatherService
