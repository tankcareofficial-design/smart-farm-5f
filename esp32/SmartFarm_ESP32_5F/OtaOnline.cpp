#include "OtaOnline.h"
#include "Config.h"
#include <WiFi.h>
#include <HTTPClient.h>
#include <NetworkClientSecure.h>
#include <Update.h>
#include <esp_ota_ops.h>
#include <mbedtls/sha256.h>

// Root CA bundle ที่ฝังมากับ arduino-esp32 (ใช้ตรวจใบรับรอง github.com / objects.githubusercontent.com)
extern const uint8_t rootca_crt_bundle_start[] asm("_binary_x509_crt_bundle_start");
extern const uint8_t rootca_crt_bundle_end[] asm("_binary_x509_crt_bundle_end");

// ให้แอปยืนยันรุ่นใหม่เองหลัง self-test (ดู OtaOnline::loop)
bool verifyRollbackLater() { return true; }

namespace {

enum class Mode : uint8_t { Check, Install };

volatile OtaOnline::State g_state = OtaOnline::State::Idle;
volatile bool g_busy = false;
volatile uint32_t g_done = 0;
volatile uint32_t g_total = 0;
char g_error[96] = "";
char g_latestVersion[40] = "";
char g_url[200] = "";
char g_sha256[65] = "";
volatile uint32_t g_latestBuild = 0;
volatile uint32_t g_size = 0;
volatile bool g_haveManifest = false;

void setError(const char *msg) {
  snprintf(g_error, sizeof(g_error), "%s", msg);
  g_state = OtaOnline::State::Error;
}

bool urlAllowed(const String &url) {
  return url.startsWith(OTA_URL_PREFIX);
}

bool fetchManifest() {
  NetworkClientSecure client;
  client.setCACertBundle(rootca_crt_bundle_start,
                         rootca_crt_bundle_end - rootca_crt_bundle_start);
  client.setTimeout(10);
  HTTPClient http;
  http.setFollowRedirects(HTTPC_STRICT_FOLLOW_REDIRECTS);
  http.setUserAgent("SmartFarm-OTA");
  http.setTimeout(10000);
  if (!http.begin(client, OTA_MANIFEST_URL)) {
    setError("manifest_begin_failed");
    return false;
  }
  const int code = http.GET();
  if (code != 200) {
    char msg[40];
    snprintf(msg, sizeof(msg), "manifest_http_%d", code);
    setError(msg);
    http.end();
    return false;
  }
  String body = http.getString();
  http.end();
  if (body.length() == 0 || body.length() > 2048) {
    setError("manifest_size_invalid");
    return false;
  }
  JsonDocument doc;
  if (deserializeJson(doc, body)) {
    setError("manifest_json_invalid");
    return false;
  }
  const String url = doc["url"] | "";
  const String sha = doc["sha256"] | "";
  const uint32_t build = doc["build"] | 0;
  const uint32_t size = doc["size"] | 0;
  if (!urlAllowed(url) || sha.length() != 64 || build == 0 || size < 100000) {
    setError("manifest_fields_invalid");
    return false;
  }
  snprintf(g_latestVersion, sizeof(g_latestVersion), "%s",
           (const char *)(doc["version"] | ""));
  snprintf(g_url, sizeof(g_url), "%s", url.c_str());
  snprintf(g_sha256, sizeof(g_sha256), "%s", sha.c_str());
  g_latestBuild = build;
  g_size = size;
  g_haveManifest = true;
  return true;
}

bool download() {
  g_state = OtaOnline::State::Downloading;
  g_done = 0;
  g_total = g_size;
  NetworkClientSecure client;
  client.setCACertBundle(rootca_crt_bundle_start,
                         rootca_crt_bundle_end - rootca_crt_bundle_start);
  client.setTimeout(15);
  HTTPClient http;
  http.setFollowRedirects(HTTPC_STRICT_FOLLOW_REDIRECTS);
  http.setUserAgent("SmartFarm-OTA");
  http.setTimeout(15000);
  if (!http.begin(client, g_url)) {
    setError("download_begin_failed");
    return false;
  }
  const int code = http.GET();
  if (code != 200) {
    char msg[40];
    snprintf(msg, sizeof(msg), "download_http_%d", code);
    setError(msg);
    http.end();
    return false;
  }
  const int len = http.getSize();
  if (len <= 0 || (uint32_t)len != g_size) {
    setError("size_mismatch");
    http.end();
    return false;
  }
  if (!Update.begin(len)) {
    setError("update_begin_failed");
    http.end();
    return false;
  }

  mbedtls_sha256_context ctx;
  mbedtls_sha256_init(&ctx);
  mbedtls_sha256_starts(&ctx, 0);

  NetworkClient *stream = http.getStreamPtr();
  uint8_t buf[1024];
  uint32_t total = 0;
  uint32_t lastData = millis();
  while (total < (uint32_t)len) {
    if (WiFi.status() != WL_CONNECTED) {
      setError("wifi_lost");
      Update.abort();
      mbedtls_sha256_free(&ctx);
      http.end();
      return false;
    }
    const size_t avail = stream->available();
    if (avail == 0) {
      if (millis() - lastData > 20000) {
        setError("download_timeout");
        Update.abort();
        mbedtls_sha256_free(&ctx);
        http.end();
        return false;
      }
      vTaskDelay(pdMS_TO_TICKS(5));
      continue;
    }
    const size_t want = min(avail, sizeof(buf));
    const int n = stream->readBytes(buf, want);
    if (n <= 0) continue;
    mbedtls_sha256_update(&ctx, buf, n);
    if (Update.write(buf, n) != (size_t)n) {
      setError("flash_write_failed");
      Update.abort();
      mbedtls_sha256_free(&ctx);
      http.end();
      return false;
    }
    total += n;
    g_done = total;
    lastData = millis();
    vTaskDelay(1);  // ให้ task อื่น (รีเลย์/ตาราง) ได้ CPU
  }
  http.end();

  g_state = OtaOnline::State::Verifying;
  uint8_t digest[32];
  mbedtls_sha256_finish(&ctx, digest);
  mbedtls_sha256_free(&ctx);
  char hex[65];
  for (int i = 0; i < 32; i++) snprintf(hex + i * 2, 3, "%02x", digest[i]);
  if (strcasecmp(hex, g_sha256) != 0) {
    setError("sha256_mismatch");
    Update.abort();
    return false;
  }
  if (!Update.end(true)) {
    setError("update_end_failed");
    return false;
  }
  return true;
}

void worker(void *arg) {
  const Mode mode = (Mode)(intptr_t)arg;
  g_error[0] = '\0';
  g_state = OtaOnline::State::Checking;
  bool ok = false;
  if (WiFi.status() != WL_CONNECTED) {
    setError("no_internet_wifi");
  } else if (fetchManifest()) {
    if (mode == Mode::Check) {
      g_state = OtaOnline::State::Checked;
      ok = true;
    } else if (g_latestBuild <= FW_BUILD) {
      setError("already_latest");
    } else if (download()) {
      g_state = OtaOnline::State::Rebooting;
      ok = true;
      vTaskDelay(pdMS_TO_TICKS(1500));
      ESP.restart();
    }
  }
  (void)ok;
  g_busy = false;
  vTaskDelete(nullptr);
}

bool launch(Mode mode) {
  if (g_busy) return false;
  g_busy = true;
  if (xTaskCreate(worker, "ota_online", 12288, (void *)(intptr_t)mode, 1,
                  nullptr) != pdPASS) {
    g_busy = false;
    setError("task_create_failed");
    return false;
  }
  return true;
}

}  // namespace

void OtaOnline::begin() {}

void OtaOnline::loop() {
  static bool confirmed = false;
  if (confirmed || millis() < 45000UL) return;
  confirmed = true;
  const esp_partition_t *running = esp_ota_get_running_partition();
  esp_ota_img_states_t state;
  if (running != nullptr &&
      esp_ota_get_state_partition(running, &state) == ESP_OK &&
      state == ESP_OTA_IMG_PENDING_VERIFY) {
    esp_ota_mark_app_valid_cancel_rollback();
    Serial.println("[OTA] new firmware confirmed");
  }
}

bool OtaOnline::startCheck() { return launch(Mode::Check); }
bool OtaOnline::startInstall() { return launch(Mode::Install); }

void OtaOnline::writeJson(JsonObject out) {
  static const char *names[] = {"idle",     "checking",  "checked", "downloading",
                                "verifying", "rebooting", "error"};
  out["state"] = names[(uint8_t)g_state];
  out["busy"] = (bool)g_busy;
  out["currentVersion"] = FW_VERSION;
  out["currentBuild"] = FW_BUILD;
  out["stationConnected"] = WiFi.status() == WL_CONNECTED;
  if (g_haveManifest) {
    out["latestVersion"] = g_latestVersion;
    out["latestBuild"] = (uint32_t)g_latestBuild;
    out["updateAvailable"] = g_latestBuild > FW_BUILD;
    out["size"] = (uint32_t)g_size;
  }
  if (g_state == State::Downloading || g_state == State::Verifying) {
    out["done"] = (uint32_t)g_done;
    out["total"] = (uint32_t)g_total;
  }
  if (g_state == State::Error) out["error"] = g_error;
}
