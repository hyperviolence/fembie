# EV subcutaneous experimental approximation

Model identifier: `fembie/valerate-subcutaneous/im-k1-90-percent/v1`.

This is **an approximation of an approximation**: an experimental adaptation of
an IM mathematical fit with an assumed 10% lower depot release rate. It is not
fitted to EV SC pharmacokinetic data or clinically validated. Carrier oil is not
accounted for. Both recurring and individual EV SC dose-entry flows disclose
these limitations before saving; model information retains the disclaimer.

## Provenance and parameters

The equation and base EV IM coefficients come from Estrannaise commit
[`47198c4e0738849e9ac5b51605a477a5a6a1e814`](https://github.com/WHSAH/estrannaise.js/tree/47198c4e0738849e9ac5b51605a477a5a6a1e814),
[`src/models.js`](https://github.com/WHSAH/estrannaise.js/blob/47198c4e0738849e9ac5b51605a477a5a6a1e814/src/models.js)
(`e2Curve3C`) and
[`src/modeldata.js`](https://github.com/WHSAH/estrannaise.js/blob/47198c4e0738849e9ac5b51605a477a5a6a1e814/src/modeldata.js)
(`EV im`). That source has no EV SC parameter set. This model does not claim
parity with an upstream EV SC fit. The MIT license, copyright (c) 2025 alix,
is retained in `LICENSE-Estrannaise.txt` and the app attribution.

| Quantity | EV IM | Experimental EV SC |
| --- | --- | --- |
| Scale `d` | 478 | 478 |
| Depot release `k1` (per day) | 0.236 | 0.2124 (`0.236 * 0.9`) |
| Transfer `k2` (per day) | 4.85 | 4.85 |
| Elimination `k3` (per day) | 1.24 | 1.24 |

Dose is milligrams of ester; concentration is pg/mL. Elapsed time is days and
the analytic derivative is converted from pg/mL/day to pg/mL/hour. The fixed,
distinct rates use the same three-compartment equation as
[EV IM](ValerateIntramuscular.md), with linear superposition of actual dose times.
No endogenous baseline or steady-state assumption is added.

**The 0.9 multiplier is provisional, not measured.** It follows the exploratory
pattern used for [EEn SC](EnanthateSubcutaneous.md) and
[EUn SC](UndecylateSubcutaneous.md), whose multipliers are also assumptions.
Those precedents do not establish an EV-specific rate. A slower EV SC depot,
unchanged bioavailability, and unchanged downstream rates are hypotheses.

## Primary evidence and limits

| Study | Relevant evidence | What it cannot establish |
| --- | --- | --- |
| [Oriowo et al. (1980)](https://pubmed.ncbi.nlm.nih.gov/7389356/) | Human IM estradiol ester comparison, including 5 mg EV in 1 mL arachis oil. | IM evidence is not an EV SC fit or proof of carrier independence. |
| [Moreau et al. (2025)](https://pmc.ncbi.nlm.nih.gov/articles/PMC12699272/), DOI 10.1210/jendso/bvaf192 | Retrospective SC EV versus oral estradiol cohorts (25 versus 20); paired injection-window measurements in only five participants. | No IM comparator, complete concentration-time profiles, or fitted EV SC depot coefficient. |
| [Misakian et al. (2025)](https://pmc.ncbi.nlm.nih.gov/articles/PMC12641524/), DOI 10.1210/clinem/dgaf015 | Multicenter retrospective EV/EC data; injection timing and dose influence measured concentrations. | Explicitly not a PK investigation; samples clustered around days 3–4 do not identify a route-specific release constant or full-cycle exposure. |
| [Poage et al. (2026)](https://www.mdpi.com/2226-4787/14/1/13), DOI 10.3390/pharmacy14010013 | EV-only retrospective comparison (51 SC, 19 IM). | Unstandardized sampling and dose records not contemporaneous with concentrations prevent fitting a comparative PK curve. |

These studies provide clinical context for SC EV use; they do not establish a
10% absorption-rate reduction, route equivalence, or a validated concentration
prediction for an individual. Nonsignificant route differences are not evidence
of pharmacokinetic equivalence. The EEn note's Sierra-Ramírez comparison concerns
cypionate with medroxyprogesterone, not EV; it supplies no numerical EV SC rate.

The IM model's fitting uncertainty is inherited. No new parameter estimation
was performed from these papers. Population, assay, timing, dose, vehicle, and
individual differences limit transfer between studies and app predictions.
The app does not collect oil type or concentration, so no carrier-specific
accuracy is claimed. Long-tail numerical tests are mathematical extrapolations,
not independent observations. Predictions do not provide dose recommendations.

## Equation and numerical verification

The compartment ODE is `D'=-k1*D`, `S'=k1*D-k2*S`,
`E'=k2*S-k3*E`, with initial `D=dose`, `S=E=0` and output `d*E`.
Keeping `d` and `k3` fixed preserves infinite modeled single-dose AUC,
`dose*d/k3`: for 1 mg, `385.48387096774195 pg·day/mL`.
Changing `k1` changes peak timing, height, and finite-window exposure. The AUC
identity is a property of the equation, not proof of equal human exposure.

Independent fixtures were generated with Python Decimal at 50-digit precision
using a Taylor matrix-exponential solution of the ODE in steps no larger than
0.1 day (69 terms per step), without the production closed-form coefficients.
These are predictions of the stated assumption, not clinical measurements.

| Days after 1 mg dose | Concentration (pg/mL) |
| --- | --- |
| -1 | 0 |
| 0 | 0 |
| 0.25 | 9.374792419227536 |
| 1 | 45.371288861805375 |
| 3 | 51.4186879874904 |
| 7 | 23.33878002086182 |
| 14 | 5.281878149869123 |
| 28 | 0.2700042634721358 |
| 60 | 0.00030168789674137053 |
| 90 | 0.0000005155056726029606 |

For 4 mg doses at days 0 and 7, day 10 concentration is
`255.08375098376243 pg/mL`; doses at days 0,7,14,21 produce
`268.7812207801289 pg/mL` at day 24.

Tests also independently integrate the ODE with RK4, compare the analytic
derivative with finite differences, integrate AUC, and cover causality,
near-zero boundaries, superposition, ordering, duplicate/empty/zero/future
inputs, invalid dates/doses, and overflow. App tests cover route provenance,
recurring/individual persistence, export/import, editing, mixed IM/SC history,
skipped/moved doses, recurrence boundaries, unsupported routes, and disclaimer
eligibility. The EV IM model and numerical fixtures remain unchanged.
