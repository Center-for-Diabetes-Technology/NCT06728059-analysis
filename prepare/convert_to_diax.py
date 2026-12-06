#!/usr/bin/env python3
"""Convert the raw NCT06728059 exports into the inputs of this repository.

This is the only step that touches identifiable study data and it is not
needed to run the analysis on the example data. It reads

  * one DiAs Web Monitoring (DWM) export per participant
    (Export_Data_Subject_<id>_*.csv, column names on the 2nd line),
  * one REDCap long-format export per participant (<id>_*.csv) for the
    supervised-admission meal log,
  * the REDCap baseline demographics and infusion-set-change exports,
  * a randomization file (id, sequence) where sequence is A (BPS first) or
    B (BPRL first),
  * optionally, non-routine infusion-set changes missing from the REDCap
    export (id, datetime as YYYY-MM-DD HH:MM),

and writes, in --output,

  diax/<id>.json              one DIAX record per participant
  participants.csv            id, admission, sequence, baseline characteristics
  admissions.csv              study schedule per admission (local clock time)
  infusion_set_changes.csv    id, datetime (local), routine (1/0)

DIAX keys written: cgm (mg/dL), basal_rate (U/h), bolus (U, all boluses),
bolus_carb (U, automated meal boluses), bolus_corr (U, correction boluses),
carbs (g, meals served during the supervised admissions). Device timestamps are
UTC; each export is converted to local time with a single offset, that of its
most recent record.

Example
-------
python prepare/convert_to_diax.py \
    --dwm <raw>/DWM \
    --redcap <raw>/Redcap/redcap_no_PHI_raw \
    --demographics <raw>/Redcap/AIDANET_BPS_RL_BaselineDemographics_DATA_2025-07-01.csv \
    --infusion <raw>/Redcap/AIDANET_BPS_RL_InfusionSetChanges_DATA_2025-07-01.csv \
    --randomization <raw>/randomization.csv \
    --infusion-extra <raw>/infusion_set_changes_extra.csv \
    --output <private folder>
"""
import argparse
import json
from pathlib import Path

import pandas as pd

TIME_FMT = "%Y-%m-%d %H:%M:%S"

# Study schedule (local clock time). Week 1 runs home1_start -> hotel1_start's
# morning (12:00), week 2 runs hotel2_end -> home2_end.
ADMISSIONS = pd.DataFrame(
    [
        (1, "2025-02-25 12:00", "2025-03-03 12:00", "2025-03-03 18:00", "2025-03-04 12:00",
         "2025-03-04 18:00", "2025-03-05 12:00", "2025-03-11 12:00"),
        (2, "2025-04-08 12:00", "2025-04-14 12:00", "2025-04-14 18:00", "2025-04-15 12:00",
         "2025-04-15 18:00", "2025-04-16 12:00", "2025-04-22 12:00"),
        (3, "2025-04-29 12:00", "2025-05-05 12:00", "2025-05-05 18:00", "2025-05-06 12:00",
         "2025-05-06 18:00", "2025-05-07 12:00", "2025-05-13 12:00"),
    ],
    columns=["admission", "home1_start", "home1_end", "hotel1_start", "hotel1_end",
             "hotel2_start", "hotel2_end", "home2_end"],
)

GENDER = {1: "Female", 2: "Male", 3: "Other", 4: "Prefer not to answer"}
RACE = {1: "American Indian or Alaska Native", 2: "Asian", 3: "Black or African American",
        4: "White", 5: "Native Hawaiian or Other Pacific Islander", 6: "Other",
        7: "Prefer not to answer"}
ETHNICITY = {1: "Hispanic or Latino", 2: "Not Hispanic or Latino"}
SEQUENCE = {"A": "BPS_BPRL", "B": "BPRL_BPS"}


# --------------------------------------------------------------------------- DWM
def _to_local(utc, offset):
    """UTC timestamps -> local clock time, with one offset for the whole export."""
    return pd.to_datetime(utc, errors="coerce") + offset


def _events(df, time_col, value_col, id_col=None):
    """Delivered boluses: drop empty/zero rows, de-duplicate by record id, sum per timestamp."""
    ev = df[[time_col, value_col] + ([id_col] if id_col else [])].dropna(subset=[time_col, value_col])
    ev = ev[ev[value_col] != 0]
    if id_col:
        ev = ev.drop_duplicates(subset=id_col)
    return ev.groupby(time_col, as_index=False)[value_col].sum().rename(
        columns={time_col: "time", value_col: "value"})


def read_dwm(path):
    raw = pd.read_csv(path, header=1, low_memory=False)

    # Local time = UTC + the Local-UTC offset of the first row of the export (its
    # most recent record), applied to the whole file. This is deliberate: one
    # clock is kept per participant across the study, including across a DST
    # change.
    offset = (pd.to_datetime(raw["CGM Local Datetime"].iloc[0])
              - pd.to_datetime(raw["CGM Datetime (UTC)"].iloc[0]))

    out = {}

    # CGM
    cgm = pd.DataFrame({"time": _to_local(raw["CGM Datetime (UTC)"], offset),
                        "value": pd.to_numeric(raw["CGM Value (mg/dL)"], errors="coerce")})
    cgm = cgm.dropna()
    cgm = cgm[cgm["value"] > 0].sort_values("time").drop_duplicates("time")
    out["cgm"] = cgm

    # Basal: DiAs delivers basal as 5-min micro-boluses (U). Rate = U * 12 (U/h);
    # a gap longer than 7.5 min means no delivery, so the rate drops to 0 five
    # minutes after the last micro-bolus before the gap.
    b = pd.DataFrame({"time": _to_local(raw["Basal Bolus Delivered Datetime (UTC)"], offset),
                      "units": pd.to_numeric(raw["Basal Bolus Delivered Value (U)"], errors="coerce")})
    b = b.dropna(subset=["time"]).sort_values("time", kind="stable").reset_index(drop=True)
    gap_after = b["time"].shift(-1) - b["time"] > pd.Timedelta(minutes=7.5)
    zeros = pd.DataFrame({"time": b.loc[gap_after, "time"] + pd.Timedelta(minutes=5), "units": 0.0})
    b = pd.concat([b, zeros]).sort_values("time", kind="stable")
    b = b.dropna(subset=["units"]).drop_duplicates("time")
    out["basal_rate"] = pd.DataFrame({"time": b["time"], "value": b["units"] * 12.0})

    # Boluses
    meal = raw.assign(t=_to_local(raw["Meal Bolus Delivered Datetime (UTC)"], offset))
    corr = raw.assign(t=_to_local(raw["Correction Bolus Delivered Datetime (UTC)"], offset))
    meal = _events(meal, "t", "Meal Bolus Delivered Value (U)", "Meal Bolus external ID")
    corr = _events(corr, "t", "Correction Bolus Delivered Value (U)", "Correction Bolus external ID")
    out["bolus_carb"] = meal
    out["bolus_corr"] = corr
    out["bolus"] = pd.concat([meal, corr]).groupby("time", as_index=False)["value"].sum()
    return out


# ------------------------------------------------------------------------ REDCap
def read_redcap_meals(path):
    """Meal start time and actual carbs of each supervised-admission meal."""
    rc = pd.read_csv(path, dtype=str)
    rc = rc[rc["field_name"].str.contains("dinner|lunch|bfast", na=False)]
    rows = []
    for _, r in rc[rc["field_name"].str.endswith("_meal_start")].iterrows():
        prefix = r["field_name"][: -len("_meal_start")]
        carbs = rc[(rc["field_name"] == prefix + "_actual_carbs")
                   & (rc["redcap_event_name"] == r["redcap_event_name"])]
        if carbs.empty:
            continue
        rows.append((pd.to_datetime(r["value"]), pd.to_numeric(carbs["value"].iloc[0], errors="coerce")))
    meals = pd.DataFrame(rows, columns=["time", "value"])
    missing = meals["value"].isna().sum()
    if missing:
        print(f"  {path.name}: {missing} meal(s) without carbohydrate amount dropped")
    return meals.dropna().sort_values("time")


def assign_admission(record):
    """Admission whose schedule contains the middle of the participant's record."""
    times = pd.concat([v["time"] for v in record.values() if len(v)])
    mid = times.min() + (times.max() - times.min()) / 2
    for _, a in ADMISSIONS.iterrows():
        if pd.Timestamp(a["home1_start"]) <= mid <= pd.Timestamp(a["home2_end"]):
            return int(a["admission"])
    return None


# -------------------------------------------------------------------------- I/O
def write_diax(record, uid, path):
    data = {"unique_id": str(uid)}
    for key, df in record.items():
        if len(df):
            data[key] = {"time": df["time"].dt.strftime(TIME_FMT).tolist(),
                         "value": [round(float(v), 4) for v in df["value"]]}
    data["metadata"] = {
        "unique_id": "study participant identifier",
        "time": {"unit": "Y-m-d H:M:S", "description": "Local clock time (one UTC offset per participant)"},
        "cgm": {"unit": "mg/dL", "description": "Continuous glucose monitor", "device": "Dexcom G6"},
        "basal_rate": {"unit": "U/h", "description": "Basal delivery rate (5-min micro-boluses x 12)"},
        "bolus": {"unit": "U", "description": "All delivered boluses (automated meal + correction)"},
        "bolus_carb": {"unit": "U", "description": "Automated meal boluses (BPS or BPRL)"},
        "bolus_corr": {"unit": "U", "description": "Correction boluses"},
        "carbs": {"unit": "g", "description": "Meals served during supervised admissions (REDCap)"},
    }
    path.write_text(json.dumps(data))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--dwm", required=True, type=Path)
    ap.add_argument("--redcap", required=True, type=Path)
    ap.add_argument("--demographics", required=True, type=Path)
    ap.add_argument("--infusion", required=True, type=Path)
    ap.add_argument("--randomization", required=True, type=Path)
    ap.add_argument("--infusion-extra", type=Path,
                    help="non-routine set changes documented in the study notes but not in REDCap")
    ap.add_argument("--output", required=True, type=Path)
    args = ap.parse_args()

    (args.output / "diax").mkdir(parents=True, exist_ok=True)
    rand = pd.read_csv(args.randomization)
    demo = pd.read_csv(args.demographics)

    participants = []
    for _, r in rand.iterrows():
        uid = int(r["id"])
        files = sorted(args.dwm.rglob(f"Export_Data_Subject_{uid}*.csv"), key=lambda p: p.stat().st_size)
        if not files:
            print(f"{uid}: no DWM export, skipped")
            continue
        record = read_dwm(files[-1])  # largest export of the participant

        rc_files = sorted(args.redcap.rglob(f"{uid}*.csv"))
        record["carbs"] = read_redcap_meals(rc_files[0]) if rc_files else pd.DataFrame(columns=["time", "value"])

        admission = assign_admission(record)
        if admission is None:
            print(f"{uid}: record outside every admission window, skipped")
            continue
        write_diax(record, uid, args.output / "diax" / f"{uid}.json")

        d = demo[demo["pi_pid"] == uid].iloc[0]
        participants.append({
            "id": uid, "admission": admission, "sequence": SEQUENCE[r["sequence"]],
            "age": d["sci_age"], "t1d_duration": d["mh_t1d_dur"], "bmi": d["pe_bmi_calculated"],
            "hba1c_percent": d["lab_values_a1c"], "tdi_7day": d["TDI_7_Day"],
            "gender": GENDER.get(d["dd_gender"], ""), "race": RACE.get(d["dd_race"], ""),
            "ethnicity": ETHNICITY.get(d["dd_ethnicity"], ""),
        })
        n_days = (record["cgm"]["time"].max() - record["cgm"]["time"].min()).total_seconds() / 86400
        print(f"{uid}: admission {admission}, {len(record['cgm'])} CGM over {n_days:.1f} d, "
              f"{len(record['bolus_carb'])} meal boluses, {len(record['carbs'])} meals")

    pd.DataFrame(participants).sort_values("id").to_csv(args.output / "participants.csv", index=False)
    ADMISSIONS.to_csv(args.output / "admissions.csv", index=False)

    inf = pd.read_csv(args.infusion)
    inf = pd.DataFrame({"id": inf["pi_pid"].astype(int),
                        "datetime": pd.to_datetime(inf["inf_date"], format="%m/%d/%Y %H:%M"),
                        "routine": inf["inf_routine"].astype(int)})
    if args.infusion_extra:
        extra = pd.read_csv(args.infusion_extra)
        extra = pd.DataFrame({"id": extra["id"].astype(int),
                              "datetime": pd.to_datetime(extra["datetime"], format="%Y-%m-%d %H:%M"),
                              "routine": 0})
        inf = pd.concat([inf, extra])
    inf = inf.sort_values(["id", "datetime"])
    inf["datetime"] = inf["datetime"].dt.strftime("%Y-%m-%d %H:%M")
    inf.to_csv(args.output / "infusion_set_changes.csv", index=False)
    print(f"wrote {len(participants)} participants to {args.output}")


if __name__ == "__main__":
    main()
