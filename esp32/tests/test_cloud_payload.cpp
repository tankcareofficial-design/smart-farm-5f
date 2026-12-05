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

  printf("%s (%d failures)\n", fails ? "FAILED" : "PASS", fails);
  return fails ? 1 : 0;
}
