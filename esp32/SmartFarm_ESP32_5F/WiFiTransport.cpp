#include "WiFiTransport.h"
#include "DataLogger.h"
#include "MistController.h"
#include "ExtraSensors.h"
#include "Security.h"
#include "SecurityLogic.h"
#include "BrainController.h"
#include "RelayEventLog.h"
#include "WeatherService.h"
#include "CloudReporter.h"
#include "Config.h"
#include "Protocol.h"
#include <ArduinoJson.h>
#include <math.h>
#include <Update.h>
#include "OtaOnline.h"
#include "RobustLogic.h"
#include <esp_task_wdt.h>
#include <memory>

void WiFiTransport::begin(const String &deviceId, RelayManager &relayManager,
                          StateManager &stateManager,
                          AutomationEngine &automationEngine,
                          Protocol &protocol, ClockService &clockService,
                          ScheduleAutomationEngine &scheduleAutomationEngine,
                          SystemHealthManager &systemHealthManager) {
  _deviceId = deviceId;
  _relayManager = &relayManager;
  _stateManager = &stateManager;
  _automationEngine = &automationEngine;
  _protocol = &protocol;
  _clockService = &clockService;
  _scheduleAutomationEngine = &scheduleAutomationEngine;
  _systemHealthManager = &systemHealthManager;

  String suffix = deviceId;
  const int dash = suffix.lastIndexOf('-');
  if (dash >= 0) suffix = suffix.substring(dash + 1);
  if (suffix.length() > 6) suffix = suffix.substring(suffix.length() - 6);
  _ssid = String(WIFI_AP_PREFIX) + suffix;

  _wifiPreferences.begin("sf-wifi", false);
  _emergencyLatched = _wifiPreferences.getBool("emergency", false);
  if (_emergencyLatched) {
    for (size_t channel = 0; channel < _relayManager->count(); ++channel) {
      _automationEngine->setManualRelay(channel, false, 0, *_protocol);
    }
  }
  WiFi.mode(WIFI_AP_STA);
  WiFi.setSleep(false);
  _apSetup = Security::apUsesSetupPassword();
  const bool apStarted = WiFi.softAP(_ssid.c_str(), _apSetup ? WIFI_AP_PASSWORD : Security::apPassword().c_str());
  delay(250);

  configureRoutes();
  static const char *kHeaders[] = {"X-OTA-Key", "X-SF-Key"};
  _server.collectHeaders(kHeaders, 2);
  _server.begin();
  restoreStationConnection();

  Serial.println();
  Serial.println("===== SMART FARM 5F R2 PROVISIONING =====");
  Serial.printf("AP start: %s\n", apStarted ? "SUCCESS" : "FAILED");
  Serial.printf("SSID: %s\n", _ssid.c_str());
  // ฉลากติดกล่อง: อ่านบรรทัดนี้จาก Serial ตอนผลิต (ต้องเสียบสายที่ตัวกล่องเท่านั้น)
  Serial.printf("Label: %s / %s (%s)\n", _ssid.c_str(), Security::apPassword().c_str(),
                Security::apLocked() ? "locked" : "not locked, setup password in use");
  Serial.printf("AP IP: %s\n", WiFi.softAPIP().toString().c_str());
  Serial.printf("Station: %s\n", WiFi.status() == WL_CONNECTED ? "CONNECTED" : "OFFLINE");
  Serial.println("=========================================");
}

bool WiFiTransport::authorized() {
  // ท่อ Firestore เรียกกล่องผ่านลูปแบ็ก (ผ่านการยืนยันตัวตนของ Firebase มาแล้ว)
  if (_server.client().remoteIP() == IPAddress(127, 0, 0, 1)) return true;
  String sent = _server.header("X-SF-Key");
  if (sent.isEmpty()) sent = _server.header("X-OTA-Key");
  const String &k = Security::key();
  return seclogic::constTimeEquals(sent.c_str(), sent.length(), k.c_str(), k.length());
}

bool WiFiTransport::guard() {
  if (authorized()) return true;
  sendError(401, "unauthorized", "Not paired. Press the BOOT button once on the box, then try again.");
  return false;
}

void WiFiTransport::handlePair() {
  if (!authorized() && !Security::pairWindowOpen() && !Security::neverPaired()) {
    sendError(403, "pair_required", "Press the BOOT button once on the box, then try again within 2 minutes.");
    return;
  }
  Security::markPaired();
  JsonDocument response;
  response["ok"] = true;
  response["deviceId"] = _deviceId;
  response["key"] = Security::key();
  sendJson(200, response);
}

void WiFiTransport::configureRoutes() {
  _server.on("/", HTTP_GET, [this]() {
    addCorsHeaders();
    _server.send(200, "text/plain; charset=utf-8",
                 "Smart Farm+ ESP32 HTTP API\n"
                 "GET /api/device\nGET /api/state\nGET /api/relays\n"
                 "GET /api/wifi/scan\nPOST /api/wifi/connect\n"
                 "POST /api/relay\nPOST /api/emergency-stop\n"
                 "POST /api/emergency-release\n");
  });

  _server.on("/api/device", HTTP_GET, [this]() { handleDeviceInfo(); });
  _server.on("/api/state", HTTP_GET, [this]() { handleState(); });
  _server.on("/api/relays", HTTP_GET, [this]() { handleRelays(); });
  _server.on("/api/wifi/scan", HTTP_GET, [this]() { handleWifiScan(); });
  _server.on("/api/wifi/connect", HTTP_POST, [this]() { if (!guard()) return; handleWifiConnect(); });
  _server.on("/api/relay", HTTP_POST, [this]() { if (!guard()) return; handleSetRelay(); });
  _server.on("/api/emergency-stop", HTTP_POST,
             [this]() { handleEmergencyStop(); });
  _server.on("/api/emergency-release", HTTP_POST,
             [this]() { if (!guard()) return; handleEmergencyRelease(); });
  _server.on("/api/v3/pair", HTTP_POST, [this]() { handlePair(); });
  _server.on("/api/v2/clock", HTTP_GET, [this]() { handleClock(); });
  _server.on("/api/v2/clock/sync", HTTP_POST, [this]() { if (!guard()) return; handleClockSync(); });
  _server.on("/api/v3/clock", HTTP_GET, [this]() { handleClock(); });
  _server.on("/api/v3/clock/sync", HTTP_POST, [this]() { if (!guard()) return; handleClockSync(); });
  _server.on("/api/v2/automations", HTTP_GET, [this]() { handleAutomations(); });
  _server.on("/api/v2/automations", HTTP_POST, [this]() { if (!guard()) return; handleAutomationSave(); });
  _server.on("/api/v2/automations/delete", HTTP_POST, [this]() { if (!guard()) return; handleAutomationDelete(); });
  _server.on("/api/v2/automations/test", HTTP_POST, [this]() { if (!guard()) return; handleAutomationTest(); });
  _server.on("/api/v3/snapshot", HTTP_GET, [this]() { handleSnapshot(); });
  _server.on("/api/v3/devices/config", HTTP_POST, [this]() { if (!guard()) return; handleAutomationSave(); });
  _server.on("/api/v3/devices/request", HTTP_POST, [this]() { if (!guard()) return; handleDeviceRequest(); });
  _server.on("/api/v3/devices/evaluate", HTTP_POST, [this]() { if (!guard()) return; handleDeviceEvaluate(); });
  _server.on("/api/v3/devices/delete", HTTP_POST, [this]() { if (!guard()) return; handleDeviceDelete(); });
  _server.on("/api/v3/runtime", HTTP_GET, [this]() { handleRuntime(); });
  _server.on("/api/v3/ap", HTTP_POST, [this]() { if (!guard()) return; handleAp(); });
  _server.on("/api/v3/display", HTTP_GET, [this]() { handleDisplay(); });
  _server.on("/api/v3/history", HTTP_GET, [this]() { handleHistory(); });
  _server.on("/api/v3/log/info", HTTP_GET, [this]() { handleLogInfo(); });
  _server.on("/api/v3/log/chunk", HTTP_GET, [this]() { handleLogChunk(); });
  _server.on("/api/v3/log/clear", HTTP_POST, [this]() { if (!guard()) return; handleLogClear(); });
  _server.on("/api/v3/ai", HTTP_GET, [this]() { handleAi(0); });
  _server.on("/api/v3/ai/plot", HTTP_POST, [this]() { if (!guard()) return; handleAi(1); });
  _server.on("/api/v3/events", HTTP_GET, [this]() { handleAi(2); });
  _server.on("/api/v3/channels", HTTP_POST, [this]() { if (!guard()) return; handleAi(3); });
  _server.on("/api/v3/weather", HTTP_POST, [this]() { if (!guard()) return; handleAi(4); });
  _server.on("/api/v3/sensors", HTTP_GET, [this]() { handleSensors(false); });
  _server.on("/api/v3/sensors/cal", HTTP_POST, [this]() { if (!guard()) return; handleSensors(true); });
  _server.on("/api/v3/mist", HTTP_GET, [this]() { handleMist(false); });
  _server.on("/api/v3/mist", HTTP_POST, [this]() { if (!guard()) return; handleMist(true); });
  _server.on("/api/v3/ota/status", HTTP_GET, [this]() { handleOtaStatus(); });
  _server.on("/api/v3/ota/check", HTTP_POST, [this]() { handleOtaCheck(); });
  _server.on("/api/v3/ota/install", HTTP_POST, [this]() { if (!guard()) return; handleOtaInstall(); });
  _server.on("/api/v3/cloud/status", HTTP_GET, [this]() { handleCloudStatus(); });
  _server.on("/api/v3/cloud/config", HTTP_POST, [this]() { if (!guard()) return; handleCloudConfig(); });
  _server.on("/api/v3/cloud/clear", HTTP_POST, [this]() { if (!guard()) return; handleCloudClear(); });
  _server.on("/api/v3/ota", HTTP_POST, [this]() { handleOtaFinish(); },
             [this]() { handleOtaUpload(); });

  _server.onNotFound([this]() {
    if (_server.method() == HTTP_OPTIONS) {
      addCorsHeaders();
      _server.send(204, "text/plain", "");
      return;
    }
    sendError(404, "not_found", "API endpoint not found.");
  });
}

void WiFiTransport::poll() {
  updateAccessPoint();
  _server.handleClient();
  maintainStationConnection();
}

void WiFiTransport::restoreStationConnection() {
  const String ssid = _wifiPreferences.getString("ssid", "");
  const String password = _wifiPreferences.getString("password", "");
  if (ssid.isEmpty()) return;
  // จำชื่อไว้เสมอ: ไฟดับทั้งบ้านเราเตอร์มักติดช้ากว่ากล่อง ต้องลองต่อใหม่ไปเรื่อยๆ จนกว่าจะได้
  _stationSsid = ssid;
  WiFi.setAutoReconnect(true);
  WiFi.begin(ssid.c_str(), password.c_str());
  _lastStationRetryMs = millis();
}

bool WiFiTransport::connectStation(const String &ssid, const String &password,
                                   uint32_t timeoutMs) {
  WiFi.disconnect(false, false);
  delay(100);
  WiFi.begin(ssid.c_str(), password.c_str());
  const uint32_t startedAt = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - startedAt < timeoutMs) {
    esp_task_wdt_reset();
    delay(100);  // ไม่เรียก handleClient ซ้อนในคำขอเดิม
  }
  if (WiFi.status() == WL_CONNECTED) {
    _stationSsid = ssid;
    Serial.printf("STA connected: %s IP=%s\n", ssid.c_str(),
                  WiFi.localIP().toString().c_str());
    return true;
  }
  Serial.printf("STA connection failed: %s status=%d\n", ssid.c_str(),
                static_cast<int>(WiFi.status()));
  // ESP-IDF refuses esp_wifi_scan_start() while STA is still in CONNECTING
  // state. Abort the failed attempt without erasing credentials so a later
  // provisioning scan can start while SoftAP remains available.
  WiFi.disconnect(false, false);
  delay(100);
  return false;
}

void WiFiTransport::maintainStationConnection() {
  if (WiFi.status() == WL_CONNECTED) {
    if (!_stationWasUp) Serial.printf("STA connected: IP=%s\n", WiFi.localIP().toString().c_str());
    _stationWasUp = true;
    _stationAttempts = 0;
    return;
  }
  _stationWasUp = false;
  if (_stationSsid.isEmpty() || WiFi.scanComplete() == WIFI_SCAN_RUNNING) return;
  const uint32_t now = millis();
  if (!robust::elapsed(_lastStationRetryMs, now,
                       robust::wifiRetryMs(_stationAttempts, WiFi.softAPgetStationNum() > 0))) return;
  _lastStationRetryMs = now;
  if (_stationAttempts < 255) _stationAttempts++;
  // ไม่รอผลที่นี่ (เดิมหยุดทั้งกล่อง 5 วินาทีทุกครั้งที่เน็ตหลุด)
  const String password = _wifiPreferences.getString("password", "");
  WiFi.disconnect(false, false);
  WiFi.begin(_stationSsid.c_str(), password.c_str());
}

void WiFiTransport::handleDeviceInfo() {
  JsonDocument response;
  response["ok"] = true;
  response["deviceId"] = _deviceId;
  response["displayName"] = "กล่องควบคุมฟาร์ม";
  response["firmwareVersion"] = FW_VERSION;
  response["storageSchemaVersion"] = STORAGE_SCHEMA_VERSION;
  response["controllerId"] = _deviceId;
  response["protocolVersion"] = PROTOCOL_VERSION;
  response["apiVersion"] = API_VERSION;
  response["hardwareProfile"] = HARDWARE_PROFILE;
  response["accessorySchemaVersion"] = ACCESSORY_SCHEMA_VERSION;
  response["mode"] = "access_point_and_station";
  response["provisioningConfigured"] = !_stationSsid.isEmpty();
  response["provisioningState"] = WiFi.status() == WL_CONNECTED ? "station_connected" : (_stationSsid.isEmpty() ? "not_configured" : "reconnecting");
  response["ssid"] = _ssid;
  response["ip"] = WiFi.softAPIP().toString();
  response["relayCount"] = _relayManager->count();
  response["wifiClientCount"] = WiFi.softAPgetStationNum();
  response["stationConnected"] = WiFi.status() == WL_CONNECTED;
  response["stationSsid"] = WiFi.status() == WL_CONNECTED ? WiFi.SSID() : _stationSsid;
  response["stationIp"] = WiFi.status() == WL_CONNECTED ? WiFi.localIP().toString() : "";
  response["emergencyLatched"] = _emergencyLatched;
  response["uptimeMs"] = millis();
  response["freeHeap"] = ESP.getFreeHeap();
  response["rssi"] = WiFi.status() == WL_CONNECTED ? WiFi.RSSI() : 0;
  JsonArray accessories = response["accessories"].to<JsonArray>();
  writeAccessoryManifest(accessories);
  sendJson(200, response);
}

void WiFiTransport::handleState() {
  JsonDocument response;
  response["ok"] = true;
  response["deviceId"] = _deviceId;
  response["displayName"] = "กล่องควบคุมฟาร์ม";
  response["firmwareVersion"] = FW_VERSION;
  response["protocolVersion"] = PROTOCOL_VERSION;
  response["apiVersion"] = API_VERSION;
  response["hardwareProfile"] = HARDWARE_PROFILE;
  response["accessorySchemaVersion"] = ACCESSORY_SCHEMA_VERSION;
  response["uptimeMs"] = millis();
  response["wifiClientCount"] = WiFi.softAPgetStationNum();
  response["freeHeap"] = ESP.getFreeHeap();
  response["rssi"] = WiFi.status() == WL_CONNECTED ? WiFi.RSSI() : 0;
  response["stationConnected"] = WiFi.status() == WL_CONNECTED;
  response["stationSsid"] = WiFi.status() == WL_CONNECTED ? WiFi.SSID() : _stationSsid;
  response["stationIp"] = WiFi.status() == WL_CONNECTED ? WiFi.localIP().toString() : "";
  response["emergencyLatched"] = _emergencyLatched;

  JsonObject metrics = response["metrics"].to<JsonObject>();
  if (!isnan(_stateManager->soilMoisture())) {
    metrics["soilMoisture"] = serialized(String(_stateManager->soilMoisture(), 2));
  } else {
    metrics["soilMoisture"] = nullptr;
  }
  metrics["soilProbe"] = ExtraSensors::soilProbeOpen() ? "open" : "ok";
  if (!isnan(_stateManager->temperature())) {
    metrics["temperature"] = serialized(String(_stateManager->temperature(), 2));
  } else {
    metrics["temperature"] = nullptr;
  }
  if (_stateManager->hasHumidity() && !isnan(_stateManager->humidity())) {
    metrics["humidity"] = serialized(String(_stateManager->humidity(), 2));
  } else {
    metrics["humidity"] = nullptr;
  }
  if (!isnan(_stateManager->waterLevel())) {
    metrics["waterLevel"] = serialized(String(_stateManager->waterLevel(), 1));
  } else {
    metrics["waterLevel"] = nullptr;
  }
  if (!isnan(ExtraSensors::lux())) {
    metrics["lux"] = serialized(String(ExtraSensors::lux(), 0));
  } else {
    metrics["lux"] = nullptr;
  }
  if (!isnan(ExtraSensors::busVolts())) {
    metrics["busVolts"] = serialized(String(ExtraSensors::busVolts(), 2));
  } else {
    metrics["busVolts"] = nullptr;
  }

  JsonArray accessories = response["accessories"].to<JsonArray>();
  writeAccessoryManifest(accessories);

  JsonArray relays = response["relays"].to<JsonArray>();
  _relayManager->writeJson(relays);
  JsonArray overrides = response["manualOverrides"].to<JsonArray>();
  _automationEngine->writeOverridesJson(overrides);
  for (size_t i = 0; i < relays.size(); ++i) {
    if (i < overrides.size()) relays[i]["overrideActive"] = overrides[i]["active"] | false;
  }
  sendJson(200, response);
}

void WiFiTransport::appendAccessory(
    JsonArray array, const char *deviceId, const char *deviceType,
    const char *portId, const char *role, const char *displayName,
    const char *connectionType, const char *status,
    const char *capabilityA, const char *labelA, const char *unitA,
    const char *capabilityB, const char *labelB, const char *unitB) const {
  JsonObject item = array.add<JsonObject>();
  item["deviceId"] = deviceId;
  item["deviceType"] = deviceType;
  item["portId"] = portId;
  item["role"] = role;
  item["displayName"] = displayName;
  item["connectionType"] = connectionType;
  item["status"] = status;
  item["lastSeenMs"] = strcmp(status, "connected") == 0 ? millis() : 0;
  JsonArray capabilities = item["capabilities"].to<JsonArray>();
  JsonObject first = capabilities.add<JsonObject>();
  first["key"] = capabilityA;
  first["label"] = labelA;
  first["unit"] = unitA;
  if (capabilityB != nullptr) {
    JsonObject second = capabilities.add<JsonObject>();
    second["key"] = capabilityB;
    second["label"] = labelB;
    second["unit"] = unitB;
  }
}

void WiFiTransport::writeAccessoryManifest(JsonArray array) const {
  const bool airLive = !isnan(_stateManager->temperature()) ||
                       (_stateManager->hasHumidity() && !isnan(_stateManager->humidity()));
  appendAccessory(array, "air-sht31", "sht31", "air", "ambient",
                  "อุณหภูมิและความชื้น", "i2c",
                  airLive ? "connected" : "not_installed",
                  "temperature", "อุณหภูมิ", "°C",
                  "humidity", "ความชื้นอากาศ", "%");

  const bool soilLive = !isnan(_stateManager->soilMoisture());
  appendAccessory(array, "soil-adc", "capacitive_soil", "soil", "soil",
                  "ความชื้นดิน", "analog",
                  soilLive ? "connected" : "not_installed",
                  "soilMoisture", "ความชื้นดิน", "%");

  appendAccessory(array, "power-battery", "ina226", "power_1", "battery",
                  "แบตเตอรี่", "i2c", "not_installed", "voltage", "แรงดัน", "V",
                  "current", "กระแส", "A");
  appendAccessory(array, "power-solar", "ina226", "power_2", "solar",
                  "แผงโซลาร์", "i2c", "not_installed", "voltage", "แรงดัน", "V",
                  "current", "กระแส", "A");
}

void WiFiTransport::handleRelays() {
  JsonDocument response;
  response["ok"] = true;
  response["deviceId"] = _deviceId;
  response["relayCount"] = _relayManager->count();
  response["emergencyLatched"] = _emergencyLatched;
  JsonArray relays = response["relays"].to<JsonArray>();
  _relayManager->writeJson(relays);
  JsonArray overrides = response["manualOverrides"].to<JsonArray>();
  _automationEngine->writeOverridesJson(overrides);
  for (size_t i = 0; i < relays.size(); ++i) {
    if (i < overrides.size()) relays[i]["overrideActive"] = overrides[i]["active"] | false;
  }
  sendJson(200, response);
}

void WiFiTransport::handleSetRelay() {
  if (!_server.hasArg("plain")) {
    sendError(400, "missing_body", "JSON request body is required.");
    return;
  }
  JsonDocument request;
  const DeserializationError error = deserializeJson(request, _server.arg("plain"));
  if (error) {
    sendError(400, "invalid_json", error.c_str());
    return;
  }
  if (!request["channel"].is<int>() || !request["on"].is<bool>()) {
    sendError(400, "invalid_relay_command", "channel and boolean on are required.");
    return;
  }
  const int channel = request["channel"].as<int>();
  const bool on = request["on"].as<bool>();
  if (_emergencyLatched && on) {
    sendError(423, "emergency_latched",
              "Emergency stop is active. Release it before turning outputs on.");
    return;
  }
  const uint32_t overrideSeconds = request["overrideSeconds"] | DEFAULT_MANUAL_OVERRIDE_SECONDS;
  if (channel < 0 || static_cast<size_t>(channel) >= _relayManager->count()) {
    sendError(400, "invalid_relay_channel", "Relay channel is out of range.");
    return;
  }
  if (on && _relayManager->blocked(static_cast<size_t>(channel))) {
    sendError(409, "water_low", "Tank is low (water_low). Refill it before running the pump.");
    return;
  }
  if (!_automationEngine->setManualRelay(static_cast<size_t>(channel), on,
                                          overrideSeconds, *_protocol)) {
    sendError(500, "relay_command_failed", "Unable to change relay state.");
    return;
  }
  JsonDocument response;
  response["ok"] = true;
  response["channel"] = channel;
  response["on"] = _relayManager->get(static_cast<size_t>(channel));
  response["overrideSeconds"] = overrideSeconds;
  response["overrideActive"] = true;
  response["emergencyLatched"] = _emergencyLatched;
  sendJson(200, response);
}

void WiFiTransport::handleEmergencyStop() {
  bool ok = true;
  for (size_t channel = 0; channel < _relayManager->count(); ++channel) {
    // overrideSeconds=0 means no expiry. Automation cannot reopen the relay.
    ok = _automationEngine->setManualRelay(channel, false, 0, *_protocol) && ok;
  }
  if (!ok) {
    sendError(500, "emergency_stop_failed", "Unable to turn off every relay.");
    return;
  }
  _emergencyLatched = true;
  _wifiPreferences.putBool("emergency", true);
  JsonDocument response;
  response["ok"] = true;
  response["emergencyLatched"] = true;
  response["relayCount"] = _relayManager->count();
  sendJson(200, response);
}

void WiFiTransport::handleEmergencyRelease() {
  bool ok = true;
  for (size_t channel = 0; channel < _relayManager->count(); ++channel) {
    ok = _automationEngine->clearManualOverride(channel, *_protocol) && ok;
  }
  if (!ok) {
    sendError(500, "emergency_release_failed", "Unable to clear every override.");
    return;
  }
  _emergencyLatched = false;
  _wifiPreferences.putBool("emergency", false);
  JsonDocument response;
  response["ok"] = true;
  response["emergencyLatched"] = false;
  sendJson(200, response);
}

void WiFiTransport::handleWifiScan() {
  int16_t scanStatus = WiFi.scanComplete();

  // No scan is active/result-ready yet. Start an asynchronous scan so the
  // SoftAP HTTP server can continue servicing clients while the radio scans.
  if (scanStatus == WIFI_SCAN_FAILED) {
    scanStatus = WiFi.scanNetworks(true, true);

    // ESP-IDF returns ESP_ERR_WIFI_STATE when a scan is requested while STA
    // is still connecting. Arduino maps that to WIFI_SCAN_FAILED. If there is
    // no established STA connection, abort any stale/pending connection once
    // and retry the async scan without dropping the SoftAP.
    if (scanStatus == WIFI_SCAN_FAILED && WiFi.status() != WL_CONNECTED) {
      WiFi.disconnect(false, false);
      delay(100);
      scanStatus = WiFi.scanNetworks(true, true);
    }

    if (scanStatus == WIFI_SCAN_FAILED) {
      sendError(503, "wifi_scan_failed", "Unable to start Wi-Fi scan.");
      return;
    }
  }

  JsonDocument response;
  response["ok"] = true;

  if (scanStatus == WIFI_SCAN_RUNNING) {
    response["scanning"] = true;
    response["scanState"] = "scanning";
    response["networks"].to<JsonArray>();
    sendJson(200, response);
    return;
  }

  if (scanStatus < 0) {
    sendError(503, "wifi_scan_failed", "Wi-Fi scan failed.");
    return;
  }

  response["scanning"] = false;
  response["scanState"] = "complete";
  response["count"] = scanStatus;
  JsonArray networks = response["networks"].to<JsonArray>();
  for (int i = 0; i < scanStatus; ++i) {
    JsonObject item = networks.add<JsonObject>();
    item["ssid"] = WiFi.SSID(i);
    item["rssi"] = WiFi.RSSI(i);
    item["secure"] = WiFi.encryptionType(i) != WIFI_AUTH_OPEN;
    item["channel"] = WiFi.channel(i);
  }
  WiFi.scanDelete();
  sendJson(200, response);
}

void WiFiTransport::handleWifiConnect() {
  if (!_server.hasArg("plain")) {
    sendError(400, "missing_body", "JSON request body is required.");
    return;
  }
  JsonDocument request;
  const DeserializationError error = deserializeJson(request, _server.arg("plain"));
  if (error) {
    sendError(400, "invalid_json", error.c_str());
    return;
  }
  const String ssid = request["ssid"] | "";
  const String password = request["password"] | "";
  if (ssid.isEmpty()) {
    sendError(400, "missing_ssid", "Wi-Fi SSID is required.");
    return;
  }

  const bool connected = connectStation(ssid, password, WIFI_CONNECT_TIMEOUT_MS);
  if (!connected) {
    JsonDocument response;
    response["ok"] = false;
    response["connected"] = false;
    response["message"] = "Incorrect password, weak signal, or network unavailable.";
    sendJson(200, response);
    return;
  }

  _stationSsid = ssid;
  _wifiPreferences.putString("ssid", ssid);
  _wifiPreferences.putString("password", password);
  JsonDocument response;
  response["ok"] = true;
  response["connected"] = true;
  response["ssid"] = ssid;
  response["ip"] = WiFi.localIP().toString();
  response["stationIp"] = WiFi.localIP().toString();
  response["stationSsid"] = ssid;
  response["provisioningConfigured"] = true;
  response["apStillAvailable"] = true;
  sendJson(200, response);
}


void WiFiTransport::handleClock() {
  _clockService->update();
  const ClockSnapshot clock = _clockService->snapshot();
  JsonDocument response;
  response["ok"] = true;
  JsonObject item = response["clock"].to<JsonObject>();
  item["schemaVersion"] = CLOCK_SCHEMA_VERSION;
  item["available"] = clock.available;
  item["valid"] = clock.valid;
  item["source"] = clock.fromNtp ? "ntp" : clock.available ? "ds3231" : "none";
  item["quality"] = clock.quality;
  item["lostPower"] = clock.lostPower;
  item["synchronized"] = clock.synchronized;
  item["utcOffsetMinutes"] = 420;
  if (isnan(clock.chipTemperatureC)) {
    item["chipTemperatureC"] = nullptr;
  } else {
    item["chipTemperatureC"] = roundf(clock.chipTemperatureC * 100.0f) / 100.0f;
  }
  item["readFailures"] = clock.readFailures;
  item["errorCode"] = clock.errorCode;
  item["i2cAddress"] = DS3231_ADDRESS;
  item["sdaPin"] = I2C_SDA_PIN;
  item["sclPin"] = I2C_SCL_PIN;
  item["year"] = clock.year; item["month"] = clock.month; item["day"] = clock.day;
  item["dayOfWeek"] = clock.dayOfWeek; item["hour"] = clock.hour;
  item["minute"] = clock.minute; item["second"] = clock.second;
  char iso[24];
  if (_clockService->rawDateTimeIso(iso, sizeof(iso))) item["dateTimeLocal"] = iso;
  else item["dateTimeLocal"] = nullptr;
  sendJson(200, response);
}

void WiFiTransport::handleClockSync() {
  if (!_server.hasArg("plain")) { sendError(400, "missing_body", "JSON body required."); return; }
  JsonDocument request;
  if (deserializeJson(request, _server.arg("plain"))) { sendError(400, "invalid_json", "Invalid JSON."); return; }
  // The Flutter app may send the phone's local time. Empty body intentionally only refreshes status.
  if (request["year"].is<int>()) {
    const bool ok = _clockService->setLocalTime(
      request["year"], request["month"], request["day"], request["dayOfWeek"],
      request["hour"], request["minute"], request["second"] | 0);
    if (!ok) { sendError(400, "clock_sync_failed", "RTC rejected date/time."); return; }
  }
  handleClock();
}

void WiFiTransport::handleAutomations() {
  JsonDocument response;
  response["ok"] = true;
  response["schemaVersion"] = AUTOMATION_SCHEMA_VERSION;
  response["clockReady"] = _clockService->snapshot().valid;
  response["emergencyLatched"] = _emergencyLatched;
  JsonArray rules = response["rules"].to<JsonArray>();
  _scheduleAutomationEngine->writeJson(rules);
  sendJson(200, response);
}

void WiFiTransport::handleAutomationSave() {
  if (!_server.hasArg("plain")) { sendError(400, "missing_body", "JSON body required."); return; }
  const String rawBody = _server.arg("plain");
  JsonDocument request;
  DeserializationError parseError = deserializeJson(request, rawBody);
  if (parseError) {
    Serial.printf("[API] POST /api/v2/automations invalid_json: %s\n", parseError.c_str());
    sendError(400, "invalid_json", parseError.c_str());
    return;
  }
  String error;
  if (!_scheduleAutomationEngine->upsertFromJson(request.as<JsonObjectConst>(), error)) {
    Serial.printf("[API] POST /api/v2/automations rejected: %s body=%s\n", error.c_str(), rawBody.c_str());
    sendError(400, error.c_str(), String("Automation rule validation failed: ") + error);
    return;
  }
  Serial.printf("[API] automation saved id=%s\n", String(request["id"] | "").c_str());
  handleAutomations();
}

void WiFiTransport::handleAutomationDelete() {
  if (!_server.hasArg("plain")) { sendError(400, "missing_body", "JSON body required."); return; }
  JsonDocument request;
  if (deserializeJson(request, _server.arg("plain"))) { sendError(400, "invalid_json", "Invalid JSON."); return; }
  String id = request["id"] | "";
  if (id.isEmpty() || !_scheduleAutomationEngine->remove(id)) { sendError(404, "rule_not_found", "Automation rule not found."); return; }
  handleAutomations();
}

void WiFiTransport::handleAutomationTest() {
  if (!_server.hasArg("plain")) { sendError(400, "missing_body", "JSON body required."); return; }
  JsonDocument request;
  if (deserializeJson(request, _server.arg("plain"))) { sendError(400, "invalid_json", "Invalid JSON."); return; }
  String id = request["id"] | ""; String error;
  if (!_scheduleAutomationEngine->test(id, _emergencyLatched, error)) { sendError(409, error.c_str(), "Automation test blocked."); return; }
  JsonDocument response; response["ok"] = true; response["id"] = id; response["result"] = "started"; sendJson(200, response);
}


void WiFiTransport::handleSnapshot() {
  _clockService->update();
  JsonDocument response;
  response["ok"] = true;
  response["schemaVersion"] = SNAPSHOT_SCHEMA_VERSION;
  response["controllerId"] = _deviceId;
  response["firmwareVersion"] = FW_VERSION;
  response["storageSchemaVersion"] = STORAGE_SCHEMA_VERSION;
  response["apiVersion"] = API_VERSION;
  response["revision"] = _scheduleAutomationEngine->revision();
  response["generatedAtMs"] = millis();
  response["deviceId"] = _deviceId;
  response["firmwareVersion"] = FW_VERSION;
  response["emergencyLatched"] = _emergencyLatched;
  response["sourceOfTruth"] = "esp32";
  response["runtimeModel"] = "intent_decision_execution";
  JsonObject health = response["health"].to<JsonObject>();
  if (_systemHealthManager != nullptr) _systemHealthManager->writeJson(health);
  JsonObject capabilities = response["capabilities"].to<JsonObject>();
  capabilities["intentCommands"] = true;
  capabilities["deviceRuntime"] = true;
  capabilities["offlineAutomation"] = true;
  capabilities["futureCydClient"] = true;
  capabilities["deviceCentricConfiguration"] = true;
  capabilities["embeddedScheduleAndConditions"] = true;
  JsonObject clock = response["clock"].to<JsonObject>();
  const ClockSnapshot cs = _clockService->snapshot();
  clock["available"] = cs.available; clock["valid"] = cs.valid; clock["source"] = cs.fromNtp ? "ntp" : cs.available ? "ds3231" : "none";
  clock["quality"] = cs.quality; clock["lostPower"] = cs.lostPower; clock["errorCode"] = cs.errorCode;
  char iso[24]; if (_clockService->rawDateTimeIso(iso, sizeof(iso))) clock["dateTimeLocal"] = iso; else clock["dateTimeLocal"] = nullptr;
  JsonObject metrics = response["metrics"].to<JsonObject>();
  if (isnan(_stateManager->soilMoisture())) metrics["soilMoisture"] = nullptr; else metrics["soilMoisture"] = _stateManager->soilMoisture();
  metrics["soilProbe"] = ExtraSensors::soilProbeOpen() ? "open" : "ok";
  if (isnan(_stateManager->temperature())) metrics["temperature"] = nullptr; else metrics["temperature"] = _stateManager->temperature();
  if (!_stateManager->hasHumidity() || isnan(_stateManager->humidity())) metrics["humidity"] = nullptr; else metrics["humidity"] = _stateManager->humidity();
  health["storageOk"] = _scheduleAutomationEngine->storageOk();
  JsonArray relays = response["relays"].to<JsonArray>(); _relayManager->writeJson(relays);
  JsonArray rules = response["rules"].to<JsonArray>(); _scheduleAutomationEngine->writeJson(rules);
  JsonArray runtime = response["runtime"].to<JsonArray>(); _scheduleAutomationEngine->writeRuntimeJson(runtime);
  JsonArray events = response["events"].to<JsonArray>(); _protocol->writeEventLogs(events);
  sendJson(200, response);
}

void WiFiTransport::handleDeviceRequest() {
  if (!_server.hasArg("plain")) { sendError(400, "missing_body", "JSON body required."); return; }
  JsonDocument request; if (deserializeJson(request, _server.arg("plain"))) { sendError(400, "invalid_json", "Invalid JSON."); return; }
  const String deviceId = request["deviceId"] | ""; const bool on = request["desiredState"].as<String>() == "on";
  const bool force = request["force"] | false; const uint32_t seconds = request["overrideSeconds"] | DEFAULT_MANUAL_OVERRIDE_SECONDS;
  if (deviceId.isEmpty()) { sendError(400, "missing_device_id", "deviceId is required."); return; }
  DecisionResult result; if (!_scheduleAutomationEngine->requestDevice(deviceId, on, force, seconds, _emergencyLatched, result)) { sendError(404, result.primaryReason.c_str(), "Device request failed."); return; }
  JsonDocument response; response["ok"] = true; response["accepted"] = true; response["deviceId"] = deviceId; response["allowed"] = result.allowed;
  response["runtimeState"] = result.state == DeviceRuntimeState::RUNNING ? "running" : result.state == DeviceRuntimeState::OVERRIDE ? "override" : result.state == DeviceRuntimeState::BLOCKED ? "blocked" : result.state == DeviceRuntimeState::OFF ? "off" : "waiting";
  response["reason"] = result.primaryReason; JsonArray reasons = response["reasons"].to<JsonArray>(); for (uint8_t i=0;i<result.reasonCount;i++) reasons.add(result.reasons[i]);
  sendJson(200, response);
}

void WiFiTransport::handleDeviceEvaluate() {
  if (!_server.hasArg("plain")) { sendError(400, "missing_body", "JSON body required."); return; }
  JsonDocument request; if (deserializeJson(request, _server.arg("plain"))) { sendError(400, "invalid_json", "Invalid JSON."); return; }
  const String deviceId = request["deviceId"] | ""; DecisionResult result;
  if (!_scheduleAutomationEngine->evaluateDevice(deviceId, _emergencyLatched, result)) { sendError(404, result.primaryReason.c_str(), "Device not found."); return; }
  JsonDocument response; response["ok"] = true; response["deviceId"] = deviceId; response["allowed"] = result.allowed; response["reason"] = result.primaryReason;
  JsonArray reasons = response["reasons"].to<JsonArray>(); for (uint8_t i=0;i<result.reasonCount;i++) reasons.add(result.reasons[i]); sendJson(200, response);
}

void WiFiTransport::handleDeviceDelete() {
  if (!_server.hasArg("plain")) { sendError(400, "missing_body", "JSON body required."); return; }
  JsonDocument request;
  if (deserializeJson(request, _server.arg("plain"))) { sendError(400, "invalid_json", "Invalid JSON."); return; }
  const String deviceId = request["deviceId"] | "";
  if (deviceId.isEmpty()) { sendError(400, "missing_device_id", "deviceId is required."); return; }

  const int index = _scheduleAutomationEngine->findDeviceIndex(deviceId);
  if (index < 0) { sendError(404, "device_not_found", "Device profile not found."); return; }
  const int channel = _scheduleAutomationEngine->relayChannelForDevice(deviceId);
  if (channel < 0 || channel >= static_cast<int>(RELAY_COUNT)) {
    sendError(409, "invalid_relay_channel", "Device relay channel is invalid.");
    return;
  }

  bool changed = false;
  if (!_relayManager->setTransient(static_cast<size_t>(channel), false, &changed)) {
    sendError(500, "device_delete_safe_off_failed", "Unable to force relay OFF.");
    return;
  }
  _relayManager->clearPersistedChannel(static_cast<size_t>(channel));
  if (!_scheduleAutomationEngine->removeDevice(deviceId)) {
    sendError(500, "device_delete_failed", "Unable to remove device profile.");
    return;
  }

  JsonDocument response;
  response["ok"] = true;
  response["deviceId"] = deviceId;
  response["relayChannel"] = channel;
  response["actualRelayState"] = "off";
  response["relayChanged"] = changed;
  sendJson(200, response);
}

void WiFiTransport::handleRuntime() {
  JsonDocument response;
  response["ok"] = true;
  response["schemaVersion"] = SNAPSHOT_SCHEMA_VERSION;
  response["controllerId"] = _deviceId;
  response["firmwareVersion"] = FW_VERSION;
  response["storageSchemaVersion"] = STORAGE_SCHEMA_VERSION;
  response["revision"] = _scheduleAutomationEngine->revision();
  response["generatedAtMs"] = millis();
  response["deviceId"] = _deviceId;
  response["sourceOfTruth"] = "esp32";
  JsonArray runtime = response["runtime"].to<JsonArray>();
  _scheduleAutomationEngine->writeRuntimeJson(runtime);
  JsonObject health = response["health"].to<JsonObject>();
  if (_systemHealthManager != nullptr) _systemHealthManager->writeJson(health);
  sendJson(200, response);
}

void WiFiTransport::addCorsHeaders() {
  _server.sendHeader("Access-Control-Allow-Origin", "*");
  _server.sendHeader("Access-Control-Allow-Methods", "GET,POST,OPTIONS");
  _server.sendHeader("Access-Control-Allow-Headers", "Content-Type,Accept");
  _server.sendHeader("Cache-Control", "no-store");
}

// ---- บันทึกข้อมูลฟาร์ม (สำหรับเทรน AI) ----
// ---- จอหน้าตู้ (CYD): ทุกอย่างที่หน้าจอใช้ในคำขอเดียว อ่านอย่างเดียว ----
static void putNum(JsonObject o, const char *key, float v, int digits) {
  if (!isnan(v)) o[key] = serialized(String(v, digits));  // ไม่มีเซ็นเซอร์ = ไม่ส่งช่องนั้น
}

void WiFiTransport::handleDisplay() {
  _clockService->update();
  JsonDocument response;
  response["ok"] = true;
  response["v"] = 1;
  response["id"] = _deviceId;
  response["fw"] = FW_BUILD;
  response["em"] = _emergencyLatched;
  // จอที่จับคู่แล้วเท่านั้นที่ได้รหัส Wi-Fi ประจำกล่องไปเก็บไว้ ก่อนกล่องเปลี่ยนรหัส
  if (Security::apLocked() && _server.header("X-SF-Key") == Security::key()) response["ap"] = Security::apPassword();
  response["t"] = _clockService->epochLocal();
  response["net"] = WiFi.status() == WL_CONNECTED;

  JsonObject s = response["s"].to<JsonObject>();
  putNum(s, "soil", _stateManager->soilMoisture(), 1);
  if (ExtraSensors::soilProbeOpen()) response["probe"] = "open";
  putNum(s, "temp", _stateManager->temperature(), 1);
  if (_stateManager->hasHumidity()) putNum(s, "hum", _stateManager->humidity(), 1);
  putNum(s, "water", ExtraSensors::waterPercent(), 1);
  putNum(s, "lux", ExtraSensors::lux(), 0);
  putNum(s, "volt", ExtraSensors::busVolts(), 2);

  JsonDocument overrideDoc;
  JsonArray overrides = overrideDoc.to<JsonArray>();
  _automationEngine->writeOverridesJson(overrides);
  JsonArray channels = response["ch"].to<JsonArray>();
  for (size_t i = 0; i < RELAY_COUNT; ++i) {
    JsonObject o = channels.add<JsonObject>();
    const bool on = _relayManager->get(i);
    o["on"] = on;
    if ((overrides[i]["active"] | false) && (overrides[i]["forcedOn"] | false) == on) {
      o["hand"] = true;  // คนสั่ง
      const uint32_t left = overrides[i]["remainingSeconds"] | 0U;
      if (on && left > 0) o["left"] = left;
    }
  }
  _scheduleAutomationEngine->fillDisplayJson(channels);
  const int mist = MistController::configuredChannel();
  const uint32_t ai = BrainController::configuredMask();
  for (size_t i = 0; i < RELAY_COUNT; ++i) {
    JsonObject o = channels[i];
    if (_relayManager->blocked(i)) o["w"] = "water_low";
    if (static_cast<int>(i) == mist) {
      if (o["n"].isNull()) o["n"] = "พ่นหมอก";
      o["ty"] = "fogger";
      o["m"] = "mist";
    } else if (ai & (1UL << i)) {
      if (o["n"].isNull()) { o["n"] = "ปั๊มรดน้ำ"; o["ty"] = "pump"; }
      o["m"] = "ai";
    }
  }

  const WeatherService::Today day = WeatherService::today();
  if (day.ok) {
    JsonObject wx = response["wx"].to<JsonObject>();
    putNum(wx, "now", day.now, 1);
    wx["code"] = day.code;
    wx["rain"] = WeatherService::rainProb3h();
    JsonArray parts = wx["p"].to<JsonArray>();  // [เช้า, บ่าย, ค่ำ] = [องศา, รหัสอากาศ, โอกาสฝน]
    for (int p = 0; p < 3; ++p) {
      JsonArray a = parts.add<JsonArray>();
      if (isnan(day.part[p])) a.add(nullptr); else a.add(lroundf(day.part[p]));
      a.add(day.partCode[p]);
      a.add(day.partRain[p]);
    }
  }
  sendJson(200, response);
}

// POST {} = ดูสถานะ, {"lock":true/false} = เปลี่ยน (ต้องจับคู่แล้ว และต้องอยู่ที่บ้าน ไม่ผ่านคลาวด์)
void WiFiTransport::handleAp() {
  if (_server.client().remoteIP() == IPAddress(127, 0, 0, 1)) {
    sendError(409, "home_only", "Connect to the same Wi-Fi as the box first (home_only).");
    return;
  }
  JsonDocument request;
  if (_server.hasArg("plain") && deserializeJson(request, _server.arg("plain"))) {
    sendError(400, "invalid_json", "Invalid JSON.");
    return;
  }
  if (request["lock"].is<bool>()) Security::setApLocked(request["lock"].as<bool>());
  JsonDocument response;
  response["ok"] = true;
  response["ssid"] = _ssid;
  response["locked"] = Security::apLocked();
  response["password"] = Security::apLocked() ? Security::apPassword().c_str() : WIFI_AP_PASSWORD;
  response["setupOpen"] = Security::apLocked() && Security::apUsesSetupPassword();
  sendJson(200, response);
}

// เปลี่ยนรหัสหลังครบ 8 วินาที: คำตอบ HTTP ส่งออกก่อน และจอ (ถามทุก 2 วินาที) ได้รหัสใหม่ทัน
void WiFiTransport::updateAccessPoint() {
  const bool setup = Security::apUsesSetupPassword();
  if (setup == _apSetup) { _apChangeMs = 0; return; }
  if (_apChangeMs == 0) { _apChangeMs = millis() | 1; return; }
  if (millis() - _apChangeMs < 8000UL) return;
  _apChangeMs = 0;
  _apSetup = setup;
  const bool ok = WiFi.softAP(_ssid.c_str(), setup ? WIFI_AP_PASSWORD : Security::apPassword().c_str());
  Serial.printf("[AP] %s password: %s\n", setup ? "setup" : "private", ok ? "OK" : "FAILED");
}

void WiFiTransport::handleHistory() {
  _clockService->update();
  auto day = std::unique_ptr<datalog::DayHistory>(new datalog::DayHistory());
  day->now = _clockService->epochLocal();
  DataLogger::readDay(*day);
  JsonDocument response;
  response["ok"] = true;
  response["t"] = day->now;
  static const char *names[datalog::DayHistory::METRICS] = {"soil", "temp", "hum", "water"};
  for (int m = 0; m < datalog::DayHistory::METRICS; ++m) {
    JsonArray a = response[names[m]].to<JsonArray>();
    for (int i = 0; i < datalog::DayHistory::POINTS; ++i) {
      const float v = day->at(m, i);
      if (isnan(v)) a.add(nullptr); else a.add(serialized(String(v, 1)));
    }
  }
  sendJson(200, response);
}

void WiFiTransport::handleLogInfo() {
  JsonDocument response;
  DataLogger::writeInfo(response.to<JsonObject>());
  sendJson(200, response);
}

void WiFiTransport::handleLogChunk() {
  const int file = _server.hasArg("file") ? _server.arg("file").toInt() : 0;
  const long offset = _server.hasArg("offset") ? _server.arg("offset").toInt() : 0;
  const long len = _server.hasArg("len") ? _server.arg("len").toInt() : 12000;
  if (file < 0 || file > 1 || offset < 0 || len <= 0) {
    sendError(400, "invalid_args", "file 0|1, offset >= 0, len > 0");
    return;
  }
  String data;
  size_t total = 0;
  if (!DataLogger::readChunk(file, (size_t)offset, (size_t)len, data, total)) {
    sendError(404, "no_log", "No log file yet.");
    return;
  }
  JsonDocument response;
  response["ok"] = true;
  response["file"] = file;
  response["offset"] = offset;
  response["total"] = (uint32_t)total;
  response["next"] = (uint32_t)(offset + data.length());
  response["eof"] = (size_t)offset + data.length() >= total;
  response["data"] = data;
  sendJson(200, response);
}

void WiFiTransport::handleLogClear() {
  const bool ok = DataLogger::clear();
  JsonDocument response;
  response["ok"] = ok;
  sendJson(ok ? 200 : 500, response);
}

// ---- สมอง AI / เหตุการณ์เปิด-ปิด / ข้อมูลช่อง / ตำแหน่งพยากรณ์ ----
// mode 0 = GET ai, 1 = POST plot, 2 = GET events, 3 = POST channel, 4 = POST weather location
void WiFiTransport::handleAi(int mode) {
  String err;
  if (mode == 1 || mode == 3 || mode == 4) {
    JsonDocument request;
    if (deserializeJson(request, _server.arg("plain"))) { sendError(400, "invalid_json", "Invalid JSON."); return; }
    JsonObjectConst in = request.as<JsonObjectConst>();
    bool ok = true;
    if (mode == 1) ok = BrainController::applyPlot(in, err);
    if (mode == 3) {
      const int ch = in["ch"] | 0;
      ok = ch >= 1 && ch <= 8 && RelayEventLog::setChannel((uint8_t)(ch - 1), in["flowLpm"] | -1.0f, in["watts"] | -1.0f, err);
      if (!ok && err.isEmpty()) err = "bad_channel";
    }
    if (mode == 4) ok = WeatherService::setLocation(in["lat"] | 999.0f, in["lon"] | 999.0f, err);
    if (!ok) { sendError(400, err.c_str(), err); return; }
  }
  JsonDocument response;
  JsonObject out = response.to<JsonObject>();
  if (mode == 2 || mode == 3) {
    const int n = _server.hasArg("n") ? _server.arg("n").toInt() : 60;
    RelayEventLog::writeJson(out, (uint16_t)(n < 1 ? 1 : (n > 200 ? 200 : n)));
  } else {
    BrainController::writeJson(out);
    WeatherService::writeJson(out["weather"].to<JsonObject>());
    MistController::writeStatus(out["mist"].to<JsonObject>());
  }
  sendJson(200, response);
}

// ---- เซ็นเซอร์เสริม + คาลิเบรต ----
void WiFiTransport::handleSensors(bool calibrate) {
  if (calibrate) {
    JsonDocument request;
    if (deserializeJson(request, _server.arg("plain"))) { sendError(400, "invalid_json", "Invalid JSON."); return; }
    String err;
    if (!ExtraSensors::calibrate(request["what"].as<String>(), err)) { sendError(400, err.c_str(), err); return; }
  }
  JsonDocument response;
  ExtraSensors::writeJson(response.to<JsonObject>());
  sendJson(200, response);
}

// ---- โหมดพ่นหมอก ----
void WiFiTransport::handleMist(bool write) {
  if (write) {
    JsonDocument request;
    if (deserializeJson(request, _server.arg("plain"))) { sendError(400, "invalid_json", "Invalid JSON."); return; }
    String err;
    if (!MistController::applyConfig(request.as<JsonObjectConst>(), err)) { sendError(400, err.c_str(), err); return; }
  }
  JsonDocument response;
  MistController::writeStatus(response.to<JsonObject>());
  sendJson(200, response);
}

void WiFiTransport::sendJson(int statusCode, JsonDocument &document) {
  String body;
  serializeJson(document, body);
  addCorsHeaders();
  _server.send(statusCode, "application/json; charset=utf-8", body);
}

void WiFiTransport::sendError(int statusCode, const char *code,
                              const String &message) {
  JsonDocument response;
  response["ok"] = false;
  response["error"] = code;
  response["message"] = message;
  sendJson(statusCode, response);
}

String WiFiTransport::accessPointSsid() const { return _ssid; }
IPAddress WiFiTransport::accessPointIp() const { return WiFi.softAPIP(); }

// ---- OTA (อัปเดตเฟิร์มแวร์ผ่าน Wi-Fi: POST /api/v3/ota, body = .bin จาก Arduino
// "Export compiled binary", header X-OTA-Key) ----
// ต้องเลือก Partition Scheme ที่มี OTA (เช่น "16M Flash (3MB APP/9.9MB FATFS)"
// หรือ "Default 4MB with spiffs" ขึ้นไป) ตอน flash ครั้งแรกผ่านสาย USB
void WiFiTransport::handleOtaUpload() {
  HTTPUpload &upload = _server.upload();
  esp_task_wdt_reset();
  if (upload.status == UPLOAD_FILE_START) {
    _otaFailed = false;
    _otaError = "";
    _otaAuthorized = authorized();
    if (!_otaAuthorized) {
      _otaFailed = true;
      _otaError = "unauthorized";
      return;
    }
    if (!Update.begin(UPDATE_SIZE_UNKNOWN)) {
      _otaFailed = true;
      _otaError = String("begin: ") + Update.errorString();
    }
  } else if (upload.status == UPLOAD_FILE_WRITE) {
    if (_otaFailed) return;
    if (Update.write(upload.buf, upload.currentSize) != upload.currentSize) {
      _otaFailed = true;
      _otaError = String("write: ") + Update.errorString();
    }
  } else if (upload.status == UPLOAD_FILE_END) {
    if (_otaFailed) return;
    if (!Update.end(true)) {
      _otaFailed = true;
      _otaError = String("end: ") + Update.errorString();
    }
  } else if (upload.status == UPLOAD_FILE_ABORTED) {
    Update.abort();
    _otaFailed = true;
    _otaError = "aborted";
  }
}

void WiFiTransport::handleOtaFinish() {
  if (_otaFailed || !_otaAuthorized) {
    if (Update.isRunning()) Update.abort();
    sendError(_otaAuthorized ? 500 : 401, "ota_failed",
              _otaError.isEmpty() ? String("OTA failed") : _otaError);
    return;
  }
  JsonDocument response;
  response["ok"] = true;
  response["message"] = "Update OK, rebooting";
  response["previousVersion"] = FW_VERSION;
  sendJson(200, response);
  delay(500);
  ESP.restart();
}

// ---- OTA ออนไลน์ (กล่องดาวน์โหลดเอง; ต้องต่อ Wi-Fi ที่มีอินเทอร์เน็ต) ----
void WiFiTransport::handleOtaStatus() {
  JsonDocument response;
  response["ok"] = true;
  OtaOnline::writeJson(response["ota"].to<JsonObject>());
  sendJson(200, response);
}

void WiFiTransport::handleOtaCheck() {
  if (!OtaOnline::startCheck()) {
    sendError(409, "ota_busy", "OTA is already running.");
    return;
  }
  JsonDocument response;
  response["ok"] = true;
  response["message"] = "Checking for firmware update";
  sendJson(202, response);
}

void WiFiTransport::handleOtaInstall() {
  if (!OtaOnline::startInstall()) {
    sendError(409, "ota_busy", "OTA is already running.");
    return;
  }
  JsonDocument response;
  response["ok"] = true;
  response["message"] = "Online update started";
  sendJson(202, response);
}

// ---- คลาวด์ (Firestore) : แอปตั้งค่าตอนอยู่ใกล้กล่อง ----
void WiFiTransport::handleCloudStatus() {
  JsonDocument response;
  response["ok"] = true;
  CloudReporter::writeJson(response["cloud"].to<JsonObject>());
  sendJson(200, response);
}

void WiFiTransport::handleCloudConfig() {
  JsonDocument request;
  if (deserializeJson(request, _server.arg("plain"))) {
    sendError(400, "invalid_json", "Invalid JSON.");
    return;
  }
  String errorCode;
  if (!CloudReporter::configure(request["apiKey"] | "", request["projectId"] | "",
                                request["email"] | "", request["password"] | "",
                                errorCode)) {
    sendError(400, errorCode.c_str(), "Invalid cloud settings.");
    return;
  }
  JsonDocument response;
  response["ok"] = true;
  response["deviceId"] = _deviceId;
  CloudReporter::writeJson(response["cloud"].to<JsonObject>());
  sendJson(200, response);
}

void WiFiTransport::handleCloudClear() {
  CloudReporter::clear();
  JsonDocument response;
  response["ok"] = true;
  sendJson(200, response);
}
