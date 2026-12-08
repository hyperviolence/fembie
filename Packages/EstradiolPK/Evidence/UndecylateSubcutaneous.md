# EUn subcutaneous experimental model

Model identifier: `fembie/undecylate-subcutaneous/im-k1-90-percent/v1`.

This is an experimental **IM-derived modeling hypothesis**, following the same
fixed depot-rate adjustment used by fembie's EEn SC model. It is not a fitted
EUn SC model, a carrier-specific predictor, or a clinically validated estimate.
The app discloses this limitation in both EUn SC dose-entry flows and model
information. No treatment or dose recommendation follows from these estimates.

## Provenance and parameters

Base equation and IM parameters: Estrannaise commit
[`47198c4e0738849e9ac5b51605a477a5a6a1e814`](https://github.com/WHSAH/estrannaise.js/tree/47198c4e0738849e9ac5b51605a477a5a6a1e814),
[`src/models.js`](https://github.com/WHSAH/estrannaise.js/blob/47198c4e0738849e9ac5b51605a477a5a6a1e814/src/models.js)
(`e2Curve3C`, blob `3214b6e1ad15f6a0ce5036544d77103b1dd6a7ba`) and
[`src/modeldata.js`](https://github.com/WHSAH/estrannaise.js/blob/47198c4e0738849e9ac5b51605a477a5a6a1e814/src/modeldata.js)
(`EUn im`, blob `db8c6f6cd7f633d2f1cf5ace8974f2fa52d76c1d`).
The upstream code/parameters are MIT licensed, copyright (c) 2025 alix.
`LICENSE-Estrannaise.txt` and the app's attribution remain applicable.

| Quantity | EUn IM | Experimental EUn SC |
| --- | --- | --- |
| Scale `d` | 471.5 | 471.5 |
| Depot release `k1` (per day) | 0.01729 | 0.015561 (`0.01729 * 0.9`) |
| Transfer `k2` (per day) | 6.528 | 6.528 |
| Elimination `k3` (per day) | 2.285 | 2.285 |

Only `k1` changes. **The 0.9 multiplier is an assumption**, not a measured EUn
SC coefficient, a confidence bound, or a percentage difference established by
a comparative trial. The [IM evidence note](UndecylateIntramuscular.md) records
the unchanged equation, historical sources, units, and primary-evidence gaps.
Dose is milligrams of ester; output is pg/mL, with an analytic pg/mL/hour derivative.
The [EEn SC note](EnanthateSubcutaneous.md) describes the analogous modeling pattern.

## Indirect route evidence and its limits

- [Sierra-Ramírez et al. (2011)](https://pubmed.ncbi.nlm.nih.gov/22078184/),
  DOI [10.1016/j.contraception.2011.03.014](https://doi.org/10.1016/j.contraception.2011.03.014):
  a route comparison using estradiol cypionate with medroxyprogesterone reports
  similar principal pharmacokinetic measures for SC and IM. It concerns a
  different ester and formulation, not EUn, and does not identify a 0.9 multiplier.
- [Herndon et al. (2023)](https://pubmed.ncbi.nlm.nih.gov/36868378/),
  DOI [10.1016/j.eprac.2023.02.006](https://doi.org/10.1016/j.eprac.2023.02.006):
  retrospective SC/IM estradiol comparison (74 SC, 56 IM) found no significant
  difference in achieved E2 concentrations. Clinical concentration comparisons
  do not measure an EUn SC release rate or establish full-cycle exposure equivalence.
- [Misakian et al. (2025)](https://pmc.ncbi.nlm.nih.gov/articles/PMC12641524/),
  DOI [10.1210/clinem/dgaf015](https://doi.org/10.1210/clinem/dgaf015):
  multicenter retrospective data from 562 people using EV/EC found no significant
  route effect on estradiol concentrations after accounting for timing and dose.
  This is indirect context across other esters, not validation of EUn SC PK.

These studies motivate keeping routes broadly similar in an exploratory model;
they do not establish this hypothesis. No EUn-specific human SC/IM comparison
establishing the chosen multiplier or carrier independence was identified.
Nonsignificance must not be interpreted as proof of pharmacokinetic equivalence.
Full route-study sampling tables were not independently verified for this port;
no exact later-SC-peak claim is inferred from them.

The IM model's gaps are inherited. Full historical primary reports and upstream
fitting inputs were not independently accessible. The
[upstream playground](https://estrannai.se/estrannaise.js/) describes the EUn IM
measurements as ending after two weeks; predictions in the long tail, including
tests at 90–365 days, are mathematical extrapolations rather than independent
human observations. Vehicle, concentration, population, and individual accuracy
are not established. fembie does not record carrier oil, and this hypothesis
must not be represented as valid across oils.

## Distinction from upstream castor-oil SC

The pinned upstream model list separately labels `EUn casubq` as estradiol
undecylate in **castor oil**, subcutaneous, with parameters
`[16.15, 0.046, 0.022, 0.101]`. The upstream playground describes inference
augmenting IM models with sparse self-reported community data (`n=4`) and high
uncertainty. This is a different formulation-specific model, not the generic
route adjustment implemented here. fembie does not select, claim parity with,
or silently apply that fit to generic EUn SC records. Supporting a carrier-specific
fit would require separately scoped formulation selection and provenance work.

## Equation-preserved exposure

The linear three-compartment response sums saved dose contributions, including
old-dose tails; skipped doses contribute nothing and moved doses use actual times.
Keeping `d`, `k2`, and `k3` while reducing `k1` changes the curve shape and tail.
For this equation, total single-dose AUC to infinity is `dose * d / k3`, independent
of `k1` and `k2`: for 1 mg, `206.34573304157547 pg·day/mL`. Therefore the assumed
change preserves total modeled exposure exactly, while finite-window exposure
and peak timing/height can change. This is a mathematical property, not evidence
of equivalent bioavailability or clinical exposure.

## Numerical and application verification

Reference values were obtained by executing pinned upstream `e2Curve3C` with
**modified IM parameters** `[471.5, 0.015561, 6.528, 2.285]`, a 1 mg ester dose,
zero additional initial conditions, and no steady-state mode. They are not
upstream `EUn casubq` reference predictions or clinical measurements.

| Days after dose | Concentration (pg/mL) |
| --- | --- |
| -1 | 0 |
| 0 | 0 |
| 0.25 | 0.7576154923924701 |
| 1 | 2.6869570316604947 |
| 3 | 3.087635987922078 |
| 7 | 2.906234701681139 |
| 14 | 2.606299814791655 |
| 28 | 2.0960979976533958 |
| 60 | 1.2739540894618253 |
| 90 | 0.7987522311210214 |
| 180 | 0.19687338353958334 |

For 4 mg doses at days 0 and 28, concentration at day 35 is
`19.144027010341077` pg/mL. Four 4 mg doses at days 0,28,56,84 give
`27.578913004220382` pg/mL at day 90.

Tests also independently integrate the compartment ODEs with RK4 through 365 days,
compare analytic derivatives with numerical differences, integrate AUC to 1500 days,
and cover superposition, ordering, duplicates, zero/empty/future doses, boundary
behavior, invalid input, and overflow. App tests cover route-specific selection,
provenance, persistent recurring/individual doses, mixed IM/SC histories,
skipped/moved doses, recurrence boundaries, and unsupported-route rejection.
Existing IM parameters and numerical fixtures remain unchanged. These checks
verify implementation of an assumption; they do not establish biological accuracy.
