#include "Security.h"
#include "Config.h"
#include "SecurityLogic.h"
#include <Preferences.h>
#include <esp_random.h>

namespace Security {
namespace {
String g_key;
bool g_everOpened = false;
uint32_t g_openedAt = 0;
bool g_paired = false;
String g_ap;
bool g_apLocked = false;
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
  g_ap = prefs.getString("ap", "");
  if (g_ap.length() != seclogic::AP_LEN) {
    char pw[seclogic::AP_LEN + 1];
    uint32_t rnd[seclogic::AP_LEN];
    for (uint32_t &r : rnd) r = esp_random();
    seclogic::makeApPassword(rnd, pw);
    g_ap = pw;
    prefs.putString("ap", g_ap);
  }
  g_apLocked = prefs.getBool("aplock", false);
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

const String &apPassword() { return g_ap; }
bool apLocked() { return g_apLocked; }
void setApLocked(bool locked) {
  if (locked == g_apLocked) return;
  g_apLocked = locked;
  Preferences prefs;
  prefs.begin("sf-sec", false);
  prefs.putBool("aplock", locked);
  prefs.end();
}
bool apUsesSetupPassword() {
  return seclogic::setupPassword(g_apLocked, g_everOpened, g_openedAt, millis(), AP_SETUP_WINDOW_MS);
}

bool pairWindowOpen() { return seclogic::pairWindowOpen(g_everOpened, g_openedAt, millis()); }
}  // namespace Security
