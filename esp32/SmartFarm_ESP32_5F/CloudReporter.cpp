#include "CloudReporter.h"
#include "Config.h"
#include <WiFi.h>
#include <HTTPClient.h>
#include "Security.h"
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
CloudCommand g_cmd;              // จาก worker -> loop() (ป้องกันด้วย g_mux)
volatile bool g_cmdReady = false;
CloudAck g_ack;                  // จาก loop() -> worker (ป้องกันด้วย g_mux)
char g_lastCmdId[25] = "";       // เฉพาะ worker
char g_lastRpcId[25] = "";       // เฉพาะ worker
volatile uint32_t g_rpcCount = 0;
constexpr size_t kMaxRpcBody = 24000;  // ข้อความตอบกลับที่ส่งขึ้นคลาวด์ได้
volatile uint32_t g_cmdCount = 0;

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

// ---- การเชื่อมต่อ Firestore แบบใช้ซ้ำ (keep-alive) ----
// เปิด TLS ใหม่ทุกครั้งใช้ ~1-2 วินาที; ใช้การเชื่อมต่อเดิมเหลือ ~0.1-0.3 วินาทีต่อคำขอ
// ใช้เฉพาะใน worker task (ไม่มีงานอื่นแตะ) ถ้าการเชื่อมต่อเดิมตาย ปิดแล้วลองใหม่ 1 ครั้ง
// HTTPClient ต้องอยู่ถาวรด้วย: ตัวทำลายของ HTTPClient ปิดการเชื่อมต่อที่ค้างไว้
NetworkClientSecure *g_fs = nullptr;
HTTPClient *g_fsHttp = nullptr;

void fsReset() {
  if (g_fs != nullptr) g_fs->stop();
}

// method: "GET" / "POST"; คืนรหัส HTTP (ติดลบ = ต่อไม่ได้) ใส่เนื้อหาใน out (อ่านทั้งก้อนเสมอ
// เพื่อให้การเชื่อมต่อพร้อมสำหรับคำขอถัดไป)
int fsRequest(bool post, const String &url, const String &token, const uint8_t *body,
              size_t len, String &out, String *date = nullptr) {
  if (g_fs == nullptr) {
    g_fs = new NetworkClientSecure();
    g_fs->setCACertBundle(rootca_crt_bundle_start,
                          rootca_crt_bundle_end - rootca_crt_bundle_start);
    g_fsHttp = new HTTPClient();
  }
  int code = -1;
  for (int attempt = 0; attempt < 2; attempt++) {
    HTTPClient &http = *g_fsHttp;
    http.setReuse(true);
    g_fs->setTimeout(10);
    http.setTimeout(10000);
    http.setUserAgent("SmartFarm-Cloud");
    if (!http.begin(*g_fs, url)) {
      fsReset();
      continue;
    }
    http.addHeader("Authorization", String("Bearer ") + token);
    if (post) http.addHeader("Content-Type", "application/json");
    static const char *wanted[] = {"Date"};
    if (date != nullptr) http.collectHeaders(wanted, 1);
    code = post ? http.POST(const_cast<uint8_t *>(body), len) : http.GET();
    if (code > 0) {
      out = http.getString();
      if (date != nullptr) *date = http.header("Date");
      http.end();
      return code;
    }
    http.end();
    fsReset();  // การเชื่อมต่อเดิมถูกปิดไปแล้ว -> เปิดใหม่
  }
  return code;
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
int commit(const Creds &c, const String &token, const CloudSnapshot &s, const CloudAck &ack) {
  static char body[1536];
  static bool extAllowed = true;  // กฎ Firestore รุ่นเก่าไม่รู้จัก ext -> ส่งแบบเดิมจนกว่าจะรีสตาร์ต
  size_t n = cloudpayload::buildCommitBody(body, sizeof(body), c.proj.c_str(),
                                                 g_deviceId.c_str(), s, FW_VERSION, FW_BUILD,
                                                 &ack, extAllowed);
  if (n == 0) {
    setError("payload_invalid");
    return 2;
  }
  const String url = String("https://firestore.googleapis.com/v1/projects/") + c.proj +
                     "/databases/(default)/documents:commit";
  String resp;
  int code = fsRequest(true, url, token, (const uint8_t *)body, n, resp);
  if (code == 403 && extAllowed) {
    n = cloudpayload::buildCommitBody(body, sizeof(body), c.proj.c_str(), g_deviceId.c_str(), s,
                                      FW_VERSION, FW_BUILD, &ack, false);
    code = fsRequest(true, url, token, (const uint8_t *)body, n, resp);
    if (code == 200) extAllowed = false;
  }
  if (code == 200) return 0;
  if (code == 401) return 1;
  char msg[40];
  // 403 = กฎไม่อนุญาต (กล่องถูกยกเลิกการเชื่อม/ผูกบัญชีใหม่), 404 = ไม่มีเอกสาร devices/{id}
  snprintf(msg, sizeof(msg), "commit_http_%d", code);
  setError(msg);
  return 2;
}

// ---- ท่อส่งคำขอ HTTP ผ่าน Firestore: แอปเดิมคุยกับกล่องจากที่ไหนก็ได้ ----
// แอปเขียน devices/{id}.rpc {id,m,p,b,at}; กล่องเรียก API ของตัวเองทางลูปแบ็ก (127.0.0.1)
// แล้วเขียนคำตอบที่ devices/{id}.res {id,s,b} เส้นทางที่เปลี่ยนค่าเครือข่าย/คลาวด์/เฟิร์มแวร์ถูกห้าม
// คืนรหัส HTTP (ติดลบ = ต่อลูปแบ็กไม่ได้) ใส่เนื้อหาใน out
int runLoopback(bool post, const String &path, const String &body, String &out) {
  WiFiClient client;
  HTTPClient http;
  http.setTimeout(8000);
  http.setReuse(false);
  if (!http.begin(client, "127.0.0.1", 80, path)) return -1;
  http.addHeader("X-SF-Key", Security::key());
  int code;
  if (post) {
    http.addHeader("Content-Type", "application/json");
    code = http.POST(body);
  } else {
    code = http.GET();
  }
  if (code > 0) {
    if (http.getSize() > (int)kMaxRpcBody) {
      code = 507;
      out = "{\"error\":\"response_too_large\"}";
    } else {
      out = http.getString();
    }
  }
  http.end();
  return code;
}

// เขียน res กลับ คืน true ถ้าสำเร็จ
bool commitRpcResult(const Creds &c, const String &token, const char *id, int status,
                     const String &body) {
  JsonDocument d;
  JsonObject w = d["writes"][0].to<JsonObject>();
  JsonObject u = w["update"].to<JsonObject>();
  u["name"] = String("projects/") + c.proj + "/databases/(default)/documents/devices/" + g_deviceId;
  JsonObject rf = u["fields"]["res"]["mapValue"]["fields"].to<JsonObject>();
  rf["id"]["stringValue"] = id;
  rf["s"]["integerValue"] = String(status);
  rf["b"]["stringValue"] = body;
  w["updateMask"]["fieldPaths"][0] = "res";
  w["updateTransforms"][0]["fieldPath"] = "lastSeen";
  w["updateTransforms"][0]["setToServerValue"] = "REQUEST_TIME";
  w["currentDocument"]["exists"] = true;
  String payload;
  serializeJson(d, payload);
  d.clear();

  const String url = String("https://firestore.googleapis.com/v1/projects/") + c.proj +
                     "/databases/(default)/documents:commit";
  String resp;
  const int code = fsRequest(true, url, token, (const uint8_t *)payload.c_str(),
                             payload.length(), resp);
  return code == 200;
}

void handleRpc(const Creds &c, const String &token, JsonObjectConst rf, int64_t nowEpoch) {
  const char *id = rf["id"]["stringValue"] | "";
  if (!cloudpayload::safeToken(id, 24) || strcmp(id, g_lastRpcId) == 0) return;
  snprintf(g_lastRpcId, sizeof(g_lastRpcId), "%s", id);
  int64_t at = 0;
  if (!cloudpayload::parseIsoUtc(rf["at"]["timestampValue"] | "", at) ||
      !cloudpayload::commandFresh(at, nowEpoch)) {
    commitRpcResult(c, token, id, 408, "{\"error\":\"expired\"}");
    return;
  }
  const char *m = rf["m"]["stringValue"] | "";
  const char *path = rf["p"]["stringValue"] | "";
  if (m[0] == 'B') {  // GET หลาย path ในครั้งเดียว (หน้าแอปถามทุกรอบ)
    static char paths[cloudpayload::RPC_BATCH_MAX][cloudpayload::RPC_PATH_MAX + 1];
    const size_t n = cloudpayload::splitBatchPaths(path, paths, cloudpayload::RPC_BATCH_MAX);
    if (n == 0) {
      commitRpcResult(c, token, id, 403, "{\"error\":\"path_not_allowed\"}");
      return;
    }
    JsonDocument d;
    JsonArray r = d["r"].to<JsonArray>();
    for (size_t i = 0; i < n; i++) {
      String out;
      const int code = runLoopback(false, String(paths[i]), String(), out);
      JsonObject item = r.add<JsonObject>();
      item["s"] = code > 0 ? code : 502;
      item["b"] = code > 0 ? out : String("{\"error\":\"loopback_failed\"}");
    }
    g_rpcCount = g_rpcCount + 1;
    if (measureJson(d) > kMaxRpcBody) {  // ใหญ่เกิน -> ให้แอปถามทีละ path
      commitRpcResult(c, token, id, 507, "{\"error\":\"response_too_large\"}");
      return;
    }
    String all;
    serializeJson(d, all);
    d.clear();
    commitRpcResult(c, token, id, 200, all);
    return;
  }
  const bool post = m[0] == 'P';
  if ((m[0] != 'G' && m[0] != 'P') || !cloudpayload::rpcPathAllowed(path)) {
    commitRpcResult(c, token, id, 403, "{\"error\":\"path_not_allowed\"}");
    return;
  }
  String out;
  const int code = runLoopback(post, String(path), String(rf["b"]["stringValue"] | ""), out);
  g_rpcCount = g_rpcCount + 1;
  if (code <= 0) {
    commitRpcResult(c, token, id, 502, "{\"error\":\"loopback_failed\"}");
  } else {
    commitRpcResult(c, token, id, code, out);
  }
}

void queueAck(const char *id, bool ok, const char *reason) {
  portENTER_CRITICAL(&g_mux);
  g_ack.pending = true;
  snprintf(g_ack.id, sizeof(g_ack.id), "%s", id);
  g_ack.ok = ok;
  snprintf(g_ack.reason, sizeof(g_ack.reason), "%s", reason);
  portEXIT_CRITICAL(&g_mux);
}

// อ่านคำสั่งจากแอป (devices/{id}.cmd) และสัญญาณ live
// 0 = สำเร็จ, 1 = ต้องล็อกอินใหม่, 2 = ล้มเหลวอื่น
int pollCommand(const Creds &c, const String &token, bool &liveFresh, bool &hadRpc) {
  liveFresh = false;
  hadRpc = false;
  const String url = String("https://firestore.googleapis.com/v1/projects/") + c.proj +
                     "/databases/(default)/documents/devices/" + g_deviceId +
                     "?mask.fieldPaths=cmd&mask.fieldPaths=live&mask.fieldPaths=rpc";
  String resp;
  String date;
  const int code = fsRequest(false, url, token, nullptr, 0, resp, &date);
  if (code == 401) return 1;
  if (code != 200) {
    char msg[40];
    snprintf(msg, sizeof(msg), "poll_http_%d", code);
    setError(msg);
    return 2;
  }

  int64_t nowEpoch = 0;
  if (!cloudpayload::parseHttpDate(date.c_str(), nowEpoch)) return 0;  // ไม่รู้เวลา -> ไม่ทำคำสั่ง

  JsonDocument filter;
  filter["fields"]["cmd"]["mapValue"]["fields"] = true;
  filter["fields"]["live"]["timestampValue"] = true;
  filter["fields"]["rpc"]["mapValue"]["fields"] = true;
  JsonDocument doc;
  if (deserializeJson(doc, resp, DeserializationOption::Filter(filter))) return 0;

  int64_t liveAt = 0;
  if (cloudpayload::parseIsoUtc(doc["fields"]["live"]["timestampValue"] | "", liveAt)) {
    const int64_t age = nowEpoch - liveAt;
    liveFresh = age >= -30 && age <= CLOUD_LIVE_WINDOW_SEC;
  }

  JsonObjectConst rf = doc["fields"]["rpc"]["mapValue"]["fields"];
  if (!rf.isNull()) {
    const char *rid = rf["id"]["stringValue"] | "";
    if (cloudpayload::safeToken(rid, 24) && strcmp(rid, g_lastRpcId) != 0) {
      hadRpc = true;
      handleRpc(c, token, rf, nowEpoch);
    }
  }

  JsonObjectConst cf = doc["fields"]["cmd"]["mapValue"]["fields"];
  if (cf.isNull()) return 0;
  const char *id = cf["id"]["stringValue"] | "";
  if (!cloudpayload::safeToken(id, 24)) return 0;
  if (strcmp(id, g_lastCmdId) == 0) return 0;  // ทำ/ตอบไปแล้ว
  if (g_cmdReady) return 0;                    // รอ loop() รับคำสั่งก่อนหน้า

  snprintf(g_lastCmdId, sizeof(g_lastCmdId), "%s", id);
  int64_t cmdAt = 0;
  if (!cloudpayload::parseIsoUtc(cf["at"]["timestampValue"] | "", cmdAt) ||
      !cloudpayload::commandFresh(cmdAt, nowEpoch)) {
    queueAck(id, false, "expired");
    return 0;
  }
  const int ch = atoi(cf["ch"]["integerValue"] | "-1");
  const long secs = atol(cf["secs"]["integerValue"] | "0");
  if (ch < 0 || ch > 7 || !cf["on"]["booleanValue"].is<bool>()) {
    queueAck(id, false, "bad_command");
    return 0;
  }
  CloudCommand cmd;
  snprintf(cmd.id, sizeof(cmd.id), "%s", id);
  cmd.channel = (uint8_t)ch;
  cmd.on = cf["on"]["booleanValue"].as<bool>();
  cmd.seconds = cloudpayload::clampSeconds(secs);
  portENTER_CRITICAL(&g_mux);
  g_cmd = cmd;
  g_cmdReady = true;
  portEXIT_CRITICAL(&g_mux);
  g_cmdCount = g_cmdCount + 1;
  return 0;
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
  uint32_t nextPollMs = 0;
  uint32_t configAtMs = 0;

  for (;;) {
    vTaskDelay(pdMS_TO_TICKS(300));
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
      nextPollMs = 0;
      configAtMs = millis();
      g_error[0] = '\0';
      g_lastCmdId[0] = '\0';
      g_lastRpcId[0] = '\0';
      fsReset();
    }
    const uint32_t now = millis();
    if (WiFi.status() != WL_CONNECTED) {
      if (g_state != CState::Error) g_state = CState::Waiting;
      continue;
    }
    if ((int32_t)(now - nextTryMs) < 0) continue;
    if (!g_haveLatest) continue;

    CloudSnapshot snap;
    CloudAck ack;
    portENTER_CRITICAL(&g_mux);
    snap = g_latest;
    ack = g_ack;
    portEXIT_CRITICAL(&g_mux);

    const uint32_t sinceSent = now - lastSentMs;
    const bool needSend = cloudpayload::shouldSend(snap, sent, hasSent, sinceSent) ||
                          (ack.pending && hasSent && sinceSent >= 1500);
    // ถามคำสั่งหลังส่งสถานะสำเร็จครั้งแรก (เอกสารต้องมีแล้ว)
    const bool needPoll = hasSent && (int32_t)(now - nextPollMs) >= 0;
    if (!needSend && !needPoll) continue;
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

    if (needPoll) {
      bool live = false;
      bool hadRpc = false;
      const int pr = pollCommand(c, token, live, hadRpc);
      if (pr == 1) {
        token = "";
        continue;
      }
      nextPollMs = millis() + (hadRpc ? 300UL
                               : pr == 0 && live ? CLOUD_POLL_LIVE_MS
                                                 : CLOUD_POLL_IDLE_MS);
      if (pr == 0 && g_state == CState::Error && strncmp(g_error, "poll_", 5) == 0) {
        g_error[0] = '\0';
        g_state = CState::Online;
      }
      if (!needSend) continue;
    }

    int r = commit(c, token, snap, ack);
    if (r == 1) {  // token หมดอายุก่อนกำหนด
      token = signIn(c);
      if (!token.isEmpty()) {
        tokenAtMs = millis();
        r = commit(c, token, snap, ack);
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
      if (ack.pending) {
        portENTER_CRITICAL(&g_mux);
        if (strcmp(g_ack.id, ack.id) == 0) g_ack.pending = false;  // ถ้ามีคำตอบใหม่กว่า ให้คงไว้
        portEXIT_CRITICAL(&g_mux);
      }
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

bool CloudReporter::takeCommand(CloudCommand &out) {
  if (!g_cmdReady) return false;
  portENTER_CRITICAL(&g_mux);
  out = g_cmd;
  g_cmdReady = false;
  portEXIT_CRITICAL(&g_mux);
  return true;
}

void CloudReporter::reportResult(const char *id, bool ok, const char *reason) {
  queueAck(id, ok, reason);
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
  out["commandCount"] = (uint32_t)g_cmdCount;
  out["rpcCount"] = (uint32_t)g_rpcCount;
  if (g_lastOkMs != 0) out["lastOkAgeSec"] = (uint32_t)((millis() - g_lastOkMs) / 1000UL);
  if (g_error[0] != '\0') out["error"] = g_error;
}
