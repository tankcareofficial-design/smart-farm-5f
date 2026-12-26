#include "Security.h"
#include "SecurityLogic.h"
#include <Preferences.h>
#include <esp_random.h>

namespace Security {
namespace {
String g_key;
bool g_everOpened = false;
uint32_t g_openedAt = 0;
bool g_paired = false;
}  // namespace

void begin() {
  Preferences prefs;
  prefs.begin("sf-sec", false);
  g_key = prefs.getString("k", "");
  if (g_key.length() != 32) {
    char buf[33];
    for (int i = 0; i < 4; ++i) {
      snprintf(buf + i * 8, 9, "%08x", static_cast<unsigned>(esp_random()));
    }
    buf[32] = 0;
    g_key = String(buf);
    prefs.putString("k", g_key);
  }
  g_paired = prefs.getBool("paired", false);
  prefs.end();
}

const String &key() { return g_key; }

void openPairWindow() {
  g_everOpened = true;
  g_openedAt = millis();
  Serial.println("[Security] pairing window open for 120 s");
}

bool neverPaired() { return !g_paired; }
void markPaired() {
  if (g_paired) return;
  g_paired = true;
  Preferences prefs;
  prefs.begin("sf-sec", false);
  prefs.putBool("paired", true);
  prefs.end();
}

bool pairWindowOpen() { return seclogic::pairWindowOpen(g_everOpened, g_openedAt, millis()); }
}  // namespace Security
