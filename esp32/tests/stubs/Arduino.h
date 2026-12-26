#pragma once
// Arduino จำลองเท่าที่ engine ใช้ เพื่อรันโค้ดจริงของกล่องบนคอม
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <algorithm>
#include <string>
using std::max;
using std::min;

#define HIGH 1
#define LOW 0
#define INPUT 0
#define OUTPUT 1
#define INPUT_PULLUP 2

extern uint32_t g_ms;
extern int g_pin[64];
inline uint32_t millis() { return g_ms; }
inline void delay(uint32_t ms) { g_ms += ms; }
inline void pinMode(int, int) {}
inline void digitalWrite(int p, int v) { g_pin[p] = v; }
inline int digitalRead(int p) { return g_pin[p]; }

class String {
 public:
  String() {}
  String(const char *c) : s(c ? c : "") {}
  String(const std::string &c) : s(c) {}
  explicit String(char c) : s(1, c) {}
  explicit String(int v) : s(std::to_string(v)) {}
  explicit String(unsigned v) : s(std::to_string(v)) {}
  explicit String(long v) : s(std::to_string(v)) {}
  explicit String(unsigned long v) : s(std::to_string(v)) {}
  explicit String(float v, unsigned d = 2) { char b[40]; snprintf(b, sizeof(b), "%.*f", (int)d, (double)v); s = b; }
  explicit String(double v, unsigned d = 2) { char b[40]; snprintf(b, sizeof(b), "%.*f", (int)d, v); s = b; }
  String &operator=(const char *c) { s = c ? c : ""; return *this; }
  const char *c_str() const { return s.c_str(); }
  size_t length() const { return s.size(); }
  bool isEmpty() const { return s.empty(); }
  bool concat(const char *c) { s += c; return true; }
  bool concat(const char *c, size_t n) { s.append(c, n); return true; }
  bool concat(char c) { s += c; return true; }
  bool reserve(size_t n) { s.reserve(n); return true; }
  bool startsWith(const char *p) const { return s.rfind(p, 0) == 0; }
  String &operator+=(const String &o) { s += o.s; return *this; }
  bool operator==(const String &o) const { return s == o.s; }
  bool operator!=(const String &o) const { return s != o.s; }
  bool operator==(const char *o) const { return s == o; }
  bool operator!=(const char *o) const { return s != o; }
  char operator[](size_t i) const { return s[i]; }
  friend String operator+(const String &a, const String &b) { return String(a.s + b.s); }
  std::string s;
};

class Print {};
struct SerialStub {
  template <typename... A> void printf(const char *, A...) {}
  template <typename T> void println(const T &) {}
  void println() {}
};
extern SerialStub Serial;
