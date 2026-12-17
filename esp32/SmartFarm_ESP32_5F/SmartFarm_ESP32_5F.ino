#include <Arduino.h>
#include <Wire.h>
#include <Preferences.h>
#include "ProvisioningResetManager.h"
#include "Security.h"
#include <ArduinoJson.h>
#include "Config.h"
#include "Protocol.h"
#include "SensorRegistry.h"
#include "RelayManager.h"
#include "StateManager.h"
#include "AutomationEngine.h"
#include "EventLog.h"
#include "WiFiTransport.h"
#include "OtaOnline.h"
#include "CloudReporter.h"
#include "DataLogger.h"
#include "MistController.h"
#include "ExtraSensors.h"
#include "BrainController.h"
#include "RelayEventLog.h"
#include "WeatherService.h"
#include "ClockService.h"
#include "ScheduleAutomationEngine.h"
#include "SystemHealthManager.h"

Preferences preferences;
ProvisioningResetManager provisioningResetManager;
SensorRegistry sensorRegistry;
RelayManager relayManager;
StateManager stateManager;
AutomationEngine automationEngine;
EventLog eventLog;
Protocol protocol;
WiFiTransport wifiTransport;
ClockService clockService;
ScheduleAutomationEngine scheduleAutomationEngine;
SystemHealthManager systemHealthManager;
String deviceId;

static String createDeviceId() {
  const uint64_t chipId = ESP.getEfuseMac();
  char buffer[32];
  snprintf(buffer, sizeof(buffer), "sf-%04X%08X",
           static_cast<uint16_t>(chipId >> 32), static_cast<uint32_t>(chipId));
  return String(buffer);
}

// คัดลอกสถานะให้ CloudReporter (ไม่ต่อเน็ตใน loop)
static void feedCloudReporter() {
  static uint32_t lastMs = 0;
  const uint32_t now = millis();
  if (now - lastMs < 1000) return;
  lastMs = now;
  CloudSnapshot s;
  for (size_t i = 0; i < RELAY_COUNT && i < 8; ++i) {
    if (relayManager.get(i)) s.relayMask |= static_cast<uint8_t>(1U << i);
  }
  s.emergency = wifiTransport.emergencyLatched();
  s.soil = stateManager.soilMoisture();
  s.temp = stateManager.temperature();
  s.hum = stateManager.hasHumidity() ? stateManager.humidity() : NAN;
  s.rssi = WiFi.status() == WL_CONNECTED ? WiFi.RSSI() : 0;
  if (WiFi.status() == WL_CONNECTED) {
    snprintf(s.ip, sizeof(s.ip), "%s", WiFi.localIP().toString().c_str());
  }
  CloudReporter::update(s);
  // ข้อมูลสำหรับเทรน AI (เฉลี่ยทุก 10 นาที)
  DataLogger::sample(clockService.epochLocal(), s.relayMask, s.temp, s.hum, s.soil, s.emergency,
                     ExtraSensors::lux(), ExtraSensors::busVolts(), ExtraSensors::waterPercent());
}

// ใครเป็นคนเปิดช่องนี้ (ใช้บันทึกเหตุการณ์เปิด-ปิด)
static relayev::Src relaySource(uint8_t ch) {
  if (BrainController::drives(ch)) return relayev::Src::Ai;
  if (MistController::drivingChannel() == (int)ch) return relayev::Src::Mist;
  if (scheduleAutomationEngine.controlledRelayMask() & (1UL << ch)) return relayev::Src::Schedule;
  return relayev::Src::Manual;
}

// คำสั่งรีเลย์จากแอปผ่านคลาวด์ ทำที่นี่ (loop) เหมือนคำสั่งในบ้าน ผ่านการตรวจฉุกเฉินเดียวกัน
static void runCloudCommand() {
  CloudCommand cmd;
  if (!CloudReporter::takeCommand(cmd)) return;
  if (cmd.channel >= RELAY_COUNT) {
    CloudReporter::reportResult(cmd.id, false, "bad_channel");
    return;
  }
  if (cmd.on && wifiTransport.emergencyLatched()) {
    CloudReporter::reportResult(cmd.id, false, "emergency");
    return;
  }
  const bool ok = automationEngine.setManualRelay(cmd.channel, cmd.on, cmd.seconds, protocol);
  CloudReporter::reportResult(cmd.id, ok, ok ? "ok" : "failed");
}

void setup() {
  Serial.begin(SERIAL_BAUD);
  provisioningResetManager.begin();
  Security::begin();
  delay(1200);
  Wire.begin(I2C_SDA_PIN, I2C_SCL_PIN, I2C_FREQUENCY);
  preferences.begin("smart-farm", false);

  deviceId = preferences.getString("deviceId", "");
  if (deviceId.isEmpty()) {
    deviceId = createDeviceId();
    preferences.putString("deviceId", deviceId);
  }

  sensorRegistry.begin(preferences);
  relayManager.begin(preferences);
  automationEngine.begin(preferences, relayManager, eventLog);
  clockService.begin(Wire);
  stateManager.begin(relayManager, automationEngine);
  scheduleAutomationEngine.begin(preferences, clockService, relayManager, eventLog, stateManager);
  const uint32_t automationRelayMask = scheduleAutomationEngine.controlledRelayMask();
  automationEngine.setAutomationControlledMask(automationRelayMask);
  relayManager.restorePersistedManualState(automationRelayMask);
  eventLog.add("relay_recovery", "Manual relay state restored after automation channels were excluded");
  systemHealthManager.begin(clockService, stateManager, relayManager);
  protocol.begin(deviceId, preferences, sensorRegistry, relayManager,
                 stateManager, automationEngine, eventLog);
  wifiTransport.begin(deviceId, relayManager, stateManager, automationEngine, protocol, clockService, scheduleAutomationEngine, systemHealthManager);
  CloudReporter::begin(deviceId);
  DataLogger::begin();
  ExtraSensors::begin(preferences);
  MistController::begin(preferences);
  BrainController::begin(preferences);
  RelayEventLog::begin(preferences);
  WeatherService::begin(preferences);

  Serial.println();
  Serial.println("Smart Farm+ Controller");
  Serial.printf("Firmware: %s\n", FW_VERSION);
  Serial.printf("Device ID: %s\n", deviceId.c_str());
  Serial.printf("Protocol: %u\n", PROTOCOL_VERSION);
  Serial.printf("Mock hardware: %s\n", USE_MOCK_HARDWARE_SCAN ? "ON" : "OFF");
  const ClockSnapshot rtc = clockService.snapshot();
  Serial.printf("RTC: available=%s valid=%s quality=%s error=%s SDA=%d SCL=%d\n",
                rtc.available ? "YES" : "NO", rtc.valid ? "YES" : "NO",
                rtc.quality.c_str(), rtc.errorCode.c_str(), I2C_SDA_PIN, I2C_SCL_PIN);
  Serial.printf("Physical relay GPIO configured: ");
  for (size_t i = 0; i < RELAY_COUNT; ++i) {
    Serial.printf("CH%u=%d%s", static_cast<unsigned>(i + 1), RELAY_PINS[i],
                  i + 1 == RELAY_COUNT ? "\n" : ", ");
  }
  Serial.println("Automation Engine: READY");
  Serial.println("Serial JSON and HTTP API ready.");
  eventLog.add("system", "Controller started");
  protocol.sendSystemReady();
}

void loop() {
  provisioningResetManager.update();
  protocol.poll();
  wifiTransport.poll();
  OtaOnline::loop();
  automationEngine.updateOverrides(protocol);
  scheduleAutomationEngine.update(wifiTransport.emergencyLatched());
  systemHealthManager.update(wifiTransport.emergencyLatched());
  ExtraSensors::update(stateManager.temperature());
  stateManager.update(protocol);
  feedCloudReporter();
  runCloudCommand();
  MistController::update(relayManager, automationEngine, stateManager, clockService, eventLog,
                         wifiTransport.emergencyLatched(), scheduleAutomationEngine.controlledRelayMask());
  BrainController::update(relayManager, automationEngine, stateManager, clockService, eventLog,
                          wifiTransport.emergencyLatched(), scheduleAutomationEngine.controlledRelayMask(),
                          MistController::configuredChannel(), WeatherService::rainProb3h());
  {
    uint8_t mask = 0;
    for (size_t i = 0; i < RELAY_COUNT && i < 8; ++i) if (relayManager.get(i)) mask |= (uint8_t)(1U << i);
    RelayEventLog::update(clockService.epochLocal(), mask, relaySource);
  }
  delay(2);
}
