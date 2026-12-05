#include "CloudReporter.h"
#include "Config.h"
#include <WiFi.h>
#include <HTTPClient.h>
#include <NetworkClientSecure.h>
#include <Preferences.h>

// ใบรับรองรากที่ฝังมากับ arduino-esp32 (ตัวเดียวกับ OtaOnline)
extern const uint8_t rootca_crt_bundle_start[] asm("_binary_x509_crt_bundle_start");
extern const uint8_t rootca_crt_bundle_end[] asm("_binary_x509_crt_bundle_end");

namespace {

enum class CState : uint8_t { Off, Waiting, SigningIn, Online, Error };

portMUX_TYPE g_mux = portMUX_INITIALIZER_UNLOCKED;  // เฉพาะ g_latest (ไม่มีการจองหน่วยความจำ)
SemaphoreHandle_t g_credLock = nullptr;                // ค่าตั้งที่เป็น String
CloudSnapshot g_latest;          // จาก loop()
volatile bool g_haveLatest = false;

// ค่าตั้ง (แก้จาก loop/เว็บเซิร์ฟเวอร์ -> ป้องกันด้วย g_credLock + g_configGen)
String g_deviceId;
String g_apiKey, g_project, g_email, g_password;
volatile uint32_t g_configGen = 0;
volatile bool g_configured = false;

// สถานะสำหรับ /api/v3/cloud/status
volatile CState g_state = CState::Off;
char g_error[48] = "";
volatile uint32_t g_lastOkMs = 0;
volatile uint32_t g_okCount = 0;
volatile uint32_t g_failCount = 0;
TaskHandle_t g_task = nullptr;

constexpr uint32_t kTokenLifetimeMs = 50UL * 60UL * 1000UL;  // idToken อายุ 60 นาที ต่อใหม่ที่ 50
constexpr uint32_t kMinFreeHeap = 60000;

// 15 s, 30 s, 60 s ... สูงสุด 10 นาที
uint32_t nextBackoff(uint32_t current) {
  if (current == 0) return 15000UL;
  return current >= 300000UL ? 600000UL : current * 2;
}

void setError(const char *msg) {
  snprintf(g_error, sizeof(g_error), "%s", msg);
  g_state = CState::Error;
  g_failCount = g_failCount + 1;
}

void loadPrefs() {
  Preferences p;
  p.begin("cloud", true);
  const String api = p.getString("api", "");
  const String proj = p.getString("proj", "");
  const String email = p.getString("email", "");
  const String pass = p.getString("pass", "");
  p.end();
  xSemaphoreTake(g_credLock, portMAX_DELAY);
  g_apiKey = api;
  g_project = proj;
  g_email = email;
  g_password = pass;
  g_configured = !api.isEmpty() && !proj.isEmpty() && !email.isEmpty() && !pass.isEmpty();
  g_configGen = g_configGen + 1;
  xSemaphoreGive(g_credLock);
}

struct Creds {
  String api, proj, email, pass;
  uint32_t gen;
  bool ok;
};

Creds readCreds() {
  Creds c;
  xSemaphoreTake(g_credLock, portMAX_DELAY);
  c.api = g_apiKey;
  c.proj = g_project;
  c.email = g_email;
  c.pass = g_password;
  c.gen = g_configGen;
  c.ok = g_configured;
  xSemaphoreGive(g_credLock);
  return c;
}

bool beginHttps(HTTPClient &http, NetworkClientSecure &client, const String &url) {
  client.setCACertBundle(rootca_crt_bundle_start,
                         rootca_crt_bundle_end - rootca_crt_bundle_start);
  client.setTimeout(10);
  http.setTimeout(10000);
  http.setUserAgent("SmartFarm-Cloud");
  return http.begin(client, url);
}

// คืน idToken หรือ "" (ตั้ง g_error แล้ว)
String signIn(const Creds &c) {
  g_state = CState::SigningIn;
  NetworkClientSecure client;
  HTTPClient http;
  const String url =
      String("https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=") + c.api;
  if (!beginHttps(http, client, url)) {
    setError("signin_begin_failed");
    return "";
  }
  http.addHeader("Content-Type", "application/json");
  JsonDocument req;
  req["email"] = c.email;
  req["password"] = c.pass;
  req["returnSecureToken"] = true;
  String body;
  serializeJson(req, body);
  const int code = http.POST(body);
  const String resp = http.getString();
  http.end();
  if (code != 200) {
    // 400 = บัญชี/รหัสผิด หรือบัญชีถูกลบ; อย่างอื่นมักเป็นเน็ต
    char msg[40];
    snprintf(msg, sizeof(msg), code == 400 ? "signin_rejected" : "signin_http_%d", code);
    setError(msg);
    return "";
  }
  JsonDocument filter;
  filter["idToken"] = true;
  JsonDocument doc;
  if (deserializeJson(doc, resp, DeserializationOption::Filter(filter))) {
    setError("signin_json_invalid");
    return "";
  }
  String token = doc["idToken"] | "";
  if (token.length() < 100) {
    setError("signin_no_token");
    return "";
  }
  return token;
}

// 0 = สำเร็จ, 1 = ต้องล็อกอินใหม่, 2 = ล้มเหลวอื่น
int commit(const Creds &c, const String &token, const CloudSnapshot &s) {
  static char body[1024];
  const size_t n = cloudpayload::buildCommitBody(body, sizeof(body), c.proj.c_str(),
                                                 g_deviceId.c_str(), s, FW_VERSION, FW_BUILD);
  if (n == 0) {
    setError("payload_invalid");
    return 2;
  }
  NetworkClientSecure client;
  HTTPClient http;
  const String url = String("https://firestore.googleapis.com/v1/projects/") + c.proj +
                     "/databases/(default)/documents:commit";
  if (!beginHttps(http, client, url)) {
    setError("commit_begin_failed");
    return 2;
  }
  http.addHeader("Content-Type", "application/json");
  http.addHeader("Authorization", String("Bearer ") + token);
  const int code = http.POST((uint8_t *)body, n);
  http.end();
  if (code == 200) return 0;
  if (code == 401) return 1;
  char msg[40];
  // 403 = กฎไม่อนุญาต (กล่องถูกยกเลิกการเชื่อม/ผูกบัญชีใหม่), 404 = ไม่มีเอกสาร devices/{id}
  snprintf(msg, sizeof(msg), "commit_http_%d", code);
  setError(msg);
  return 2;
}

void worker(void *) {
  String token;
  uint32_t tokenAtMs = 0;
  uint32_t tokenGen = 0;
  CloudSnapshot sent;
  bool hasSent = false;
  uint32_t lastSentMs = 0;
  uint32_t backoffMs = 0;
  uint32_t nextTryMs = 0;
  uint32_t configAtMs = 0;

  for (;;) {
    vTaskDelay(pdMS_TO_TICKS(1000));
    const Creds c = readCreds();
    if (!c.ok) {
      g_state = CState::Off;
      token = "";
      hasSent = false;
      continue;
    }
    if (c.gen != tokenGen) {  // ตั้งค่าใหม่ -> เริ่มใหม่ทันที
      token = "";
      tokenGen = c.gen;
      hasSent = false;
      backoffMs = 0;
      nextTryMs = 0;
      configAtMs = millis();
      g_error[0] = '\0';
    }
    const uint32_t now = millis();
    if (WiFi.status() != WL_CONNECTED) {
      if (g_state != CState::Error) g_state = CState::Waiting;
      continue;
    }
    if ((int32_t)(now - nextTryMs) < 0) continue;
    if (!g_haveLatest) continue;

    CloudSnapshot snap;
    portENTER_CRITICAL(&g_mux);
    snap = g_latest;
    portEXIT_CRITICAL(&g_mux);

    if (!cloudpayload::shouldSend(snap, sent, hasSent, now - lastSentMs)) continue;
    if (ESP.getFreeHeap() < kMinFreeHeap) {
      setError("low_memory");
      nextTryMs = now + 30000;
      continue;
    }

    if (token.isEmpty() || now - tokenAtMs > kTokenLifetimeMs) {
      token = signIn(c);
      if (token.isEmpty()) {
        // รหัสผิดไม่หายเองเร็ว ๆ -> รอนาน; เน็ตมีปัญหา -> ถอยเพิ่มทีละเท่า
        backoffMs = strcmp(g_error, "signin_rejected") == 0
                        ? 600000UL
                        : nextBackoff(backoffMs);
        nextTryMs = millis() + backoffMs;
        continue;
      }
      tokenAtMs = millis();
    }

    int r = commit(c, token, snap);
    if (r == 1) {  // token หมดอายุก่อนกำหนด
      token = signIn(c);
      if (!token.isEmpty()) {
        tokenAtMs = millis();
        r = commit(c, token, snap);
      } else {
        r = 2;
      }
    }
    if (r == 0) {
      sent = snap;
      hasSent = true;
      lastSentMs = millis();
      g_lastOkMs = lastSentMs;
      g_okCount = g_okCount + 1;
      g_error[0] = '\0';
      g_state = CState::Online;
      backoffMs = 0;
    } else {
      if (r == 1) token = "";
      backoffMs = nextBackoff(backoffMs);
      // ช่วง 30 นาทีแรกหลังตั้งค่า แอปอาจยังผูกกล่องไม่เสร็จ (404/403) -> ลองถี่ขึ้น
      if (millis() - configAtMs < 1800000UL && backoffMs > 30000UL) backoffMs = 30000UL;
      nextTryMs = millis() + backoffMs;
    }
  }
}

}  // namespace

void CloudReporter::begin(const String &deviceId) {
  g_deviceId = deviceId;
  if (g_credLock == nullptr) g_credLock = xSemaphoreCreateMutex();
  loadPrefs();
  if (g_task == nullptr) {
    // TLS ต้องใช้ stack มาก (ใกล้เคียง OtaOnline)
    xTaskCreate(worker, "cloud_report", 12288, nullptr, 1, &g_task);
  }
}

void CloudReporter::update(const CloudSnapshot &snapshot) {
  portENTER_CRITICAL(&g_mux);
  g_latest = snapshot;
  portEXIT_CRITICAL(&g_mux);
  g_haveLatest = true;
}

bool CloudReporter::configure(const String &apiKey, const String &projectId,
                              const String &email, const String &password,
                              String &errorCode) {
  if (!cloudpayload::safeToken(projectId.c_str(), 63)) {
    errorCode = "invalid_project";
    return false;
  }
  if (!cloudpayload::safeToken(apiKey.c_str(), 80) || apiKey.length() < 20) {
    errorCode = "invalid_api_key";
    return false;
  }
  if (email.length() < 6 || email.length() > 120 || email.indexOf('@') < 1) {
    errorCode = "invalid_email";
    return false;
  }
  if (password.length() < 12 || password.length() > 64) {
    errorCode = "invalid_password";
    return false;
  }
  Preferences p;
  p.begin("cloud", false);
  p.putString("api", apiKey);
  p.putString("proj", projectId);
  p.putString("email", email);
  p.putString("pass", password);
  p.end();
  loadPrefs();
  return true;
}

void CloudReporter::clear() {
  Preferences p;
  p.begin("cloud", false);
  p.clear();
  p.end();
  loadPrefs();
}

void CloudReporter::writeJson(JsonObject out) {
  static const char *names[] = {"off", "waiting_internet", "signing_in", "online", "error"};
  const Creds c = readCreds();
  out["configured"] = c.ok;
  out["state"] = names[(uint8_t)g_state];
  if (c.ok) {
    out["projectId"] = c.proj;
    out["email"] = c.email;  // ไม่ส่งรหัสผ่าน/API key กลับ
  }
  out["docId"] = g_deviceId;
  out["okCount"] = (uint32_t)g_okCount;
  out["failCount"] = (uint32_t)g_failCount;
  if (g_lastOkMs != 0) out["lastOkAgeSec"] = (uint32_t)((millis() - g_lastOkMs) / 1000UL);
  if (g_error[0] != '\0') out["error"] = g_error;
}
