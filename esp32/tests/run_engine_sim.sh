#!/bin/bash
# ใช้: ./run_engine_sim.sh <โฟลเดอร์ ArduinoJson/src>
set -e
S=../SmartFarm_ESP32_5F
g++ -std=c++17 -O1 -w -fsanitize=address,undefined -DARDUINOJSON_ENABLE_ARDUINO_STRING=1 -include stubs/Arduino.h -I"$1" -Istubs -I$S \
  test_engine_sim.cpp $S/ScheduleAutomationEngine.cpp $S/AutomationEngine.cpp $S/RelayManager.cpp $S/EventLog.cpp -o test_engine_sim
./test_engine_sim
