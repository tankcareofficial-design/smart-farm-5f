// g++ -std=c++17 -Wall -Wextra -Werror -I../SmartFarm_ESP32_5F test_cloud_payload.cpp && ./a.out
#include "CloudPayload.h"
#include <cstdio>
#include <cstring>

static int fails = 0;
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #c); ++fails; } } while (0)

using namespace cloudpayload;

int main() {
  CloudSnapshot a, b;
  // first send always
  CHECK(shouldSend(a, b, false, 0));
  // nothing changed -> wait for heartbeat
  CHECK(!shouldSend(a, b, true, 59999));
  CHECK(shouldSend(a, b, true, 60000));
  // relay change: 5 s min gap
  a.relayMask = 0x01;
  CHECK(!shouldSend(a, b, true, 4999));
  CHECK(shouldSend(a, b, true, 5000));
  a = b;
  a.emergency = true;
  CHECK(shouldSend(a, b, true, 5000));
  // sensor noise ignored, big move after 30 s
  a = b; b.soil = 50.0f; a.soil = 51.0f;
  CHECK(!shouldSend(a, b, true, 40000));
  a.soil = 52.0f;
  CHECK(!shouldSend(a, b, true, 29999));
  CHECK(shouldSend(a, b, true, 30000));
  // NaN -> value counts as moved; NaN == NaN does not
  CloudSnapshot n1, n2;
  CHECK(!sensorsMoved(n1, n2));
  n1.temp = 25.0f;
  CHECK(sensorsMoved(n1, n2));
  // rssi alone never triggers
  a = b; a.rssi = -40; b.rssi = -90;
  CHECK(!shouldSend(a, b, true, 59000));

  // IP change counts as a state change
  a = b; snprintf(a.ip, sizeof(a.ip), "192.168.1.20");
  CHECK(shouldSend(a, b, true, 5000));
  CHECK(validIp("192.168.1.20"));
  CHECK(!validIp("192.168.1"));
  CHECK(!validIp("1.2.3.4\"x"));
  CHECK(!validIp(""));

  // body
  CloudSnapshot s;
  s.relayMask = 5; s.emergency = false; s.soil = 45.26f; s.temp = NAN; s.hum = 70.0f; s.rssi = -61;
  snprintf(s.ip, sizeof(s.ip), "10.0.0.7");
  char buf[1400];
  const size_t n = buildCommitBody(buf, sizeof(buf), "ok-42fab", "sf-1A2B3C4D5E6F", s, "0.9.0-5f-r8.18-cloud-1", 2);
  CHECK(n > 0 && n == strlen(buf));
  CHECK(strstr(buf, "\"name\":\"projects/ok-42fab/databases/(default)/documents/devices/sf-1A2B3C4D5E6F\"") != nullptr);
  CHECK(strstr(buf, "\"relays\":{\"integerValue\":\"5\"}") != nullptr);
  CHECK(strstr(buf, "\"soil\":{\"doubleValue\":45.3}") != nullptr);
  CHECK(strstr(buf, "\"temp\":{\"nullValue\":null}") != nullptr);
  CHECK(strstr(buf, "\"rssi\":{\"integerValue\":\"-61\"}") != nullptr);
  CHECK(strstr(buf, "\"setToServerValue\":\"REQUEST_TIME\"") != nullptr);
  CHECK(strstr(buf, "\"currentDocument\":{\"exists\":true}") != nullptr);
  CHECK(strstr(buf, "\"ip\":{\"stringValue\":\"10.0.0.7\"}") != nullptr);
  CHECK(strstr(buf, "\"build\",\"ip\"]") != nullptr);
  // balanced braces / brackets
  int br = 0, sq = 0;
  for (const char *p = buf; *p; ++p) { br += (*p == '{') - (*p == '}'); sq += (*p == '[') - (*p == ']'); CHECK(br >= 0 && sq >= 0); }
  CHECK(br == 0 && sq == 0);
  // injection / bad ids refused
  CHECK(buildCommitBody(buf, sizeof(buf), "ok-42fab", "sf-1\"}", s, "v", 1) == 0 && buf[0] == '\0');
  CHECK(buildCommitBody(buf, sizeof(buf), "ok/x", "sf-1", s, "v", 1) == 0);
  CHECK(buildCommitBody(buf, sizeof(buf), "", "sf-1", s, "v", 1) == 0);
  // too small buffer
  CHECK(buildCommitBody(buf, 100, "ok-42fab", "sf-1A2B3C4D5E6F", s, "v", 1) == 0 && buf[0] == '\0');

  // ---- คำสั่งจากแอป ----
  int64_t t1 = 0, t2 = 0;
  CHECK(parseIsoUtc("2026-12-06T04:05:00.123Z", t1));
  CHECK(parseHttpDate("Sun, 06 Dec 2026 04:05:30 GMT", t2));
  CHECK(t1 == 1796529900LL);        // 2026-12-06 04:05:00 UTC
  CHECK(t2 == t1 + 30);
  CHECK(!parseIsoUtc("2026-12-06 04:05:00Z", t1));
  CHECK(!parseIsoUtc("garbage", t1));
  CHECK(!parseHttpDate("Sun, 06 Foo 2026 04:05:30 GMT", t2));
  CHECK(!parseHttpDate(nullptr, t2));
  CHECK(commandFresh(1000, 1000));
  CHECK(commandFresh(1000, 1090));
  CHECK(!commandFresh(1000, 1091));      // เก่าเกินไป
  CHECK(commandFresh(1030, 1000));       // นาฬิกาคลาดเล็กน้อยได้
  CHECK(!commandFresh(1031, 1000));      // มาจากอนาคตเกินจริง
  CHECK(clampSeconds(0) == 30 && clampSeconds(600) == 600 && clampSeconds(99999) == 3600);
  CHECK(clampSeconds(-5) == 30);

  // ack ถูกต่อท้ายใน body และ updateMask
  CloudAck ack;
  ack.pending = true; ack.ok = true;
  snprintf(ack.id, sizeof(ack.id), "c1abc2def3");
  snprintf(ack.reason, sizeof(ack.reason), "ok");
  const size_t na = buildCommitBody(buf, sizeof(buf), "ok-42fab", "sf-1A2B3C4D5E6F", s, "v", 1, &ack);
  CHECK(na > 0);
  CHECK(strstr(buf, "\"ack\":{\"mapValue\":{\"fields\":{\"id\":{\"stringValue\":\"c1abc2def3\"}") != nullptr);
  CHECK(strstr(buf, "\"ok\":{\"booleanValue\":true}") != nullptr);
  CHECK(strstr(buf, "\"ip\",\"ack\"]") != nullptr);
  { int b2 = 0, q2 = 0; for (const char *p = buf; *p; ++p) { b2 += (*p == '{') - (*p == '}'); q2 += (*p == '[') - (*p == ']'); } CHECK(b2 == 0 && q2 == 0); }
  // ไม่มี ack = ไม่มีฟิลด์ ack
  CHECK(buildCommitBody(buf, sizeof(buf), "ok-42fab", "sf-1A2B3C4D5E6F", s, "v", 1) > 0);
  CHECK(strstr(buf, "\"ack\"") == nullptr);
  // ext (ระดับน้ำ/แรงดัน/แสง) ใส่เมื่อขอเท่านั้น
  CHECK(strstr(buf, "\"ext\"") == nullptr);
  s.water = 12.0f; s.volts = 12.34f;
  CHECK(buildCommitBody(buf, sizeof(buf), "ok-42fab", "sf-1A2B3C4D5E6F", s, "v", 1, &ack, true) > 0);
  CHECK(strstr(buf, "\"ext\":{\"mapValue\":{\"fields\":{\"water\":{\"doubleValue\":12.0}") != nullptr);
  CHECK(strstr(buf, "\"lux\":{\"nullValue\":null}}}}") != nullptr);
  CHECK(strstr(buf, "\"ip\",\"ext\",\"ack\"]") != nullptr);
  { int b3 = 0; for (const char *p = buf; *p; ++p) b3 += (*p == '{') - (*p == '}'); CHECK(b3 == 0); }
  // id ที่ไม่ปลอดภัยถูกปฏิเสธ
  snprintf(ack.id, sizeof(ack.id), "a\"b");
  CHECK(buildCommitBody(buf, sizeof(buf), "ok-42fab", "sf-1A2B3C4D5E6F", s, "v", 1, &ack) == 0);


  // ---- rpc path guard + batch split ----
  CHECK(rpcPathAllowed("/api/state"));
  CHECK(rpcPathAllowed("/api/v3/snapshot"));
  CHECK(rpcPathAllowed("/api/relay?x=1&y=2"));
  CHECK(rpcPathAllowed("/api/v3/ota/install"));
  CHECK(rpcPathAllowed("/api/v3/ota/status"));
  CHECK(!rpcPathAllowed("/api/v3/ota"));
  CHECK(!rpcPathAllowed("/api/v3/ota/installx"));
  CHECK(!rpcPathAllowed("/api/v3/ota?x=1"));
  CHECK(!rpcPathAllowed("/api/v3/cloud/config"));
  CHECK(!rpcPathAllowed("/api/wifi/connect"));
  CHECK(!rpcPathAllowed("/api/v3/pair"));
  CHECK(!rpcPathAllowed("/api/../x"));
  CHECK(!rpcPathAllowed("/etc/passwd"));
  CHECK(!rpcPathAllowed("/api/a b"));
  CHECK(!rpcPathAllowed(""));
  {
    char out[RPC_BATCH_MAX][RPC_PATH_MAX + 1];
    CHECK(splitBatchPaths("/api/state,/api/v3/clock,/api/v3/snapshot", out, RPC_BATCH_MAX) == 3);
    CHECK(strcmp(out[0], "/api/state") == 0);
    CHECK(strcmp(out[2], "/api/v3/snapshot") == 0);
    CHECK(splitBatchPaths("/api/state", out, RPC_BATCH_MAX) == 1);
    CHECK(splitBatchPaths("/api/state,/api/wifi/scan", out, RPC_BATCH_MAX) == 0);
    CHECK(splitBatchPaths("/api/state,", out, RPC_BATCH_MAX) == 0);
    CHECK(splitBatchPaths("/api/a,/api/b,/api/c,/api/d,/api/e", out, RPC_BATCH_MAX) == 0);
    CHECK(splitBatchPaths("", out, RPC_BATCH_MAX) == 0);
  }
  printf("%s (%d failures)\n", fails ? "FAILED" : "PASS", fails);
  return fails ? 1 : 0;
}
