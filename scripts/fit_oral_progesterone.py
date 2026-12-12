#!/usr/bin/env python3
"""Offline phenomenological fit of digitized single-dose oral progesterone means.

Python standard library only. This module has no production app integration.
The two rates describe shape, not identifiable absorption/elimination biology.
"""

import argparse
import csv
from html import escape
import json
import math
from pathlib import Path
import sys


ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "Research" / "Progesterone"
WARNING = "EXPERIMENTAL / UNVALIDATED — research fit, not individual or clinical prediction"
# Bounds are numerical search choices in inverse hours, not physiological priors.
SLOW_BOUNDS = (0.01, 20.0)
FAST_BOUNDS = (0.0101, 40.0)
MIN_RATIO = 1.01


def validate_observations(observations):
    """Require distinct finite times within the prototype's supported 0–24 h."""
    if len(observations) < 3:
        raise ValueError("At least three observations are required")
    times = []
    for time, value in observations:
        if not math.isfinite(time) or not 0 <= time <= 24:
            raise ValueError("Times must be finite hours within 0–24")
        if not math.isfinite(value) or value < 0:
            raise ValueError("Concentrations must be finite nonnegative ng/mL")
        times.append(time)
    if times != sorted(set(times)):
        raise ValueError("Observation times must be strictly increasing and distinct")


def read_observations(path):
    """Read explicit hour/ng/mL columns; never infer or convert unknown units."""
    with Path(path).open(newline="") as handle:
        rows = list(csv.DictReader(handle))
    try:
        observations = [(float(row["time_hours"]),
                         float(row["approximate_concentration_ng_per_mL"])) for row in rows]
    except (KeyError, TypeError, ValueError) as error:
        raise ValueError("CSV requires time_hours and approximate_concentration_ng_per_mL") from error
    validate_observations(observations)
    return observations


def shape(time, slow, fast):
    """Stable nonnegative difference of exponentials for ordered positive rates."""
    return math.exp(-slow * time) * -math.expm1(-(fast - slow) * time)


def predict(time, parameters):
    """Evaluate only inside the fitted observations' time support."""
    if not math.isfinite(time) or not parameters["support_hours"][0] <= time <= parameters["support_hours"][1]:
        raise ValueError("Prediction outside observed time support is not supported")
    return parameters["baseline_ng_per_mL"] + parameters["scale_ng_per_mL"] * shape(
        time, parameters["slow_rate_per_hour"], parameters["fast_rate_per_hour"])


def fit(observations, baseline):
    """Deterministic bounded search; solve nonnegative scale analytically per pair.

    Search a 49×49 log grid, then refine the eight best starts by coordinate
    pattern search. The minimum rate ratio prevents a numerically singular pair;
    reaching it indicates that the data do not resolve two separate rates.
    No guarantee of a unique/global optimum or statistical inference is made.
    """
    validate_observations(observations)
    if not math.isfinite(baseline) or baseline < 0:
        raise ValueError("Fixed assumed baseline must be finite and nonnegative")
    if max(value for _, value in observations) <= baseline:
        raise ValueError("No positive signal above the assumed baseline; rates are unidentifiable")
    if max(value for _, value in observations) - min(value for _, value in observations) < 1e-12:
        raise ValueError("Constant data cannot identify a transient curve")
    low = tuple(math.log(bounds[0]) for bounds in (SLOW_BOUNDS, FAST_BOUNDS))
    high = tuple(math.log(bounds[1]) for bounds in (SLOW_BOUNDS, FAST_BOUNDS))

    def candidate(x, y):
        slow, fast = math.exp(x), math.exp(y)
        if fast < slow * MIN_RATIO:
            return (math.inf, x, y, 0.0)
        basis = [shape(t, slow, fast) for t, _ in observations]
        denominator = sum(v*v for v in basis)
        scale = max(0.0, sum(v*(c-baseline) for v, (_, c) in zip(basis, observations)) / denominator) if denominator else 0.0
        sse = sum((baseline + scale*v-c)**2 for v, (_, c) in zip(basis, observations))
        return (sse, x, y, scale)

    grid = sorted(candidate(low[0]+(high[0]-low[0])*i/48,
                            low[1]+(high[1]-low[1])*j/48)
                  for i in range(49) for j in range(49))
    refined = []
    for current in grid[:8]:
        step = max(high[k]-low[k] for k in (0, 1))/48
        for _ in range(160):
            options = [current]
            for dx, dy in ((-step, 0), (step, 0), (0, -step), (0, step),
                           (-step, -step), (step, step), (-step, step), (step, -step)):
                x, y = current[1]+dx, current[2]+dy
                if low[0] <= x <= high[0] and low[1] <= y <= high[1]:
                    options.append(candidate(x, y))
            best = min(options)
            if best[0] < current[0]:
                current = best
            else:
                step *= 0.5
            if step < 1e-9:
                break
        refined.append(current)
    sse, x, y, scale = min(refined)
    if scale <= 0:
        raise ValueError("Best fit has zero scale; transient rates are unidentifiable")
    slow, fast = math.exp(x), math.exp(y)
    flags = []
    if fast/slow <= MIN_RATIO * 1.001:
        flags.append("Rate-separation boundary reached: two rates unresolved; scale/rates unstable")
    for name, value, bounds in (("slow", slow, SLOW_BOUNDS), ("fast", fast, FAST_BOUNDS)):
        if min(abs(math.log(value/bound)) for bound in bounds) < 1e-4:
            flags.append(name + " rate at numerical search boundary")
    parameters = {"baseline_ng_per_mL": baseline, "baseline_status": "fixed assumed scenario, not measured",
                  "slow_rate_per_hour": slow, "fast_rate_per_hour": fast,
                  "scale_ng_per_mL": scale, "support_hours": [observations[0][0], observations[-1][0]],
                  "boundary_flags": flags}
    residuals = [c-predict(t, parameters) for t, c in observations]
    parameters["metrics"] = {"n": len(observations), "sse_ng2_per_mL2": sse,
                             "rmse_ng_per_mL": math.sqrt(sse/len(observations)),
                             "mae_ng_per_mL": sum(map(abs, residuals))/len(observations),
                             "max_absolute_residual_ng_per_mL": max(map(abs, residuals))}
    return parameters


def render_svg(observations, primary, sensitivity, citation):
    """Original plot, with no error band or reproduced source figure styling."""
    width, height, left, top, plot_width, plot_height = 1000, 700, 85, 130, 860, 360
    start, end = primary["support_hours"]
    ymax = max(max(c for _, c in observations), 2.0) * 1.15
    def point(t, c):
        return (left+(t-start)/(end-start)*plot_width, top+plot_height*(1-c/ymax))
    def curve(parameters):
        return " ".join(f"{x:.3f},{y:.3f}" for x, y in
                        (point(start+(end-start)*i/480, predict(start+(end-start)*i/480, parameters)) for i in range(481)))
    items = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}" role="img" aria-labelledby="title desc">',
             '<title id="title">Experimental oral progesterone mean-curve fit</title>',
             '<desc id="desc">Approximate digitized group means and two assumed baseline scenarios. Poor early fit; unresolved two-rate shape. Not a clinical prediction.</desc>',
             '<rect width="100%" height="100%" fill="white"/>',
             '<g font-family="system-ui,sans-serif" fill="#18212a">',
             '<text x="40" y="32" font-size="20">100 mg fasting oral Prometrium — single dose</text>',
             f'<text x="40" y="60" font-size="15" fill="#a52222">{escape(WARNING)}</text>',
             '<text x="40" y="86" font-size="14">Six postmenopausal women · LC-MS · approximate digitized group mean</text>',
             '<text x="40" y="108" font-size="14">Reading uncertainty ±0.1–0.2 ng/mL; no biological or fit confidence band</text>']
    for tick in range(5):
        value = ymax*tick/4
        _, y = point(start, value)
        items.extend([f'<path d="M {left} {y:.2f} h {plot_width}" stroke="#dde1e5"/>',
                      f'<text x="72" y="{y+5:.2f}" text-anchor="end" font-size="13">{value:.1f}</text>'])
    for t in (0.5, 4, 8, 12, 16, 20, 24):
        x, y = point(t, 0)
        items.append(f'<text x="{x:.2f}" y="{y+24:.2f}" text-anchor="middle" font-size="13">{t:g}</text>')
    items.extend([f'<polyline points="{curve(primary)}" fill="none" stroke="#186a93" stroke-width="2.5"/>',
                  f'<polyline points="{curve(sensitivity)}" fill="none" stroke="#a95e19" stroke-width="2" stroke-dasharray="7 5"/>'])
    for t, c in observations:
        x, y = point(t, c)
        items.append(f'<circle cx="{x:.3f}" cy="{y:.3f}" r="4.5" fill="#18212a"/>')
    lines = ["Time after dose (hours; observed support only, 0.5–24 h)",
             "● Approximate mean readings    Blue: assumed baseline 0.3    Dashed: assumed baseline 0.2 ng/mL",
             f'Primary RMSE {primary["metrics"]["rmse_ng_per_mL"]:.3f} ng/mL; max residual {primary["metrics"]["max_absolute_residual_ng_per_mL"]:.3f} ng/mL. Poor early fit.',
             "Rates reach separation boundary: two rates unresolved; no absorption/elimination assignment.",
             "Baseline sensitivity is an assumption scenario, not a confidence interval. No individual prediction.",
             citation,
             "Figure 1, p.519; original numerical readings. Summary Cmax/Tmax/AUC were not fitted."]
    for index, line in enumerate(lines):
        items.append(f'<text x="40" y="{535+index*23}" font-size="13">{escape(line)}</text>')
    items.append('<text transform="translate(22 350) rotate(-90)" font-size="14">Progesterone (ng/mL)</text></g></svg>')
    return "\n".join(items)+"\n"


def export(output, observations, source):
    """Create a fresh output directory; refuse existing directories/symlinks/files.

    Fit and serialize before mkdir. Exclusive creation prevents accidental
    overwrites; callers choose the parent directory. No source path is written.
    """
    primary, sensitivity = fit(observations, 0.3), fit(observations, 0.2)
    report = {"warning": WARNING, "source": source, "equation": "baseline + scale*(exp(-slow*t)-exp(-fast*t))",
              "fit_method": "unweighted least squares; deterministic log grid plus coordinate refinement; analytical nonnegative scale",
              "rate_interpretation": "Phenomenological ordered rates; not identifiable absorption/elimination constants",
              "search_bounds_per_hour": {"slow": list(SLOW_BOUNDS), "fast": list(FAST_BOUNDS), "minimum_fast_slow_ratio": MIN_RATIO},
              "primary": primary, "baseline_sensitivity_scenario": sensitivity,
              "sensitivity_max_prediction_difference_ng_per_mL": max(abs(predict(t, primary)-predict(t, sensitivity)) for t, _ in observations),
              "limitations": ["Poor early fit; no lag or delayed peak parameter", "Digitization uncertainty is not biological variation or confidence",
                              "Assumed baseline, not measured predose", "No extrapolation, dose scaling, repeated dosing, or rectal inference",
                              "Population mean readings do not establish individual predictions or clinical validity"]}
    svg = render_svg(observations, primary, sensitivity, source["citation"])
    output = Path(output)
    output.mkdir(exist_ok=False)
    (output/"fit.json").write_text(json.dumps(report, indent=2, allow_nan=False)+"\n")
    (output/"fit.svg").write_text(svg)
    with (output/"residuals.csv").open("w", newline="") as handle:
        writer = csv.writer(handle)
        writer.writerow(["time_hours", "approximate_observed_mean_ng_per_mL", "fitted_assumed_baseline_0_3_ng_per_mL", "observed_minus_fitted_ng_per_mL", "fitted_assumed_baseline_0_2_ng_per_mL"])
        for t, c in observations:
            fitted = predict(t, primary)
            writer.writerow([t, c, fitted, c-fitted, predict(t, sensitivity)])
    with (output/"curve.csv").open("w", newline="") as handle:
        writer = csv.writer(handle)
        writer.writerow(["time_hours", "fitted_assumed_baseline_0_3_ng_per_mL", "fitted_assumed_baseline_0_2_ng_per_mL"])
        start, end = primary["support_hours"]
        for i in range(481):
            t = start+(end-start)*i/480
            writer.writerow([t, predict(t, primary), predict(t, sensitivity)])
    return report


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True, help="New directory; existing paths are refused")
    args = parser.parse_args(argv)
    try:
        observations = read_observations(DATA/"observations.csv")
        source = json.loads((DATA/"source.json").read_text())
        report = export(args.output, observations, source)
    except (ValueError, OSError, KeyError) as error:
        parser.exit(2, f"Error: {error}\n")
    print(WARNING)
    print(json.dumps({"output": str(args.output), "primary": report["primary"],
                      "sensitivity": report["baseline_sensitivity_scenario"]}, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
