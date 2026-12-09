"""Regression tests for simulator provisioning without default simulator devices."""

import contextlib
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch


SPEC = importlib.util.spec_from_file_location(
    "run_app_tests", Path(__file__).resolve().parents[1] / "run_app_tests.py"
)
helper = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(helper)
DEVICE_ID = "A1234567-1234-1234-1234-123456789ABC"
PHONE = {"name": "Supported phone", "productFamily": "iPhone", "identifier": "phone.type"}


def runtime(version="26.5", **overrides):
    value = {"name": f"iOS {version}", "version": version, "platform": "iOS",
             "identifier": f"runtime.{version}", "isAvailable": True,
             "supportedDeviceTypes": [PHONE]}
    value.update(overrides)
    return value


class SelectionTests(unittest.TestCase):
    def test_numeric_versions_and_patch_padding(self):
        self.assertGreater(helper.version_number("26.10"), helper.version_number("26.9"))
        self.assertEqual(helper.version_number("26.5"), helper.version_number("26.5.0"))

    def test_invalid_versions_fail_closed(self):
        for value in (None, "", "latest", "26.5 beta", "26.5.0.1", 26.5):
            with self.subTest(value=value), self.assertRaises(ValueError):
                helper.version_number(value)

    def test_deployment_minimum_comes_only_from_app_target(self):
        settings = [{"target": "fembieTests", "buildSettings": {"IPHONEOS_DEPLOYMENT_TARGET": "27"}},
                    {"target": "fembie", "buildSettings": {"IPHONEOS_DEPLOYMENT_TARGET": "26.5"}}]
        self.assertEqual(helper.app_deployment_target(settings), "26.5")
        for entries in ([], [settings[1], settings[1]]):
            with self.subTest(entries=entries), self.assertRaises(ValueError):
                helper.app_deployment_target(entries)
        with self.assertRaises(KeyError):
            helper.app_deployment_target([{"target": "fembie", "buildSettings": {}}])

    def test_malformed_build_settings_report_clear_errors(self):
        for settings in (None, {}, [None], [{"target": "fembie", "buildSettings": None}]):
            with self.subTest(settings=settings), self.assertRaises(ValueError):
                helper.app_deployment_target(settings)

    def test_malformed_runtime_inventory_reports_clear_errors(self):
        for value in (None, [], {}, {"runtimes": None}, {"runtimes": [None]},
                      {"runtimes": [runtime(supportedDeviceTypes=None)]},
                      {"runtimes": [runtime(supportedDeviceTypes=[None])]}):
            with self.subTest(value=value), self.assertRaises(ValueError):
                helper.runtime_inventory(value)
        self.assertEqual(helper.runtime_inventory({"runtimes": []}), [])


    def test_newest_runtime_within_inclusive_deployment_and_sdk_bounds(self):
        selected, phone = helper.select_simulator([
            runtime("26.4"), runtime("26.5"), runtime("27.0"), runtime("27.3")
        ], "26.5", "27.2")
        self.assertEqual(selected["version"], "27.0")
        self.assertEqual(phone, PHONE)
        self.assertEqual(helper.select_simulator([runtime()], "26.5", "26.5")[0]["version"], "26.5")

    def test_numeric_runtime_selection(self):
        self.assertEqual(helper.select_simulator([runtime("26.9"), runtime("26.10")],
                                                "26.5", "27")[0]["version"], "26.10")

    def test_uses_only_runtime_supported_iphone_types(self):
        tablet = {"productFamily": "iPad", "identifier": "tablet.type"}
        selected, phone = helper.select_simulator([
            runtime("27.0", supportedDeviceTypes=[tablet]),
            runtime("26.5", supportedDeviceTypes=[tablet, PHONE]),
        ], "26.5", "27.2")
        self.assertEqual(selected["version"], "26.5")
        self.assertEqual(phone["identifier"], "phone.type")

    def test_missing_unavailable_incompatible_and_non_phone_runtimes_fail(self):
        for inventory in ([], [runtime(isAvailable=False)], [runtime(isAvailable="true")],
                          [runtime(platform="tvOS")], [runtime("26.4")], [runtime("27.3")],
                          [runtime(supportedDeviceTypes=[])], [runtime(identifier="")],
                          [runtime(supportedDeviceTypes=[{"productFamily": "iPad", "identifier": "pad"}])]):
            with self.subTest(inventory=inventory), self.assertRaisesRegex(RuntimeError, "No available iPhone"):
                helper.select_simulator(inventory, "26.5", "27.2")


class LifecycleTests(unittest.TestCase):
    def setUp(self):
        self.output = contextlib.ExitStack()
        self.output.enter_context(contextlib.redirect_stdout(io.StringIO()))
        self.output.enter_context(contextlib.redirect_stderr(io.StringIO()))
        self.addCleanup(self.output.close)
        self.commands = []
        self.failures = {}
        self.created_id = DEVICE_ID
        self.runtimes = [runtime()]
        self.mock_run = self.output.enter_context(patch.object(helper.subprocess, "run", side_effect=self.run_command))

    def run_command(self, command, **kwargs):
        self.commands.append((command, kwargs))
        if "--show-sdk-version" in command:
            output = "27.2"
        elif "-showBuildSettings" in command:
            output = json.dumps([{"target": "fembie", "buildSettings": {"IPHONEOS_DEPLOYMENT_TARGET": "26.5"}}])
        elif "runtimes" in command:
            output = json.dumps({"runtimes": self.runtimes})
        else:
            action = command[2] if command[0] == "xcrun" else command[1]
            if action in self.failures:
                raise self.failures[action]
            output = self.created_id if action == "create" else ""
        return subprocess.CompletedProcess(command, 0, stdout=output)

    def actions(self):
        return [command[2] if command[0] == "xcrun" else command[1]
                for command, _ in self.commands if "simctl" in command or "test" in command]

    def test_no_default_devices_creates_boots_tests_and_cleans_owned_device(self):
        helper.run_tests()
        self.assertEqual(self.actions(), ["list", "create", "bootstatus", "test", "shutdown", "delete"])
        create = next(command for command, _ in self.commands if "create" in command)
        self.assertTrue(create[3].startswith("fembie-ci-"))
        self.assertEqual(create[-2:], [PHONE["identifier"], "runtime.26.5"])
        test = next(command for command, _ in self.commands if "test" in command)
        self.assertIn(f"platform=iOS Simulator,id={DEVICE_ID}", test)
        self.assertIn("-only-testing:fembieTests", test)
        self.assertIn("CODE_SIGNING_ALLOWED=NO", test)
        test_options = next(options for command, options in self.commands if "test" in command)
        self.assertEqual(test_options["timeout"], helper.TEST_TIMEOUT_SECONDS)
        self.assertEqual(helper.TEST_TIMEOUT_SECONDS, 900)
        boot, options = next((command, options) for command, options in self.commands if "bootstatus" in command)
        self.assertEqual(boot[-2:], [DEVICE_ID, "-b"])
        self.assertEqual(options["timeout"], helper.BOOT_TIMEOUT_SECONDS)
        self.assertEqual(helper.BOOT_TIMEOUT_SECONDS, 600)
        for command, _ in self.commands:
            if "shutdown" in command or "delete" in command:
                self.assertEqual(command[-1], DEVICE_ID)
        self.assertFalse(any("devices" in command or "-showdestinations" in command for command, _ in self.commands))

    def test_missing_runtime_fails_before_creation_or_tests(self):
        self.runtimes = []
        with self.assertRaises(RuntimeError):
            helper.run_tests()
        self.assertEqual(self.actions(), ["list"])

    def test_creation_failure_does_not_boot_test_or_delete_unknown_device(self):
        self.failures["create"] = subprocess.CalledProcessError(1, "create")
        with self.assertRaises(subprocess.CalledProcessError):
            helper.run_tests()
        self.assertEqual(self.actions(), ["list", "create"])

    def test_invalid_uuid_never_reaches_boot_tests_or_cleanup(self):
        self.created_id = "all"
        with self.assertRaisesRegex(RuntimeError, "invalid device UUID"):
            helper.run_tests()
        self.assertEqual(self.actions(), ["list", "create"])

    def test_boot_failure_or_timeout_cleans_up_and_does_not_run_tests(self):
        for error in (subprocess.CalledProcessError(1, "bootstatus"),
                      subprocess.TimeoutExpired("bootstatus", helper.BOOT_TIMEOUT_SECONDS)):
            with self.subTest(error=error):
                self.commands.clear()
                self.failures["bootstatus"] = error
                with self.assertRaises(type(error)) as raised:
                    helper.run_tests()
                self.assertIs(raised.exception, error)
                self.assertEqual(self.actions(), ["list", "create", "bootstatus", "shutdown", "delete"])

    def test_test_failure_is_preserved_and_always_cleans_up(self):
        error = subprocess.CalledProcessError(65, "test")
        self.failures["test"] = error
        self.failures["shutdown"] = subprocess.TimeoutExpired("shutdown", 30)
        self.failures["delete"] = subprocess.CalledProcessError(1, "delete")
        with self.assertRaises(subprocess.CalledProcessError) as raised:
            helper.run_tests()
        self.assertIs(raised.exception, error)
        self.assertEqual(self.actions()[-3:], ["test", "shutdown", "delete"])

    def test_cleanup_failure_fails_otherwise_successful_run_and_delete_is_attempted(self):
        for action in ("shutdown", "delete"):
            with self.subTest(action=action):
                self.commands.clear()
                self.failures = {action: subprocess.TimeoutExpired(action, 30)}
                with self.assertRaises(subprocess.TimeoutExpired):
                    helper.run_tests()
                self.assertEqual(self.actions()[-2:], ["shutdown", "delete"])

    def test_malformed_json_and_shapes_fail_main_before_device_creation(self):
        cases = [("27.2", "not JSON"),
                 ("27.2", "null"),
                 ("27.2", '[{"target":"fembie","buildSettings":null}]'),
                 ("27.2", '[{"target":"fembie","buildSettings":{"IPHONEOS_DEPLOYMENT_TARGET":"26.5"}}]', '{"runtimes":null}'),
                 ("27.2", '[{"target":"fembie","buildSettings":{"IPHONEOS_DEPLOYMENT_TARGET":"26.5"}}]', '{"runtimes":[null]}'),
                 ("27.2", '[{"target":"fembie","buildSettings":{"IPHONEOS_DEPLOYMENT_TARGET":"26.5"}}]', 'not JSON')]
        for outputs in cases:
            with self.subTest(outputs=outputs), patch.object(helper, "capture", side_effect=outputs):
                self.assertEqual(helper.main(), 1)
        self.assertFalse(self.commands)


    def test_main_reports_failure_and_returns_nonzero(self):
        self.runtimes = []
        self.assertEqual(helper.main(), 1)

    def test_main_success_returns_zero(self):
        self.assertEqual(helper.main(), 0)


if __name__ == "__main__":
    unittest.main()
