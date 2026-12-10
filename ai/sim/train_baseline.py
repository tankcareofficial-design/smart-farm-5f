"""ตรวจว่าข้อมูลจำลอง "เรียนได้" และเป็นจุดตั้งต้นของโมเดลในกล่อง

ใช้เฉพาะสิ่งที่กล่องรู้จริง: ค่าใน log (ดิน อุณหภูมิ ความชื้น VPD เวลาปั๊ม) + พืช/ดินที่ผู้ใช้ตั้งในแอป
เป้าหมาย (label จากไฟล์ truth):
  need_water  — ถึงเวลารดตามหลัก FAO (Dr ≥ RAW) หรือยัง
  refill_min  — ต้องรดกี่นาทีจึงกลับถึงความจุสนาม
แบ่งชุดทดสอบตาม "ดินที่ไม่เคยเห็น" เพื่อดูว่าโมเดลใช้ได้กับฟาร์มใหม่หรือไม่

รัน:  python simulate.py --out out && python train_baseline.py --data out
"""
import argparse
import glob
import json
import os

import numpy as np
import pandas as pd
from sklearn.metrics import mean_absolute_error, precision_score, recall_score, f1_score
from sklearn.neural_network import MLPClassifier, MLPRegressor
from sklearn.preprocessing import StandardScaler

import params as P

CROPS = list(P.CROPS)
SOILS = list(P.SOILS)


def features(log, crop, soil):
    """สร้างฟีเจอร์จากข้อมูลที่กล่องมีจริง (ย้อนหลังเท่านั้น ไม่ดูอนาคต)"""
    d = pd.DataFrame(index=log.index)
    d["soil"] = log.soil_pct
    d["temp"] = log.temp_c
    d["hum"] = log.hum_pct
    d["vpd"] = log.vpd_kpa
    hour = (log.t % 86400) / 3600.0
    d["hour_sin"] = np.sin(2 * np.pi * hour / 24)
    d["hour_cos"] = np.cos(2 * np.pi * hour / 24)
    d["soil_d1h"] = log.soil_pct.diff(6).fillna(0)      # เปลี่ยนไปเท่าไรใน 1 ชม.
    d["soil_d6h"] = log.soil_pct.diff(36).fillna(0)
    d["pump_6h"] = log.on1_s.rolling(36, min_periods=1).sum() / 60.0   # นาทีที่รดใน 6 ชม.
    d["vpd_24h"] = log.vpd_kpa.rolling(144, min_periods=1).mean()
    # ค่าที่ได้จากการตั้งค่าในแอป (ไม่ใช่ชื่อหมวด เพื่อให้ใช้กับดิน/พืชที่ไม่เคยเห็นได้)
    #  - เซ็นเซอร์อ่านได้เท่าไรที่ความจุสนาม/จุดเหี่ยว (คาลิเบรต: วัด 1 วันหลังรดชุ่ม + ประเภทดิน)
    #  - p และความลึกราก ของพืชที่เลือก, อายุพืช (จากวันปลูกที่กรอก)
    sp, cp = P.SOILS[soil], P.CROPS[crop]
    dry = sp["wp"] * 0.5
    span = sp["sat"] - dry
    fc_pct = 100 * (sp["fc"] - dry) / span
    wp_pct = 100 * (sp["wp"] - dry) / span
    d["fc_pct"] = fc_pct
    d["wp_pct"] = wp_pct
    d["depl_est"] = (fc_pct - log.soil_pct) / (fc_pct - wp_pct)   # สัดส่วนน้ำที่ใช้ไปโดยประมาณ
    d["crop_p"] = cp["p"]
    d["crop_zr"] = cp["zr"]
    d["crop_day"] = (log.t - log.t.iloc[0]) / 86400.0
    return d


def load(data_dir):
    frames = []
    for path in sorted(glob.glob(os.path.join(data_dir, "*_log.csv"))):
        name = os.path.basename(path)[: -len("_log.csv")]
        crop, rest = name.split("_", 1)
        soil = next(s for s in SOILS if rest.startswith(s))
        log = pd.read_csv(path, comment="#")
        truth = pd.read_csv(os.path.join(data_dir, name + "_truth.csv"))
        x = features(log, crop, soil)
        x["need_water"] = truth.need_water.values
        x["refill_min"] = truth.refill_min.values
        x["depl_true"] = (truth.dr_mm / truth.taw_mm).values
        x["soil_type"] = soil
        x["scenario"] = name
        frames.append(x.iloc[144:])  # ตัดวันแรก (ค่าย้อนหลังยังไม่ครบ)
    return pd.concat(frames, ignore_index=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", default="out")
    ap.add_argument("--holdout-soil", default="loam")
    ap.add_argument("--report", default=None)
    a = ap.parse_args()
    df = load(a.data)
    feat = [c for c in df.columns if c not in ("need_water", "refill_min", "depl_true", "soil_type", "scenario")]
    tr, te = df[df.soil_type != a.holdout_soil], df[df.soil_type == a.holdout_soil]
    # ใช้ข้อมูลบางส่วนพอให้เทรนเร็ว
    tr = tr.sample(min(len(tr), 200_000), random_state=0)
    sc = StandardScaler().fit(tr[feat])
    xtr, xte = sc.transform(tr[feat]), sc.transform(te[feat])

    clf = MLPClassifier(hidden_layer_sizes=(16, 8), max_iter=200, random_state=0, early_stopping=True)
    clf.fit(xtr, tr.need_water)
    pred = clf.predict(xte)
    reg = MLPRegressor(hidden_layer_sizes=(16, 8), max_iter=200, random_state=0, early_stopping=True)
    reg.fit(xtr, tr.refill_min)
    rp = np.clip(reg.predict(xte), 0, None)

    dreg = MLPRegressor(hidden_layer_sizes=(16, 8), max_iter=200, random_state=0, early_stopping=True)
    dreg.fit(xtr, tr.depl_true)
    dp = np.clip(dreg.predict(xte), 0, 1)
    # เทียบกับกฎ: (1) ดิน < 40% แบบที่คนมักตั้ง  (2) กฎ FAO จากเซ็นเซอร์ตรงๆ: ใช้น้ำไปเกิน p แล้ว
    rule = (te.soil < 40).astype(int)
    fao_rule = (te.depl_est >= te.crop_p).astype(int)
    rep = dict(
        rows_train=int(len(tr)), rows_test=int(len(te)), holdout_soil=a.holdout_soil,
        n_params=int(sum(w.size for w in clf.coefs_) + sum(b.size for b in clf.intercepts_)),
        need_water=dict(precision=round(precision_score(te.need_water, pred), 3),
                        recall=round(recall_score(te.need_water, pred), 3),
                        f1=round(f1_score(te.need_water, pred), 3)),
        rule_soil_below_40=dict(precision=round(precision_score(te.need_water, rule, zero_division=0), 3),
                                recall=round(recall_score(te.need_water, rule), 3),
                                f1=round(f1_score(te.need_water, rule), 3)),
        rule_fao_from_sensor=dict(precision=round(precision_score(te.need_water, fao_rule, zero_division=0), 3),
                                  recall=round(recall_score(te.need_water, fao_rule), 3),
                                  f1=round(f1_score(te.need_water, fao_rule), 3)),
        depletion_fraction=dict(
            mae_model=round(mean_absolute_error(te.depl_true, dp), 3),
            mae_sensor_formula=round(mean_absolute_error(te.depl_true, te.depl_est.clip(0, 1)), 3)),
        refill_min=dict(mae=round(mean_absolute_error(te.refill_min, rp), 2),
                        mae_baseline_mean=round(mean_absolute_error(te.refill_min,
                                                                    np.full(len(te), tr.refill_min.mean())), 2)),
    )
    print(json.dumps(rep, ensure_ascii=False, indent=2))
    if a.report:
        with open(a.report, "w") as f:
            json.dump(rep, f, ensure_ascii=False, indent=2)


if __name__ == "__main__":
    main()
