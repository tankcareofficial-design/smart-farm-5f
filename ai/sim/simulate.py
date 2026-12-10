"""ตัวจำลองฟาร์มสำหรับสร้างข้อมูลเทรน AI รดน้ำ (Smart Farm 5F)

แบบจำลอง: สมดุลน้ำในเขตราก FAO-56 (Allen et al., 1998) รายช่วง 10 นาที
  Dr(t) = Dr(t-1) + ETc,adj − ฝนที่ซึมลงดิน − น้ำที่รด     (สมการ 85, ย่อส่วนเป็นรายช่วง)
  TAW = 1000 (θFC − θWP) Zr ,  RAW = p TAW                  (สมการ 82, 83)
  p ปรับตาม ETc: p = p_table + 0.04 (5 − ETc)               (เชิงอรรถ Table 22)
  Ks = (TAW − Dr) / ((1 − p) TAW) เมื่อ Dr > RAW            (สมการ 84)
  ET0 จาก Hargreaves (สมการ 52) เพราะมีแค่ Tmax/Tmin      Ra จากละติจูด (สมการ 21)
  Tdew ≈ Tmin ในเขตร้อนชื้น                                  (FAO-56 บทที่ 3)

ผลลัพธ์ต่อ 1 สถานการณ์ (พืช × ดิน × วิธีรดน้ำ × เดือนเริ่มปลูก):
  <name>_log.csv    รูปแบบเดียวกับที่กล่องจดจริง (log v1) — ใช้ pipeline เดียวกับข้อมูลจริงได้
  <name>_truth.csv  ค่าจริงในแบบจำลอง (Dr, TAW, RAW, Ks, ET0, ETc, ฝน, น้ำที่รด) สำหรับทำ label

รัน:  python simulate.py --out out --seed 1
"""
import argparse
import calendar
import csv
import datetime as dt
import json
import math
import os

import numpy as np

import params as P

STEP_MIN = 10
STEPS_PER_DAY = 24 * 60 // STEP_MIN
LOG_HEADER = (
    "# smartfarm-log v1 interval_s=600 t=local_epoch vpd_kpa=from_avg_temp_hum source=simulator\n"
    "t,temp_c,hum_pct,soil_pct,vpd_kpa,on1_s,on2_s,on3_s,on4_s,on5_s,on6_s,on7_s,on8_s,emergency\n"
)
TRUTH_COLS = [
    "t", "day", "stage", "kc", "et0_mm_day", "etc_mm_step", "rain_mm_step", "irrig_mm_step",
    "dr_mm", "taw_mm", "raw_mm", "p", "ks", "theta", "excess_mm", "need_water", "refill_min",
]


# ---------- อากาศ ----------
def es_kpa(t):
    """ความดันไอน้ำอิ่มตัว (FAO-56 สมการ 11)"""
    return 0.6108 * np.exp(17.27 * t / (t + 237.3))


def ra_mm_day(doy, lat_deg):
    """รังสีนอกโลก Ra (MJ/m2/d) แปลงเป็น มม./วัน (FAO-56 สมการ 21, 23–25; ×0.408)"""
    phi = math.radians(lat_deg)
    dr = 1 + 0.033 * math.cos(2 * math.pi / 365 * doy)
    d = 0.409 * math.sin(2 * math.pi / 365 * doy - 1.39)
    ws = math.acos(-math.tan(phi) * math.tan(d))
    ra = 24 * 60 / math.pi * 0.0820 * dr * (
        ws * math.sin(phi) * math.sin(d) + math.cos(phi) * math.cos(d) * math.sin(ws))
    return 0.408 * ra


def et0_hargreaves(tmax, tmin, doy):
    """FAO-56 สมการ 52"""
    tmean = (tmax + tmin) / 2
    return 0.0023 * (tmean + 17.8) * math.sqrt(max(tmax - tmin, 0.0)) * ra_mm_day(doy, P.LATITUDE_DEG)


def daily_weather(rng, date, anomaly):
    tmax_n, tmin_n, rain_mon, rain_days, _ = P.CLIMATE[date.month]
    ndays = calendar.monthrange(date.year, date.month)[1]
    rainy = rng.random() < rain_days / ndays
    rain = rng.exponential(rain_mon / max(rain_days, 1)) if rainy else 0.0
    tmax = tmax_n + anomaly - (2.0 if rainy else 0.0) + rng.normal(0, 0.6)
    tmin = tmin_n + anomaly * 0.5 + rng.normal(0, 0.4)
    tmax = max(tmax, tmin + 3.0)
    et0 = et0_hargreaves(tmax, tmin, date.timetuple().tm_yday)
    if rainy:  # วันฝนตกเมฆมาก แสงน้อย (ASSUMPTION ลด 30%)
        et0 *= 0.7
    # ฝนเขตมรสุมมักตกช่วงบ่ายถึงค่ำ (ASSUMPTION) 1–3 ชม.
    start_h = int(rng.integers(13, 21))
    dur_h = int(rng.integers(1, 4))
    return dict(tmax=tmax, tmin=tmin, rain=rain, rainy=rainy, et0=et0,
                rain_start=start_h * 60, rain_dur=dur_h * 60)


def temp_at(minute, tmax, tmin):
    """อุณหภูมิรายนาที: ต่ำสุด 06:00 สูงสุด 14:00 (โค้งโคไซน์)"""
    h = minute / 60.0
    if 6 <= h < 14:
        f = (1 - math.cos(math.pi * (h - 6) / 8)) / 2
    else:
        hh = h - 14 if h >= 14 else h + 10
        f = (1 + math.cos(math.pi * hh / 16)) / 2
    return tmin + (tmax - tmin) * f


def et_weight(minute):
    """สัดส่วนการคายระเหยตามแสงแดด 06:00–18:00 (รูปไซน์) รวมทั้งวัน = 1"""
    h = minute / 60.0
    if h < 6 or h >= 18:
        return 0.0
    return math.sin(math.pi * (h - 6) / 12) * math.pi / 24 * (STEP_MIN / 60)


# ---------- พืช ----------
def kc_on(day, crop):
    i, d, m, l = crop["stages"]
    kci, kcm, kce = crop["kc"]
    if day < i:
        return kci, "ini"
    if day < i + d:
        return kci + (kcm - kci) * (day - i) / d, "dev"
    if day < i + d + m:
        return kcm, "mid"
    return kcm + (kce - kcm) * min((day - i - d - m) / l, 1.0), "late"


# ---------- วิธีรดน้ำ (ให้ข้อมูลมีการกระทำหลายแบบ) ----------
class Policy:
    name = "base"

    def minutes(self, ctx):  # คืนจำนวนนาทีที่จะเปิดปั๊มในช่วงนี้ (0..10)
        return 0


class Schedule(Policy):
    """ตารางเวลาคงที่ แบบที่เกษตรกรใช้ทั่วไป: 06:00 และ 17:00"""
    name = "schedule"

    def __init__(self, rng):
        self.dur = int(rng.integers(1, 5))

    def minutes(self, ctx):
        return min(self.dur, 10) if ctx["minute"] in (360, 1020) else 0


class Threshold(Policy):
    """รดเมื่อค่าเซ็นเซอร์ดินต่ำกว่าเกณฑ์ (แบบกล่องรุ่นปัจจุบันตั้งได้)"""
    name = "threshold"

    def __init__(self, rng):
        self.on_below = float(rng.uniform(30, 50))
        self.dur = int(rng.integers(3, 8))
        self.gap = 60
        self.last = -10_000

    def minutes(self, ctx):
        if ctx["sensor"] < self.on_below and ctx["abs_min"] - self.last >= self.gap:
            self.last = ctx["abs_min"]
            return self.dur
        return 0


class Explore(Policy):
    """สุ่มเวลา/นาน เพื่อให้โมเดลเห็นผลของการรดที่หลากหลาย"""
    name = "explore"

    def __init__(self, rng):
        self.rng = rng

    def minutes(self, ctx):
        return int(self.rng.integers(1, 9)) if self.rng.random() < 0.003 else 0


class Oracle(Policy):
    """ตามหลัก FAO: รดเมื่อ Dr ถึง RAW เติมกลับถึงความจุสนาม (ครูสำหรับโมเดล)"""
    name = "fao"

    def __init__(self, rng):
        self.pending = 0.0

    def minutes(self, ctx):
        if self.pending <= 0 and ctx["dr"] >= ctx["raw"] and 6 * 60 <= ctx["minute"] < 18 * 60:
            self.pending = ctx["dr"] / P.IRRIGATION_MM_PER_MIN
        m = min(self.pending, 10.0)
        self.pending -= m
        return int(round(m))


POLICIES = {"schedule": Schedule, "threshold": Threshold, "explore": Explore, "fao": Oracle}


# ---------- จำลอง 1 สถานการณ์ ----------
def run(rng, crop_key, soil_key, policy_key, start, out_dir):
    crop, soil = P.CROPS[crop_key], P.SOILS[soil_key]
    policy = POLICIES[policy_key](rng)
    days = sum(crop["stages"])
    zr = crop["zr"]
    taw = 1000 * (soil["fc"] - soil["wp"]) * zr
    theta_dry = soil["wp"] * 0.5  # จุดคาลิเบรต "แห้ง" ของเซ็นเซอร์ (ASSUMPTION: ดินแห้งลม ~ครึ่งหนึ่งของ WP)
    dr = taw * float(rng.uniform(0.0, 0.3))  # เริ่มจากดินชื้น (เพิ่งเตรียมแปลง)
    excess = 0.0
    anomaly = 0.0
    sensor_bias = rng.normal(0, P.SOIL_SENSOR_THETA_SD)
    name = f"{crop_key}_{soil_key}_{policy_key}_{start:%Y%m}"
    log_rows, truth_rows = [], []
    stats = dict(irrig_mm=0.0, rain_mm=0.0, etc_mm=0.0, stress_steps=0, steps=0, irrig_events=0)
    drain_step = 1 - (1 - soil["drain_per_day"]) ** (1 / STEPS_PER_DAY)
    excess_cap = 1000 * (soil["sat"] - soil["fc"]) * zr

    for day in range(days):
        date = start + dt.timedelta(days=day)
        anomaly = 0.7 * anomaly + rng.normal(0, 0.8)  # อากาศแปรปรวนต่อเนื่องหลายวัน (AR1)
        w = daily_weather(rng, date, anomaly)
        kc, stage = kc_on(day, crop)
        tdew = w["tmin"] - 0.5  # Tdew ≈ Tmin ในเขตร้อนชื้น
        for s in range(STEPS_PER_DAY):
            minute = s * STEP_MIN
            abs_min = day * 1440 + minute
            t_air = temp_at(minute + STEP_MIN / 2, w["tmax"], w["tmin"])
            rh = float(np.clip(100 * es_kpa(min(tdew, t_air)) / es_kpa(t_air), 20, 100))
            if w["rainy"] and w["rain_start"] <= minute < w["rain_start"] + w["rain_dur"]:
                rh = max(rh, 92.0)
                rain = w["rain"] * STEP_MIN / w["rain_dur"]
            else:
                rain = 0.0
            etc_pot = kc * w["et0"] * et_weight(minute)
            p = float(np.clip(crop["p"] + 0.04 * (5 - kc * w["et0"]), 0.1, 0.8))
            raw = p * taw
            ks = 1.0 if dr <= raw else max(0.0, (taw - dr) / ((1 - p) * taw))
            etc = etc_pot * ks

            theta_true = soil["fc"] - dr / (1000 * zr) + excess / (1000 * zr)
            sensor = 100 * (theta_true + sensor_bias - theta_dry) / (soil["sat"] - theta_dry)
            ctx = dict(minute=minute, abs_min=abs_min, sensor=sensor, dr=dr, raw=raw)
            on_min = max(0, min(10, policy.minutes(ctx)))
            irrig = on_min * P.IRRIGATION_MM_PER_MIN
            if on_min:
                stats["irrig_events"] += 1

            # สมดุลน้ำ: เติมน้ำลด Dr ก่อน ส่วนเกินเหนือความจุสนามค่อยๆ ระบาย, เกินอิ่มตัวไหลบ่า
            dr += etc
            water_in = rain + irrig
            used = min(water_in, dr)
            dr -= used
            excess = min(excess + (water_in - used), excess_cap)
            excess -= excess * drain_step
            dr = float(np.clip(dr, 0, taw))

            theta = soil["fc"] - dr / (1000 * zr) + excess / (1000 * zr)
            # ค่าที่กล่องจะเห็น (เฉลี่ย 10 นาที + สัญญาณรบกวน)
            temp_obs = t_air + rng.normal(0, P.SHT31_TEMP_SD)
            rh_obs = float(np.clip(rh + rng.normal(0, P.SHT31_RH_SD), 0, 100))
            soil_obs = 100 * (theta + sensor_bias + rng.normal(0, 0.004) - theta_dry) / (soil["sat"] - theta_dry)
            soil_obs = float(np.clip(soil_obs, 0, 100))
            vpd = es_kpa(temp_obs) * (1 - rh_obs / 100)
            t_epoch = int(calendar.timegm((date + dt.timedelta(minutes=minute + STEP_MIN)).timetuple()))
            on = [0] * 8
            on[P.PUMP_CHANNEL] = on_min * 60
            log_rows.append(f"{t_epoch},{temp_obs:.1f},{rh_obs:.1f},{soil_obs:.1f},{vpd:.2f},"
                            + ",".join(str(x) for x in on) + ",0\n")
            need = int(dr >= raw)
            truth_rows.append([t_epoch, day, stage, round(kc, 3), round(w["et0"], 2), round(etc, 4),
                               round(rain, 3), round(irrig, 2), round(dr, 3), round(taw, 2), round(raw, 2),
                               round(p, 3), round(ks, 3), round(theta, 4), round(excess, 3), need,
                               round(dr / P.IRRIGATION_MM_PER_MIN, 1)])
            stats["irrig_mm"] += irrig
            stats["rain_mm"] += rain
            stats["etc_mm"] += etc
            stats["stress_steps"] += int(ks < 1.0)
            stats["steps"] += 1

    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, name + "_log.csv"), "w", newline="") as f:
        f.write(LOG_HEADER)
        f.writelines(log_rows)
    with open(os.path.join(out_dir, name + "_truth.csv"), "w", newline="") as f:
        wr = csv.writer(f)
        wr.writerow(TRUTH_COLS)
        wr.writerows(truth_rows)
    return dict(name=name, crop=crop_key, soil=soil_key, policy=policy_key, start=f"{start:%Y-%m-%d}",
                days=days, irrig_mm=round(stats["irrig_mm"], 1), rain_mm=round(stats["rain_mm"], 1),
                etc_mm=round(stats["etc_mm"], 1), irrig_events=stats["irrig_events"],
                stress_pct=round(100 * stats["stress_steps"] / stats["steps"], 1))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="out")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--starts", default="1,4,7,10", help="เดือนเริ่มปลูก (คั่นด้วย ,)")
    ap.add_argument("--year", type=int, default=2025)
    a = ap.parse_args()
    rng = np.random.default_rng(a.seed)
    summary = []
    for month in [int(x) for x in a.starts.split(",")]:
        for crop in P.CROPS:
            for soil in P.SOILS:
                for pol in POLICIES:
                    r = run(rng, crop, soil, pol, dt.datetime(a.year, month, 1), a.out)
                    summary.append(r)
                    print(json.dumps(r, ensure_ascii=False))
    with open(os.path.join(a.out, "summary.csv"), "w", newline="") as f:
        wr = csv.DictWriter(f, fieldnames=list(summary[0].keys()))
        wr.writeheader()
        wr.writerows(summary)


if __name__ == "__main__":
    main()
