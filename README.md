# NCT06728059 analysis

Analysis code for clinical trial [NCT06728059](https://clinicaltrials.gov/study/NCT06728059):
AIDANET with the bolus priming system (BPS) versus AIDANET with reinforcement-learning bolus
priming (BPRL), in two phases:

- **At home:** week 1 with BPS, then week 2 with BPRL.
- **Supervised (hotel):** a randomized crossover of two consecutive 18-hour admissions, one per
  system.

Data are read with the public [DIAX](https://github.com/Center-for-Diabetes-Technology/DIAX)
format and MATLAB class. The trial data are not included (see [Data availability](#data-availability)).
`data_example/` holds a synthetic
dataset in the same format so that every script runs end to end. **Results computed from
`data_example/` are meaningless.**

## Data availability

The trial data are not publicly available. Requests for data sharing can be sent to Boris
Kovatchev ([boris@virginia.edu](mailto:boris@virginia.edu)) and will be considered upon
reasonable request.

## Requirements

- MATLAB with the Statistics and Machine Learning Toolbox (`fitlme`, `lillietest`, `ttest`).
  DIAX states R2025a or later.
- DIAX cloned next to this repository, or `DIAX_MATLAB` set to its `utils/matlab` folder:
  ```
  git clone https://github.com/Center-for-Diabetes-Technology/DIAX.git
  git clone https://github.com/Center-for-Diabetes-Technology/NCT06728059-analysis.git
  ```
- Python 3 with pandas and numpy, only for the scripts in `prepare/`.

## Usage

```matlab
cd NCT06728059-analysis
run_all          % Table 1, at-home and supervised analyses on data_example/
```

To analyse other data, point `NCT06728059_DATA` at a folder in the input format below. Keep it
outside the repository, or in `data/`, which git ignores:

```matlab
setenv('NCT06728059_DATA', 'C:\path\to\private\DIAX');
run_all
```

Results are written to `results/<data folder name>/` (ignored by git).

| Script | Outputs |
|---|---|
| `table1_demographics.m` | `table1_demographics.csv` |
| `analysis_home.m` | `home/table_outcomes_{overall,day,night}.csv`, `home/outcomes_*.csv`, `home/figure_week1_vs_week2.png` |
| `analysis_hotel.m` | `hotel/table_outcomes_{overall,day,night}.csv`, `hotel/table_outcomes_overall_all_randomized.csv`, `hotel/outcomes_*.csv`, `hotel/postprandial.csv`, `hotel/postprandial_test.csv`, `hotel/figure_admission.png`, `hotel/figure_postprandial.png` |

`table_outcomes_*` are the outcome tables (per-arm summaries and treatment effects).
`outcomes_*` hold the participant-level values behind them.

## Repository layout

```
run_all.m                 runs the three scripts below
study_config.m            data/DIAX/results paths
table1_demographics.m     baseline characteristics
analysis_home.m           at-home phase
analysis_hotel.m          supervised phase
lib/
  load_study.m            read inputs, apply exclusions, cut the analysis periods
  period_metrics.m        outcomes of one participant-period
  period_table.m          outcomes of all participant-periods (long table)
  outcome_metrics.m       list of reported outcomes and their labels
  outcome_table.m         per-arm summaries and mixed-model treatment effects
  hotel_analysis_population.m   supervised-phase inclusion rule
  meal_windows.m          post-prandial windows of the supervised admissions
  figure_summary.m        thermometer and insulin values for the figures
  plot_compare_clean.m    glucose/insulin profile figure
prepare/
  convert_to_diax.py      raw trial exports -> input format (needs the trial data)
  make_fake_data.py       regenerates data_example/
data_example/             synthetic dataset
```

## Input format

```
<data folder>/
  diax/<id>.json              one DIAX record per participant, whole study
  participants.csv            one row per participant
  admissions.csv              study schedule, one row per admission
  infusion_set_changes.csv    one row per infusion-set change
```

**`diax/<id>.json`**: DIAX JSON with `unique_id` = participant id and timestamps
`YYYY-MM-DD HH:MM:SS` in local clock time. Keys used:

| Key | Unit | Content |
|---|---|---|
| `cgm` | mg/dL | CGM |
| `basal_rate` | U/h | basal delivery rate (DiAs 5-min micro-boluses × 12; 0 during gaps) |
| `bolus` | U | all delivered boluses |
| `bolus_carb` | U | automated meal boluses (BPS or BPRL) |
| `bolus_corr` | U | correction boluses |
| `carbs` | g | meals served during the supervised admissions (meal log) |

**`participants.csv`**: `id, admission, sequence, age, t1d_duration, bmi, hba1c_percent,
tdi_7day, gender, race, ethnicity`. `sequence` is `BPS_BPRL` (BPS on the first supervised
night) or `BPRL_BPS`.

**`admissions.csv`**: `admission, home1_start, home1_end, hotel1_start, hotel1_end,
hotel2_start, hotel2_end, home2_end` (`YYYY-MM-DD HH:MM`, local time).

**`infusion_set_changes.csv`**: `id, datetime, routine`. `routine` is 1 for scheduled changes
and 0 for failure-related changes.

## Analysis definitions

- **Periods.**
  - Week 1 runs from `home1_start` to `home1_end`, and week 2 from `hotel2_end` to `home2_end`.
    Each is 6 noon-to-noon days.
  - The supervised admissions run 18:00–12:00 and are assigned to BPS or BPRL by `sequence`.
- **Exclusions.**
  - Data from 4 h before to 2 h after each non-routine infusion-set change are removed.
  - In the supervised phase, participants of admission 1 randomized to BPRL first are excluded,
    because BPRL did not activate that night (`lib/hotel_analysis_population.m`). The
    `_all_randomized` table keeps them.
- **Evaluability.**
  - At home, a day counts if CGM covers more than 70% of it, and a week counts if at least 70%
    of its 6 days do. Outcomes are averaged over the days that count.
  - A supervised admission counts with more than 16 h of CGM.
- **Outcomes** (`lib/outcome_metrics.m`):
  - Time in 3.9–10.0, 3.9–7.8, >10.0, >13.9, <3.9 and <3.0 mmol/L, and the coefficient of
    variation.
  - Total insulin, automated bolus insulin and the number of automated boluses.
  - Each is computed for three windows: overall, day (06:00–24:00) and night (00:00–06:00).
- **Summaries.** Mean (SD) when a Lilliefors test does not reject normality in at least one
  arm, otherwise median [IQR].
- **Treatment effect.** A linear mixed model with a random intercept per participant:
  - At home: `outcome ~ Treatment + Admission + Age + HbA1c + (1|ID)`.
  - Supervised: `outcome ~ Sequence + Treatment + Admission + Age + HbA1c + (1|ID)`.
  - The estimated treatment difference (ETD) is BPRL − BPS. Its p-value uses Satterthwaite
    degrees of freedom and its 95% CI residual degrees of freedom.
  - Supervised time in range is also tested for non-inferiority: margin −5%, one-sided z test,
    90% CI.
- **Post-prandial (supervised).**
  - Dinner (~18:00) and next-morning breakfast (~08:00) are taken from the meal log.
  - Each window starts 5 min before the meal and lasts 4 h.
  - The % time >10.0 mmol/L is compared between arms with a paired t-test, matched by
    participant and meal.

## Figures

Each figure, drawn by `lib/plot_compare_clean.m`, shows the following:

- **Left:** median (IQR) sensor glucose by time of day for each arm, with stacked basal and
  bolus insulin bars on the right axis.
- **Right:** a thermometer of % time in each glucose range and the mean basal and bolus insulin
  per arm.

In the at-home and admission figures, the thermometer and insulin values are the participant
means of the overall outcome table (`lib/figure_summary.m`); basal is total insulin minus
automated bolus insulin. In the post-prandial figure they are computed from the meal windows.

## Building the inputs from the raw trial exports

`prepare/convert_to_diax.py` builds the input folder from the trial's DiAs Web Monitoring and
REDCap exports. It requires access to the trial data:

```
python prepare/convert_to_diax.py --dwm <DWM folder> --redcap <REDCap per-participant folder> \
    --demographics <BaselineDemographics.csv> --infusion <InfusionSetChanges.csv> \
    --randomization <randomization.csv> [--infusion-extra <extra set changes.csv>] \
    --output <private folder>
```

Device timestamps are converted from UTC with a single offset per participant, taken from the
most recent record of the export. Each record therefore keeps one clock across the 9 March 2025
DST change (admission 1).

`prepare/make_fake_data.py` regenerates `data_example/`.
