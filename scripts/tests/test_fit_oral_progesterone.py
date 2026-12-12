"""Numerical and export regressions for the isolated progesterone prototype."""

import csv
import importlib.util
import json
import math
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

SPEC = importlib.util.spec_from_file_location(
    "fit_oral_progesterone", Path(__file__).resolve().parents[1]/"fit_oral_progesterone.py")
model = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(model)


class FitTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.observations = model.read_observations(model.DATA/"observations.csv")
        cls.result = model.fit(cls.observations, 0.3)

    def test_known_synthetic_curve_recovery(self):
        observations = [(t, 0.3+3*(math.exp(-0.25*t)-math.exp(-2.1*t)))
                        for t in (0, 0.1, 0.3, 0.7, 1, 2, 4, 8, 12, 24)]
        result = model.fit(observations, 0.3)
        self.assertLess(result["metrics"]["rmse_ng_per_mL"], 0.0001)
        self.assertAlmostEqual(result["slow_rate_per_hour"], 0.25, delta=0.001)
        self.assertAlmostEqual(result["fast_rate_per_hour"], 2.1, delta=0.001)
        self.assertAlmostEqual(result["scale_ng_per_mL"], 3, delta=0.001)

    def test_reproducibility_and_nonnegative_predictions(self):
        self.assertEqual(self.result, model.fit(self.observations, 0.3))
        self.assertGreaterEqual(self.result["scale_ng_per_mL"], 0)
        for t in (0.5, 1, 2, 4, 12, 24):
            self.assertGreaterEqual(model.predict(t, self.result), 0.3)
        self.assertGreaterEqual(self.result["fast_rate_per_hour"] / self.result["slow_rate_per_hour"], model.MIN_RATIO)

    def test_source_has_only_accepted_observations(self):
        self.assertEqual(self.observations, list(zip(
            (0.5, 1, 1.5, 2, 4, 6, 8, 12, 24), (0.7, 1.8, 1.6, 1.3, 0.4, 0.3, 0.3, 0.3, 0.3))))
        source = json.loads((model.DATA/"source.json").read_text())
        self.assertEqual(source["single_dose_mg"], 100)
        self.assertIn("not measured", source["baseline_for_fit"]["status"])
        self.assertIn("36", source["exclusions"])

    def test_poor_fit_and_unresolved_rates_are_visible(self):
        self.assertGreater(self.result["metrics"]["max_absolute_residual_ng_per_mL"], 0.2)
        self.assertTrue(any("unresolved" in flag for flag in self.result["boundary_flags"]))
        sensitivity = model.fit(self.observations, 0.2)
        self.assertEqual(sensitivity["baseline_ng_per_mL"], 0.2)
        self.assertNotEqual(self.result["metrics"], sensitivity["metrics"])

    def test_metrics_equal_residuals(self):
        residuals = [c-model.predict(t, self.result) for t, c in self.observations]
        metrics = self.result["metrics"]
        self.assertAlmostEqual(metrics["sse_ng2_per_mL2"], sum(v*v for v in residuals))
        self.assertAlmostEqual(metrics["rmse_ng_per_mL"], math.sqrt(sum(v*v for v in residuals)/len(residuals)))
        self.assertAlmostEqual(metrics["mae_ng_per_mL"], sum(map(abs, residuals))/len(residuals))

    def test_invalid_inputs_and_degenerate_data(self):
        datasets = [[], [(0, 1), (1, 2)], [(0, 1), (1, 1), (2, 1)],
                    [(0, 0.1), (1, 0.2), (2, 0.1)], [(0, 1), (0, 2), (1, 3)],
                    [(1, 1), (0, 2), (2, 3)], [(-1, 1), (1, 2), (2, 3)],
                    [(0, 1), (1, -2), (2, 3)], [(0, 1), (1, math.nan), (2, 3)],
                    [(0, 1), (math.inf, 2), (2, 3)], [(0, 1), (60, 2), (120, 3)]]
        for data in datasets:
            with self.subTest(data=data), self.assertRaises(ValueError):
                model.fit(data, 0.3)
        for baseline in (-1, math.nan, math.inf):
            with self.subTest(baseline=baseline), self.assertRaises(ValueError):
                model.fit(self.observations, baseline)

    def test_signal_only_at_zero_cannot_identify_transient_rates(self):
        with self.assertRaisesRegex(ValueError, "zero scale.*unidentifiable"):
            model.fit([(0, 2), (1, 0.1), (2, 0.1)], 0.3)

    def test_no_extrapolation(self):
        for time in (0, -1, 25, math.nan, math.inf):
            with self.subTest(time=time), self.assertRaises(ValueError):
                model.predict(time, self.result)

    def test_stable_shape_for_nearly_equal_rates(self):
        self.assertEqual(model.shape(0, 1, 1.01), 0)
        self.assertGreater(model.shape(1, 1, 1+1e-12), 0)
        self.assertEqual(model.shape(24, 20, 40), math.exp(-480))

    def test_csv_requires_explicit_units_and_valid_values(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary)/"input.csv"
            for contents in ("time_minutes,concentration\n0,1\n60,2\n120,3\n",
                             "time_hours,approximate_concentration_ng_per_mL\n0,1\n1,no\n2,3\n"):
                path.write_text(contents)
                with self.assertRaises(ValueError):
                    model.read_observations(path)


class ExportTests(unittest.TestCase):
    def test_exports_are_parseable_attributed_and_confined_to_support(self):
        observations = model.read_observations(model.DATA/"observations.csv")
        source = json.loads((model.DATA/"source.json").read_text())
        source["citation"] = "Test <citation> & source"
        with tempfile.TemporaryDirectory() as temporary:
            output = Path(temporary)/"new"
            report = model.export(output, observations, source)
            self.assertEqual({p.name for p in output.iterdir()}, {"fit.json", "fit.svg", "residuals.csv", "curve.csv"})
            saved = json.loads((output/"fit.json").read_text())
            self.assertEqual(saved, report)
            self.assertEqual(saved["source"], source)
            self.assertIn("not measured", saved["primary"]["baseline_status"])
            svg = ET.parse(output/"fit.svg")
            svg_text = " ".join(svg.getroot().itertext())
            self.assertIn(source["citation"], svg_text)
            for label in ("EXPERIMENTAL", "ng/mL", "Six postmenopausal", "LC-MS", "Poor early fit", "not a confidence interval"):
                self.assertIn(label, svg_text)
            with (output/"residuals.csv").open() as handle:
                residuals = list(csv.DictReader(handle))
            self.assertEqual(len(residuals), 9)
            with (output/"curve.csv").open() as handle:
                curve = list(csv.DictReader(handle))
            self.assertEqual(float(curve[0]["time_hours"]), 0.5)
            self.assertEqual(float(curve[-1]["time_hours"]), 24)
            before = (output/"fit.json").read_bytes()
            with self.assertRaises(FileExistsError):
                model.export(output, observations, source)
            self.assertEqual((output/"fit.json").read_bytes(), before)
            link = Path(temporary)/"link"
            link.symlink_to(output, target_is_directory=True)
            with self.assertRaises(FileExistsError):
                model.export(link, observations, source)
            file = Path(temporary)/"file"
            file.write_text("keep")
            with self.assertRaises(FileExistsError):
                model.export(file, observations, source)
            self.assertEqual(file.read_text(), "keep")

    def test_cli_failure_has_clear_message(self):
        with tempfile.TemporaryDirectory() as temporary:
            result = subprocess.run([sys.executable, str(model.ROOT/"scripts/fit_oral_progesterone.py"),
                                     "--output", temporary], capture_output=True, text=True, check=False)
            self.assertEqual(result.returncode, 2)
            self.assertIn("Error:", result.stderr)
            self.assertEqual(list(Path(temporary).iterdir()), [])


if __name__ == "__main__":
    unittest.main()
