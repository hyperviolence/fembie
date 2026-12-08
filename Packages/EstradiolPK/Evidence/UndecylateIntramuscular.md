# EUn intramuscular model

Model identifier: `estrannaise/undecylate-intramuscular/v1`.

This is a numerical port of the fixed Estrannaise intramuscular estradiol
undecylate response. Numerical agreement with that implementation is not
clinical validation or an individualized blood-test prediction.

## Source and license

Pinned upstream commit:
[`47198c4e0738849e9ac5b51605a477a5a6a1e814`](https://github.com/WHSAH/estrannaise.js/tree/47198c4e0738849e9ac5b51605a477a5a6a1e814).

- [`src/models.js`](https://github.com/WHSAH/estrannaise.js/blob/47198c4e0738849e9ac5b51605a477a5a6a1e814/src/models.js):
  `PKFunctions()["EUn im"]` calls `e2Curve3C`; Git blob
  `3214b6e1ad15f6a0ce5036544d77103b1dd6a7ba`.
- [`src/modeldata.js`](https://github.com/WHSAH/estrannaise.js/blob/47198c4e0738849e9ac5b51605a477a5a6a1e814/src/modeldata.js):
  `modelList` explicitly identifies EUn IM; `PKParameters["EUn im"]` supplies
  the fixed parameters; Git blob `db8c6f6cd7f633d2f1cf5ace8974f2fa52d76c1d`.
- [MIT license](https://github.com/WHSAH/estrannaise.js/blob/47198c4e0738849e9ac5b51605a477a5a6a1e814/LICENSE),
  copyright (c) 2025 alix. The notice remains in `LICENSE-Estrannaise.txt`
  and the app's model attribution.

## Equation and units

Parameters `[d, k1, k2, k3] = [471.5, 0.01729, 6.528, 2.285]`.
Dose `D` is **milligrams of ester**, elapsed time `t` is days, rates are
inverse days, and concentration is pg/mL. The scale `d` is an upstream fitted
coefficient; it is not a dose recommendation or a milligram conversion factor.

For `t > 0`, the single-dose response is:

```text
A = 1 / ((k1 - k2) * (k1 - k3))
B = -1 / ((k1 - k2) * (k2 - k3))
C = 1 / ((k1 - k3) * (k2 - k3))
E2(t) = D * d * k1 * k2 * (A*exp(-k1*t) + B*exp(-k2*t) + C*exp(-k3*t))
```

The contribution is zero before and at the administration time. The analytic
rate of change differentiates each exponential and divides the result by 24
to produce pg/mL/hour. Predictions sum contributions from saved and projected
administrations, including old doses with a remaining long tail. Skipped doses
contribute nothing, and moved doses use their actual administration times.

Only this fixed distinct-rate parameter set is exposed. The implementation
does not support arbitrary coefficients, fit new parameters, assume treatment
has reached steady state, add an endogenous baseline, or render uncertainty
bands. The app's separate lab calibration remains an optional adjustment.

## Evidence and limits

The [upstream references](https://estrannai.se/docs/refs/) list these EUn sources:

- Geppert, G. (1975), *Untersuchungen zur Pharmakokinetik von Östradiol-17 beta,
  Östradiol-Benzoat, Östradiol-Valerianat und Östradiol-Undezylat bei der Frau*.
- Vermeulen, A. (1975), *Longacting Steroid Preparations*, Acta Clinica Belgica
  30(1), 48–55; [DOI](https://doi.org/10.1080/17843286.1975.11716973).

A [bibliographic abstract for Leyendecker, Geppert, Nocke and Ufer (1975)](https://hero.epa.gov/reference/1300519/)
(PMID 1150068) describes estradiol and esters administered intravenously and
intramuscularly to postmenopausal and surgically castrated women, doses equivalent
to 20 mg free estradiol, and serum measurement using radioimmunoassay. This is
context for the historical research, not proof that this abstract's study alone
produced the upstream coefficients.

The complete primary reports and upstream fitting inputs were not independently
accessible during this port. Exact formulation/vehicle, sample sizes, sampling
times, assay details beyond that abstract, and the mapping from individual
studies to the fitted coefficients have not been independently established here.
The [upstream mathematical description](https://estrannai.se/docs/ingredients/)
explains the compartment equations and inference approach, but does not close
those provenance or clinical-validation gaps.

This model therefore preserves upstream assumptions and limitations. It does
not establish accuracy across vehicles, concentrations, populations, or
individuals, and extrapolating its linear dose response or long tail is not
independent clinical evidence. The historical populations are not a validation
cohort for all people using fembie.

This model supports **IM only**. Its coefficients are unchanged by the separate
[experimental EUn SC adaptation](UndecylateSubcutaneous.md), which uses an
explicit IM-derived assumption rather than upstream's separate `EUn casubq` fit.
Unsupported routes remain stored as recorded and produce an unavailable-model
state until a supported route is explicitly selected.

The app retains the existing `eun` key and legacy spelling
`Estradiol Undecyclate (EUn)` in persisted ester names for data compatibility.
The scientific model name here uses *undecylate*. No saved strings are migrated.

## Numerical verification

Swift package tests compare against values obtained by executing the unmodified
`e2Curve3C` function from the pinned source with the pinned `EUn im` parameters,
zero additional initial conditions, no steady-state mode, and a 1 mg ester dose.

| Days after dose | Concentration (pg/mL) |
| --- | --- |
| -1 | 0 |
| 0 | 0 |
| 0.25 | 0.8416512862000524 |
| 1 | 2.9825942813761674 |
| 3 | 3.41643825605991 |
| 7 | 3.1935831137460178 |
| 14 | 2.829538758376117 |
| 28 | 2.221213605070991 |
| 60 | 1.2773322399690965 |
| 90 | 0.760388125560023 |
| 180 | 0.16040935143471677 |

Summing the same upstream function for 4 mg at days 0 and 28 gives
`20.646379032454753` pg/mL at day 35. Four 4 mg doses at days 0, 28, 56,
and 84 give `28.98365757069841` pg/mL at day 90.

Tests also independently compare the derivative with finite differences in
hours; verify superposition, ordering, duplicate administrations, empty/future
history, zero-time behavior, invalid inputs, and finite-result checks; and
exercise app route selection, persistence, mixed-model sums, and skipped/moved
doses. These checks verify software behavior, not clinical accuracy.
