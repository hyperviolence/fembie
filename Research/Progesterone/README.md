# Oral progesterone fitting experiment

This standalone, offline research prototype fits nine approximate group-mean
readings from Figure 1 of Levine and Watson (2000). Its scope is **one 100 mg
oral Prometrium dose under fasting conditions, through 24 hours**, in six
postmenopausal women. It is experimental and unvalidated. The offline fitter is separate from the app.
The app reuses its primary fitted shape with additional unvalidated assumptions,
documented under “Experimental app integration” below; estradiol remains separate.
It cannot predict an individual's level or support a clinical recommendation.

## Run and inspect

Python 3.10 or later; standard library only. From the repository root:

```sh
python3 scripts/fit_oral_progesterone.py --output /tmp/progesterone-fit
python3 -m unittest discover -s scripts/tests -v
```

Choose a new output directory; an existing file, directory, or symlink is refused.
The parent must already exist. Outputs are `fit.json` (source metadata, numerical
bounds, parameters, residual metrics, warnings, and baseline sensitivity),
`residuals.csv` (approximate observations and both fitted values), `curve.csv`
(sampled fitted curves), and an original standalone `fit.svg` graph. Generated
curves cover only the observed 0.5–24 h interval. The CSV's many computed digits
are reproducibility output, not measurement precision. No dose, route, repeat-dose,
or extrapolation control is supplied.

The existing CI Python unittest discovery executes the prototype's tests alongside
the simulator helper tests. Tests cover synthetic curve recovery, deterministic
results, degenerate/invalid data and units, nonnegativity, support restrictions,
residual metrics, metadata, SVG escaping, and refusal to overwrite existing paths.

## Source and reading precision

[Levine H, Watson N. *Fertility and Sterility*. 2000;73(3):516–521](https://doi.org/10.1016/S0015-0282(99)00553-1).
[Accessible source PDF](https://www.hormonebalance.org/images/documents/Levine%20Crinone%20vs%20prometrium%20Fert%20Ster%202000.pdf).
Figure 1, printed p.519, supplies the **oral capsule LC-MS open-circle series**.
The subjects fasted at least 10 h before dosing and through 3 h afterward, taking
the capsule with 200 mL water. The oral arm comprised six healthy postmenopausal
women, ages 50–58, on stable estrogen therapy for at least three months.

`observations.csv` contains manually digitized approximate group means rounded
to 0.1 ng/mL. Estimated visual reading uncertainties are ±0.2 ng/mL at early
overlapping markers and ±0.1 ng/mL at later markers. They describe figure-reading
uncertainty, **not biological SD/SEM, confidence limits, or assay precision**.
No biological error bars were extracted or fitted. The LC-MS minimum detectable
concentration reported in the paper is 0.1 ng/mL; it does not establish accuracy
or quantitation precision below 0.1 ng/mL. These are not participant-level data.

The predose marker is obscured and is omitted. The 48 h point is also obscured;
36, 72, and 96 h readings are outside this prototype's scope and excluded. No
intermediate observations were invented. `source.json` preserves the citation,
source coordinates/reading method, uncertainty, cohort, assay, fasting context,
exclusions, source PDF hash, and unresolved limitations. No paper PDF or rendered
figure is committed. No open source-data license was verified; the CSV contains
attributed original numerical readings, and the graph is drawn from those readings.

Table 1 reports mean individual oral Cmax 2.20 ± 3.06 ng/mL and Tmax
1.0 ± 0.41 h, while a comparison paragraph gives LC-MS peak 2.43 ± 5.01 ng/mL.
That internal discrepancy remains unresolved. Means of individual peaks/times
need not equal the peak/time of a group-mean figure. These summaries and the
reported AUC are **reference metadata only, never fitted observations or targets**.
The reviewed article does not explicitly settle baseline correction of Table 1 AUC.

## Equation and baseline assumptions

For time `t` in hours, the phenomenological shape is:

```text
C(t) = B + S × (exp(-r_slow × t) − exp(-r_fast × t))
S ≥ 0; 0 < r_slow < r_fast; C in ng/mL; rates in h⁻¹
```

`B = 0.3 ng/mL` is an **assumed fixed rounded scenario**, not measured predose
baseline and not a conservative bound. A separately refitted `B = 0.2 ng/mL`
scenario shows sensitivity to that assumption. Late values do not prove a constant
endogenous baseline. The scenarios are not a confidence interval.

The two ordered rates describe curve shape. Neither can be uniquely assigned to
absorption or elimination from these data: swapped biological interpretations
and scale adjustment can give the same shape (flip-flop ambiguity). No half-life,
bioavailability, or clinically meaningful absorption/elimination estimate is claimed.

Unweighted least squares is used without treating digitization ranges as statistical
weights. For each rate pair, nonnegative scale is solved analytically. A fixed
49×49 log grid followed by deterministic coordinate refinement from its eight best
starts searches slow rates 0.01–20 h⁻¹ and fast rates 0.0101–40 h⁻¹, with a minimum
fast/slow ratio of 1.01. These are numerical search bounds, not physiological
priors. The ratio protects against a singular equal-rate parameterization. Bounds,
method, and active-boundary warnings are exported. The search does not prove a
unique or global optimum. Scale is a fitted amplitude, not a dose multiplier.

## Result and limitations

For the committed readings, the 0.3 scenario has RMSE about **0.225 ng/mL** and
maximum absolute residual about **0.506 ng/mL**. The 0.2 scenario has RMSE about
**0.215 ng/mL** and maximum residual about **0.469 ng/mL**. Both fits reach the
rate-separation boundary: separate rates and the large compensating scale are
unstable and should not receive biological interpretations.

The early shape fits poorly: at 0.5 h the primary curve predicts about 1.206 ng/mL
against the approximate 0.7 ng/mL reading, a discrepancy exceeding that point's
±0.2 ng/mL visual reading uncertainty. This is a fit diagnostic, not clinical or
statistical inference. A single no-lag difference of exponentials cannot describe
the observed rapid rise well. This experiment documents a limited hypothesis,
not an accepted progesterone model; observations are not adjusted to improve fit.

The offline experiment supplies no clinical confidence band, independent validation, individual variability
model, food-effect model, arbitrary dose scaling, repeated-dose/superposition model,
rectal inference, or extrapolation. These limitations persist even if a numerical
fit reproduces selected source values.

## Experimental app integration

The app offers an optional **oral micronized progesterone** regimen and standalone
oral doses. It reuses the primary fitted shape above, with explicitly new,
unvalidated assumptions: dose-proportional amplitude (`dose mg / 100`), linear
superposition of administrations, and causal extrapolation of the same exponential
shape from dosing time through its asymptotic tail. These assumptions are not
established by the study or the offline fitter. The app does not silently truncate
the tail at 24 h; values before 0.5 h and after 24 h are extrapolations. The baseline
0.3 ng/mL is assumed and added **once across all progesterone regimens**, never per
dose. Food effects, metabolism saturation, individual variability, and route
substitution are not modeled. The app warning calls this an approximation of an
approximation. No target range, clinical benefit, or dosing recommendation follows.

The 15-minute chart grid includes now, actual dose times and model peak landmarks;
very long detail histories use a bounded coarser regular grid while retaining these
landmarks. Rendering thins regular samples while always preserving every administration's
dose time, 0.5 h rise, analytic peak, 2 h and 4 h decay, and 8 h tail landmarks, so old narrow peaks remain visible.
The combined P4 history is capped at 10,000 administrations to bound work. Skipped doses are omitted, moved doses use their actual time, and
untouched past doses are assumed taken. Future doses are projected as scheduled.
Fixed elapsed-hour intervals retain the existing scheduling semantics across DST.

Progesterone has its own Levels graph directly below estradiol, white in dark
appearance and black in light appearance. Its native concentration axis, selection,
and accessibility values use ng/mL. The Wellbeing mapping control applies to both
graphs, placing check-ins at their recorded times on an independent 0–10 scale;
detailed graphs retain metric filters. E2 retains its separate pg/mL graph. E2
calibration, derivative charts, and E2 turning-point alerts exclude progesterone completely.

Legacy files without a substance discriminator remain estradiol. Mixed/P4 exports
use format 2; new imports accept formats 1 and 2. iCloud snapshots containing P4
raise a sticky compatibility fence to version 2, retained after P4 deletion and
repository restart. Older apps reject version 2 instead of silently dropping the
new substance metadata. Update fembie on all syncing devices before adding P4.
No original study PDF or figure image is included.
