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
#include "RobustLogic.h"
#include "PumpGuard.h"
#include <esp_ota_ops.h>
#include <esp_task_wdt.h>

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
  s.water = ExtraSensors::waterPercent();
  s.volts = ExtraSensors::busVolts();
  s.lux = ExtraSensors::lux();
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

// ด่านสุดท้าย: รีเลย์ที่เปิดอยู่ต้องมีเจ้าของเสมอ (คำสั่งมือที่มีเวลา/ตาราง/พ่นหมอก/AI) ไม่มี = ปิด
static void enforceRelayOwnership() {
  static uint32_t lastMs = 0;
  static robust::OrphanWatch watch;
  const uint32_t now = millis();
  if (now - lastMs < 1000) return;
  lastMs = now;
  uint32_t on = 0;
  for (size_t i = 0; i < RELAY_COUNT; ++i) if (relayManager.get(i)) on |= 1UL << i;
  uint32_t owned = automationEngine.overrideOnMask() | scheduleAutomationEngine.runningRelayMask();
  if (MistController::drivingChannel() >= 0) owned |= 1UL << MistController::drivingChannel();
  for (uint8_t i = 0; i < RELAY_COUNT; ++i) if (BrainController::drives(i)) owned |= 1UL << i;
  const uint32_t off = watch.feed(on, owned, now);
  for (size_t i = 0; i < RELAY_COUNT; ++i) {
    if ((off & (1UL << i)) == 0) continue;
    relayManager.set(i, false);
    eventLog.add("safety", "Relay without owner turned OFF", "", static_cast<int>(i));
  }
}

// สาย I2C ยาวอาจทำให้บัสค้าง (SDA ถูกดึงต่ำ) เซ็นเซอร์และนาฬิกาจะหายทั้งหมด: กู้บัสเอง
static void recoverI2cBus() {
  static uint32_t lastMs = 0;
  static uint8_t low = 0;
  const uint32_t now = millis();
  if (now - lastMs < 5000) return;
  lastMs = now;
  if (digitalRead(I2C_SDA_PIN) == HIGH) { low = 0; return; }
  if (++low < 3) return;
  low = 0;
  Wire.end();
  pinMode(I2C_SDA_PIN, INPUT_PULLUP);
  pinMode(I2C_SCL_PIN, OUTPUT_OPEN_DRAIN);
  for (int i = 0; i < 9; ++i) {
    digitalWrite(I2C_SCL_PIN, LOW); delayMicroseconds(5);
    digitalWrite(I2C_SCL_PIN, HIGH); delayMicroseconds(5);
  }
  Wire.begin(I2C_SDA_PIN, I2C_SCL_PIN, I2C_FREQUENCY);
  eventLog.add("safety", "I2C bus recovered");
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
  if (cmd.on && relayManager.blocked(cmd.channel)) {
    CloudReporter::reportResult(cmd.id, false, "water_low");
    return;
  }
  const bool ok = automationEngine.setManualRelay(cmd.channel, cmd.on, cmd.seconds, protocol);
  CloudReporter::reportResult(cmd.id, ok, ok ? "ok" : "failed");
}

// ---- อัปเดตแล้วพังต้องกลับรุ่นเดิมเอง ----
// เฟิร์มแวร์ที่เพิ่งลงทาง OTA อยู่ในสถานะ "รอพิสูจน์": ถ้ารีสตาร์ต/ค้างก่อนครบเวลา บูตโหลดเดอร์ย้อนรุ่นให้
extern "C" bool verifyRollbackLater() { return true; }  // ไม่ให้ Arduino ยืนยันแทนตั้งแต่บูต

static void confirmFirmware() {
  static bool done = false;
  if (done || millis() < 90000UL) return;  // ยาวกว่า watchdog 60 วินาที
  if (ESP.getFreeHeap() < 30000 || !scheduleAutomationEngine.storageOk()) return;
  done = true;
  esp_ota_img_states_t state;
  if (esp_ota_get_state_partition(esp_ota_get_running_partition(), &state) == ESP_OK && state == ESP_OTA_IMG_PENDING_VERIFY) {
    esp_ota_mark_app_valid_cancel_rollback();
    eventLog.add("system", "New firmware confirmed");
  }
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
  // ต้องรู้ก่อนว่าช่องไหนเป็นของพ่นหมอก/AI จึงจะคืนสถานะหลังไฟดับได้ถูกช่อง
  MistController::begin(preferences);
  BrainController::begin(preferences);
  uint32_t ownedMask = automationRelayMask | BrainController::configuredMask();
  if (MistController::configuredChannel() >= 0) ownedMask |= 1UL << MistController::configuredChannel();
  const uint32_t restored = relayManager.restorePersistedManualState(ownedMask);
  automationEngine.adoptRestoredChannels(restored, DEFAULT_MANUAL_OVERRIDE_SECONDS);
  eventLog.add("relay_recovery", "Manual relay state restored after automation channels were excluded");
  systemHealthManager.begin(clockService, stateManager, relayManager);
  protocol.begin(deviceId, preferences, sensorRegistry, relayManager,
                 stateManager, automationEngine, eventLog);
  wifiTransport.begin(deviceId, relayManager, stateManager, automationEngine, protocol, clockService, scheduleAutomationEngine, systemHealthManager);
  CloudReporter::begin(deviceId);
  DataLogger::begin();
  ExtraSensors::begin(preferences);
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
  if (esp_ota_get_last_invalid_partition() != nullptr) eventLog.add("system", "Previous update failed; rolled back");
  protocol.sendSystemReady();

  // โปรแกรมค้างเกิน 60 วินาที รีสตาร์ตเอง (รีเลย์ทุกช่องกลับไปปิดก่อนเสมอ)
  esp_task_wdt_config_t wdt = {};
  wdt.timeout_ms = LOOP_WATCHDOG_MS;
  wdt.idle_core_mask = 0;
  wdt.trigger_panic = true;
  if (esp_task_wdt_reconfigure(&wdt) != ESP_OK) esp_task_wdt_init(&wdt);
  esp_task_wdt_add(nullptr);
}

void loop() {
  esp_task_wdt_reset();
  provisioningResetManager.update();
  protocol.poll();
  wifiTransport.poll();
  OtaOnline::loop();
  automationEngine.setAutomationControlledMask(scheduleAutomationEngine.controlledRelayMask());
  automationEngine.setAutomationRunningMask(scheduleAutomationEngine.runningRelayMask());
  automationEngine.updateOverrides(protocol);
  uint32_t waterChannels = BrainController::configuredMask();
  if (MistController::configuredChannel() >= 0) waterChannels |= 1UL << MistController::configuredChannel();
  pumpguard::enforce(ExtraSensors::waterLow(), waterChannels, relayManager, automationEngine,
                     scheduleAutomationEngine, eventLog, protocol);
  scheduleAutomationEngine.setOverrideMasks(automationEngine.overrideOnMask(), automationEngine.overrideOffMask());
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
  enforceRelayOwnership();
  recoverI2cBus();
  confirmFirmware();
  {
    uint8_t mask = 0;
    for (size_t i = 0; i < RELAY_COUNT && i < 8; ++i) if (relayManager.get(i)) mask |= (uint8_t)(1U << i);
    RelayEventLog::update(clockService.epochLocal(), mask, relaySource);
  }
  delay(2);
}
