#!/bin/bash
# ใช้: tools/cyd_sim/run.sh <lvgl> <ArduinoJson/src> [โฟลเดอร์ภาพ]   (LVGL v8.3.11)
set -e
cd "$(dirname "$0")"
LV=$(realpath "$1"); AJ=$(realpath "$2"); OUT=$(realpath -m "${3:-out}"); B=$(realpath -m build)
CYD=$(realpath ../../esp32/SmartFarm_CYD)
mkdir -p "$B" "$OUT"
INC="-DLV_CONF_INCLUDE_SIMPLE -I$CYD -I$LV"
SAN="-fsanitize=address,undefined"
if [ ! -f "$B/liblvgl.a" ]; then
  find "$LV/src" -name '*.c' | (cd "$B" && xargs -P 4 -I{} sh -c 'gcc -O1 -g -w '"$SAN $INC"' -c "$1" -o "$(echo "$1" | md5sum | cut -c1-12).o"' _ {})
  ar rcs "$B/liblvgl.a" "$B"/*.o
fi
gcc -O1 -w $INC -c "$CYD/src/assets/icons.c" -o "$B/icons.obj"
gcc -O1 -w $INC -c "$CYD/src/assets/fonts.c" -o "$B/fonts.obj"
g++ -std=c++17 -O1 -g -Wall -Wextra -Wno-missing-field-initializers -Wno-maybe-uninitialized $SAN $INC -I"$AJ" sim.cpp "$CYD/ui.cpp" "$B/icons.obj" "$B/fonts.obj" "$B/liblvgl.a" -lm -o "$B/sim"
ASAN_OPTIONS=detect_leaks=0 "$B/sim" "$OUT"
