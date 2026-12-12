"""จำลองโหมดพ่นหมอกในโรงเรือน เทียบนโยบาย none / fixed / rule / dose

ผลที่ได้เป็นผลของ *โมเดลสมมติ* (ดูค่า ASSUMPTION ใน params.py) ใช้เทียบนโยบายกัน ไม่ใช่ตัวเลขจริงของฟาร์ม
รัน: python3 mist_sim.py --out mist_out --seed 1 --days 20
"""
import argparse, calendar, csv, datetime as dt, json, math, os
import numpy as np
import params as P
from simulate import daily_weather, temp_at, es_kpa

DAY0, DAY1 = 6 * 60, 20 * 60  # จำลอง 06:00–20:00


def vpd(t, rh):
    es = float(es_kpa(t))
    return es * (1 - min(max(rh, 0.0), 100.0) / 100.0)


class Pol:
    name = "none"
    def dose(self, m, st): return 0


class Fixed(Pol):
    name = "fixed"  # ตั้งเวลา 10:00–16:00 ทุก 30 นาที พ่น 45 วินาที ไม่ดูเซ็นเซอร์
    def dose(self, m, st):
        return 45 if 10 * 60 <= m < 16 * 60 and m % 30 == 0 else 0


class Rule(Pol):
    name = "rule"
    def ok(self, m, st):
        h = m / 60
        if not (8 <= h < 18) or m - st["last"] < 5 + st["last_s"] / 60: return False
        if st["rh"] >= P.RH_LOCKOUT or st["rain_fc"]: return False
        return st["t"] >= 32.0 and st["vpd"] >= P.VPD_TARGET_HIGH
    def dose(self, m, st):
        return 45 if self.ok(m, st) else 0


class Dose(Rule):
    name = "dose"  # เหมือน rule แต่เลือกจำนวนวินาทีให้ VPD ลงถึง 1.1 kPa (เพดาน 45 วินาทีเท่า rule) ด้วยการพ่นน้อยที่สุด (โมเดลทำนายล่วงหน้า)
    def dose(self, m, st):
        if not self.ok(m, st): return 0
        best = 45  # เพดานเท่า rule เพื่อเทียบน้ำที่ใช้อย่างยุติธรรม
        for s in range(10, 46, 5):
            dea = s * P.MIST_DEA_PER_SEC * 0.6  # ตัดเฉลี่ยก่อนสลาย
            t2 = st["t"] - P.MIST_COOL_PER_KPA * dea
            ea2 = st["ea"] + dea
            if es_kpa(t2) - ea2 <= 1.1:
                best = s
                break
        return best


POLS = [Pol(), Fixed(), Rule(), Dose()]


def run_day(rng, pol, date, wx, anomaly_rh):
    ea_out_base = es_kpa((wx["tmax"] + wx["tmin"]) / 2) * P.CLIMATE[date.month][4] / 100
    ea_out_base *= 1 + anomaly_rh
    dea = dT = 0.0
    st = dict(last=-999, last_s=0)
    mist_left = 0
    water = excess = rh_hi = hot_min = sprays = 0.0
    tsum = 0.0
    for m in range(DAY0, DAY1):
        raining = wx["rainy"] and wx["rain_start"] <= m < wx["rain_start"] + wx["rain_dur"]
        t_out = temp_at(m, wx["tmax"], wx["tmin"]) - (3.0 if raining else 0.0)
        sun = max(0.0, math.sin(math.pi * (m / 60 - 6) / 12)) if 6 <= m / 60 < 18 else 0.0
        sun *= 0.4 if wx["rainy"] else 1.0
        ea = (es_kpa(t_out) * 0.95 if raining else ea_out_base) + dea
        t = t_out + P.GREENHOUSE_SUN_GAIN_C * sun + dT
        rh = min(100.0, 100 * ea / es_kpa(t))
        v = vpd(t, rh)
        # เซ็นเซอร์ SHT31 มีสัญญาณรบกวน
        t_s = t + rng.normal(0, P.SHT31_TEMP_SD)
        rh_s = min(100.0, max(0.0, rh + rng.normal(0, P.SHT31_RH_SD)))
        # พยากรณ์ฝนใน 2 ชม.: ถูก 80% / เตือนผิด 10%
        soon = wx["rainy"] and 0 <= wx["rain_start"] - m <= 120
        if m % 30 == 0:
            st["fc"] = (rng.random() < 0.8) if soon else (rng.random() < 0.1)
        rain_fc = st.get("fc", False)
        st.update(t=t_s, rh=rh_s, vpd=vpd(t_s, rh_s), ea=es_kpa(t_s) * rh_s / 100, rain_fc=rain_fc)
        if mist_left <= 0:
            s = pol.dose(m, st)
            if s > 0:
                mist_left, st["last"], st["last_s"] = s, m, s
                sprays += 1
        if mist_left > 0:
            sec = min(60, mist_left)
            mist_left -= sec
            dea += sec * P.MIST_DEA_PER_SEC
            water += sec / 60 * P.MIST_FLOW_L_PER_MIN
        dT = -P.MIST_COOL_PER_KPA * dea
        dea *= math.exp(-1 / P.MIST_TAU_MIN)
        if 8 <= m / 60 < 18:  # วัดผลช่วงแสงเฉพาะ 08–18
            excess += max(0.0, v - P.VPD_TARGET_HIGH) / 60
            rh_hi += rh > P.RH_LOCKOUT
            hot_min += t >= 35
            tsum += t
    return dict(water_l=water, vpd_excess_kpah=excess, rh_gt85_min=rh_hi, t_ge35_min=hot_min,
                sprays=sprays, t_mean_day=tsum / 600)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="mist_out")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--days", type=int, default=20, help="จำนวนวันต่อเดือน")
    ap.add_argument("--year", type=int, default=2025)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    rng = np.random.default_rng(a.seed)
    rows = []
    for month in range(1, 13):
        for d in range(a.days):
            date = dt.date(a.year, month, 1 + d)
            wx = daily_weather(rng, date, rng.normal(0, 1.0))
            arh = rng.normal(0, 0.06)
            state = rng.bit_generator.state  # ทุกนโยบายเจอสภาพอากาศเดียวกัน
            for pol in POLS:
                rng.bit_generator.state = state
                r = run_day(rng, pol, date, wx, arh)
                rows.append(dict(month=month, day=d, policy=pol.name, rainy=int(wx["rainy"]), tmax=round(wx["tmax"], 1), **r))
    with open(os.path.join(a.out, "mist_days.csv"), "w", newline="") as f:
        wr = csv.DictWriter(f, fieldnames=list(rows[0].keys())); wr.writeheader(); wr.writerows(rows)
    summ = {}
    for pol in POLS:
        for label, sel in (("all", lambda r: True), ("dry_days", lambda r: not r["rainy"]), ("rainy_days", lambda r: r["rainy"])):
            rs = [r for r in rows if r["policy"] == pol.name and sel(r)]
            if not rs: continue
            summ[f"{pol.name}/{label}"] = {k: round(float(np.mean([r[k] for r in rs])), 3)
                for k in ("water_l", "vpd_excess_kpah", "rh_gt85_min", "t_ge35_min", "sprays", "t_mean_day")} | {"n": len(rs)}
    with open(os.path.join(a.out, "mist_summary.json"), "w") as f:
        json.dump(summ, f, ensure_ascii=False, indent=1)
    for k, v in summ.items(): print(k, v)


if __name__ == "__main__":
    main()
