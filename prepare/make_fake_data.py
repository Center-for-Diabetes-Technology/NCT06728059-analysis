#!/usr/bin/env python3
"""Generate a synthetic dataset in the input format of this repository.

The numbers are made up (simple meal-response glucose model, random insulin);
they only exist so that the analysis scripts can be run end to end without
access to the trial data. Do not interpret any result computed from them.

    python prepare/make_fake_data.py --output data_example
"""
import argparse
import json
from pathlib import Path

import numpy as np
import pandas as pd

TIME_FMT = "%Y-%m-%d %H:%M:%S"
STEP = pd.Timedelta(minutes=5)


def schedule(admission, day0):
    d = pd.Timestamp(day0)
    at = lambda days, hour: d + pd.Timedelta(days=days, hours=hour)  # noqa: E731
    return dict(admission=admission,
                home1_start=at(0, 12), home1_end=at(6, 12),
                hotel1_start=at(6, 18), hotel1_end=at(7, 12),
                hotel2_start=at(7, 18), hotel2_end=at(8, 12),
                home2_end=at(14, 12))


def meal_response(t_min, amplitude, tau=45.0):
    """Gamma-like glucose excursion (mg/dL) t_min minutes after a meal."""
    x = np.clip(t_min, 0, None) / tau
    return amplitude * x * np.exp(1 - x)


def simulate(rng, s, sequence):
    t0, t1 = s["home1_start"] - pd.Timedelta(hours=3), s["home2_end"] + pd.Timedelta(hours=3)
    time = pd.date_range(t0, t1, freq=STEP)
    n = len(time)

    # which controller is active at each time point (BPRL in week 2 and in its hotel night)
    bprl = np.asarray(time >= s["hotel2_end"])
    bprl_night = (s["hotel1_start"], s["hotel1_end"]) if sequence == "BPRL_BPS" else (s["hotel2_start"], s["hotel2_end"])
    bprl |= np.asarray((time >= bprl_night[0]) & (time <= bprl_night[1]))

    # meals: free-living at home, fixed menu during the supervised admissions
    meals, served = [], []
    for day in pd.date_range(t0.normalize(), t1.normalize(), freq="D"):
        for hour in (8, 12.5, 19):
            meals.append((day + pd.Timedelta(hours=hour + rng.normal(0, 0.7)), rng.uniform(30, 90)))
    hotel = [(s["hotel1_start"] + pd.Timedelta(minutes=5), 80), (s["hotel1_end"] - pd.Timedelta(hours=4), 50),
             (s["hotel2_start"] - pd.Timedelta(hours=5, minutes=30), 60),
             (s["hotel2_start"] + pd.Timedelta(minutes=5), 80), (s["hotel2_end"] - pd.Timedelta(hours=4), 50)]
    in_hotel = lambda t: s["hotel1_start"] - pd.Timedelta(hours=7) <= t <= s["hotel2_end"]  # noqa: E731
    meals = [m for m in meals if not in_hotel(m[0])] + hotel
    served = [(t.round("min"), g) for t, g in hotel]

    # glucose: baseline random walk + meal excursions, smaller with BPRL
    walk = np.cumsum(rng.normal(0, 1.5, n))
    walk -= pd.Series(walk).rolling(288, min_periods=1, center=True).mean().to_numpy()
    glucose = 125 + walk
    for t, grams in meals:
        k = int((t - t0) / STEP)
        if 0 <= k < n:
            effect = 0.80 if bprl[k] else 1.0
            glucose[k:] += meal_response(np.arange(n - k) * 5.0, 1.6 * grams * effect)[: n - k] * (np.arange(n - k) < 72)
    glucose = np.clip(glucose + rng.normal(0, 6, n), 40, 400).round()

    # CGM: drop a few random gaps
    keep = np.ones(n, bool)
    for _ in range(rng.integers(1, 4)):
        g0 = rng.integers(0, n - 30)
        keep[g0:g0 + rng.integers(3, 30)] = False
    cgm = pd.DataFrame({"time": time[keep] + pd.to_timedelta(rng.integers(0, 60, keep.sum()), unit="s"),
                        "value": glucose[keep]})

    # basal: 5-min rate, suspended when low
    rate = np.where(glucose < 80, 0.0, np.clip(1.0 + (glucose - 120) / 150, 0.2, 3.0) * rng.uniform(0.8, 1.2))
    basal = pd.DataFrame({"time": time, "value": rate.round(3)})

    # automated meal boluses: BPS gives several small doses, BPRL fewer larger ones
    carb_bolus = []
    for t, grams in meals:
        k = int((t - t0) / STEP)
        if not 0 <= k < n:
            continue
        doses = rng.integers(1, 3) if bprl[k] else rng.integers(3, 6)
        total = grams / rng.uniform(8, 14) * (1.1 if bprl[k] else 0.9)
        for j in range(doses):
            carb_bolus.append((t + pd.Timedelta(minutes=(10 if bprl[k] else 20) + 20 * j + float(rng.integers(0, 5))),
                               round(total / doses, 2)))
    carb_bolus = pd.DataFrame(carb_bolus, columns=["time", "value"])

    high = np.flatnonzero(glucose > 250)[::24]
    corr = pd.DataFrame({"time": time[high], "value": rng.uniform(0.5, 2.0, len(high)).round(2)})
    bolus = pd.concat([carb_bolus, corr]).groupby("time", as_index=False)["value"].sum()

    return {"cgm": cgm, "basal_rate": basal, "bolus": bolus, "bolus_carb": carb_bolus,
            "bolus_corr": corr, "carbs": pd.DataFrame(served, columns=["time", "value"])}


def write_diax(record, uid, path):
    data = {"unique_id": str(uid)}
    for key, df in record.items():
        df = df.sort_values("time")
        data[key] = {"time": df["time"].dt.strftime(TIME_FMT).tolist(), "value": df["value"].astype(float).tolist()}
    data["metadata"] = {"unique_id": "synthetic participant",
                        "time": {"unit": "Y-m-d H:M:S", "description": "Local clock time"},
                        "note": "SYNTHETIC DATA - generated by prepare/make_fake_data.py"}
    path.write_text(json.dumps(data))


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--output", type=Path, default=Path("data_example"))
    ap.add_argument("--seed", type=int, default=2025)
    args = ap.parse_args()
    rng = np.random.default_rng(args.seed)
    (args.output / "diax").mkdir(parents=True, exist_ok=True)

    admissions = [schedule(1, "2030-06-04"), schedule(2, "2030-07-09"), schedule(3, "2030-08-06")]
    participants, infusion = [], []
    uid = 900100
    for s in admissions:
        for sequence in ("BPS_BPRL", "BPRL_BPS", "BPS_BPRL", "BPRL_BPS"):
            uid += 1
            write_diax(simulate(rng, s, sequence), uid, args.output / "diax" / f"{uid}.json")
            participants.append(dict(
                id=uid, admission=s["admission"], sequence=sequence,
                age=round(rng.uniform(20, 65), 1), t1d_duration=round(rng.uniform(3, 40), 1),
                bmi=round(rng.uniform(21, 33), 1), hba1c_percent=round(rng.uniform(6.0, 8.5), 1),
                tdi_7day=round(rng.uniform(30, 70), 1),
                gender=rng.choice(["Female", "Male"]), race=rng.choice(["White", "Black or African American", "Asian"]),
                ethnicity=rng.choice(["Not Hispanic or Latino", "Hispanic or Latino"], p=[0.85, 0.15])))
            # one routine and, for some, one non-routine (failure) set change
            infusion.append((uid, s["home1_start"] + pd.Timedelta(days=3, hours=9), 1))
            if rng.random() < 0.4:
                infusion.append((uid, s["home1_start"] + pd.Timedelta(days=float(rng.uniform(1, 13))), 0))

    pd.DataFrame(participants).to_csv(args.output / "participants.csv", index=False)
    adm = pd.DataFrame(admissions)
    for c in adm.columns[1:]:
        adm[c] = adm[c].dt.strftime("%Y-%m-%d %H:%M")
    adm.to_csv(args.output / "admissions.csv", index=False)
    inf = pd.DataFrame(infusion, columns=["id", "datetime", "routine"])
    inf["datetime"] = inf["datetime"].dt.strftime("%Y-%m-%d %H:%M")
    inf.to_csv(args.output / "infusion_set_changes.csv", index=False)
    print(f"wrote {len(participants)} synthetic participants to {args.output}")


if __name__ == "__main__":
    main()
