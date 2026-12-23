#!/usr/bin/env python3
"""Run iOS suites on an owned, booted simulator; preserve logs and result bundles."""

import argparse
import json
import os
import platform
import subprocess
import sys
import uuid
from pathlib import Path

from dev_evidence import IOS_INPUTS, fingerprint, git, state_dir, timestamp, write_json

ROOT = Path(__file__).resolve().parents[1]
DEVICE_TYPE = "com.apple.CoreSimulator.SimDeviceType.iPhone-17"


def directory(component):
    return "PulsHealthSync" if component == "package" else "PulsHealth"


def scheme(component):
    # PulsHealth Share is a second app of the same Xcode project.
    return "PulsHealthShare" if component == "share" else directory(component)


def runtime_id(version):
    return "com.apple.CoreSimulator.SimRuntime.iOS-" + version.replace(".", "-")


def available_runtime(runtimes, version):
    # Match the version value as well: Apple sometimes omits trailing .0 in IDs.
    wanted = tuple(map(int, version.split(".")))
    found = []
    for runtime in runtimes:
        actual = tuple(map(int, runtime.get("version", "0").split(".")))
        # A version can have a second runtime, for one newer iPhone alone:
        # GitHub's xcode-27 image has two of iOS 27.2, in no fixed order.
        devices = runtime.get("supportedDeviceTypes")
        fits = not devices or any(device.get("identifier") == DEVICE_TYPE for device in devices)
        if runtime.get("isAvailable") and actual[:len(wanted)] == wanted and fits:
            found.append(runtime["identifier"])
    ordinary = runtime_id(version)
    return ordinary if ordinary in found else next(iter(found), None)


class Runner:
    def __init__(self, root, artifacts):
        self.root, self.artifacts = root, artifacts
        self.device = None
        self.owned_devices = set()
        self.setup_errors = []
        self.cleanup_errors = []

    def command(self, args, name, cwd=None, timeout=180):
        print(name, flush=True)
        path = self.artifacts / (name + ".log")
        try:
            with path.open("w") as log:
                result = subprocess.run(args, cwd=cwd or self.root, stdout=log, stderr=subprocess.STDOUT,
                                        timeout=timeout)
            if result.returncode:
                raise RuntimeError(f"{name} failed (exit {result.returncode}); inspect {name}.log")
        except (RuntimeError, subprocess.TimeoutExpired):
            # An exit code alone does not tell a failing test from a simulator
            # that stopped answering, and a hosted run's log is a download away.
            # A test's own failure can be thousands of lines above the end.
            lines = path.read_text(errors="replace").splitlines()
            errors = [line for line in lines[:-60] if " error: " in line][:40]
            print(f"--- errors in {name}.log", *errors,
                  f"--- end of {name}.log, load {os.getloadavg()[0]:.0f}", *lines[-60:], "---", sep="\n", flush=True)
            raise

    def remove_device(self):
        # Cleanup must not replace a boot/test error or prevent the setup retry.
        # Try deletion even if shutdown hangs; retain IDs that could not be removed.
        device, self.device = self.device, None
        if not device:
            return
        for operation in ("shutdown", "delete"):
            command = ["xcrun", "simctl", operation, device]
            try:
                # A simulator that outlives this keeps the machine busy, and the
                # upload of the results then stalls.
                result = subprocess.run(command, capture_output=True, text=True, timeout=120)
                if result.returncode:
                    self.cleanup_errors.append(f"{operation} {device}: exit {result.returncode}")
                elif operation == "delete":
                    self.owned_devices.discard(device)
            except (OSError, subprocess.SubprocessError) as error:
                self.cleanup_errors.append(f"{operation} {device}: {error}")

    def prepare(self, runtime):
        # Retry only setup, before any test executes. Never reset shared devices
        # or restart CoreSimulator globally, which would disrupt other sessions.
        #
        # A first boot on a fresh CI runner is slow: in passing hosted runs
        # bootstatus took 70-190 s, so a 180 s limit regularly cut a healthy boot
        # short. Allow 10 minutes for it. After a slow first attempt CoreSimulator
        # is still busy, and the retry's `simctl create` has been seen to take
        # over a minute, so give create 3 minutes rather than 1.
        for attempt in range(2):
            try:
                self.device = subprocess.check_output([
                    "xcrun", "simctl", "create", "PulsHealth-" + uuid.uuid4().hex[:10],
                    DEVICE_TYPE, runtime,
                ], text=True, timeout=180).strip()
                self.owned_devices.add(self.device)
                self.command(["xcrun", "simctl", "boot", self.device], f"boot-{attempt}")
                self.command(["xcrun", "simctl", "bootstatus", self.device, "-b"], f"bootstatus-{attempt}",
                             timeout=600)
                return
            except (RuntimeError, subprocess.SubprocessError) as error:
                self.setup_errors.append(str(error))
                self.remove_device()
                if attempt:
                    raise
                print("Simulator setup failed; trying one fresh owned device", flush=True)

    def xcodebuild(self, action, component, destination, signed):
        command = ["xcodebuild", action, "-scheme", scheme(component), "-destination", destination,
                   "-derivedDataPath", str(self.artifacts / (component + "-derived")),
                   # A generic destination would otherwise build every architecture.
                   "ARCHS=" + platform.machine()]
        if signed:
            return command + ["CODE_SIGNING_ALLOWED=YES", "CODE_SIGN_IDENTITY=-", "CODE_SIGN_STYLE=Manual",
                              "DEVELOPMENT_TEAM="]
        return command + ["CODE_SIGNING_ALLOWED=NO"]

    def build(self, component, signed=False):
        # Call this before prepare(). A simulator that has just booted keeps a
        # small CI machine busy, and on GitHub's xcode-27 image 20261216 it never
        # settles: xcodebuild then stood still before it compiled anything
        # (actions/runner-images#15553).
        if component != "package":
            self.command(["xcodegen", "generate"], "xcodegen", self.root / directory(component))
        self.command(self.xcodebuild("build-for-testing", component, "generic/platform=iOS Simulator", signed),
                     component + "-build", self.root / directory(component), timeout=1200)

    def test(self, component, signed=False, only=None):
        command = self.xcodebuild("test-without-building", component,
                                  f"platform=iOS Simulator,id={self.device}", signed)
        # On a busy machine (see `build`) it can take minutes until the simulator
        # answers, and xcodebuild gives up with exit 70 before it has run a test.
        # The app's tests take up to 13 minutes on GitHub's machines.
        command += ["-destination-timeout", "600", "-parallel-testing-enabled", "NO",
                    "-resultBundlePath", str(self.artifacts / (component + ".xcresult"))]
        if only:
            command += ["-only-testing:" + only]
        self.command(command, component + "-tests", self.root / directory(component), timeout=1800)
        summary = json.loads(subprocess.check_output([
            "xcrun", "xcresulttool", "get", "test-results", "summary", "--path",
            str(self.artifacts / (component + ".xcresult")),
        ], timeout=600))
        write_json(self.artifacts / (component + "-summary.json"), summary)
        require_executed_tests(summary, focused=bool(only))
        return {key: summary.get(key, 0) for key in ("passedTests", "failedTests", "skippedTests", "totalTestCount")}



def require_executed_tests(summary, focused=False):
    if summary.get("passedTests", 0) < 1 or summary.get("failedTests", 0):
        raise RuntimeError("Test result has failures or no passing tests")
    if focused and summary.get("skippedTests", 0):
        raise RuntimeError("Focused acceptance was skipped; it is not a pass")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ios", default="27.0", help="Pinned runtime version; select Xcode with DEVELOPER_DIR")
    parser.add_argument("--suite", choices=["all", "package", "app", "share"], default="all")
    parser.add_argument("--download-runtime", action="store_true", help="Allow downloading the pinned runtime (CI)")
    parser.add_argument("--signed", action="store_true", help="Ad-hoc signed simulator for StoreKitTest and Keychain acceptance")
    parser.add_argument("--only-testing", help="Focused test identifier, requires --suite app, share or package")
    parser.add_argument("--artifacts", type=Path)
    args = parser.parse_args()
    if args.only_testing and args.suite == "all":
        parser.error("Choose one suite for focused tests")
    artifacts = (args.artifacts or state_dir(ROOT) / "ios" / timestamp().replace(":", "-")).resolve()
    artifacts.mkdir(parents=True, exist_ok=False)
    runner = Runner(ROOT, artifacts)
    inputs = fingerprint(ROOT, IOS_INPUTS)
    receipt = {"source_sha": git(ROOT, "rev-parse", "HEAD"), "inputs_sha256": inputs,
               "started_at": timestamp(), "status": "failed", "runtime_version": args.ios,
               "suite": args.suite, "only_testing": args.only_testing,
               "method": "signed-simulator" if args.signed else "automated", "signed": args.signed, "results": {}}
    try:
        runner.command(["xcodebuild", "-version"], "xcode-version")
        runner.command(["xcrun", "simctl", "list", "-j"], "simulator-inventory")
        runtimes = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "runtimes", "-j"]))["runtimes"]
        runtime = available_runtime(runtimes, args.ios)
        if not runtime and args.download_runtime:
            runner.command(["xcodebuild", "-downloadPlatform", "iOS", "-buildVersion", args.ios], "runtime-download", timeout=900)
            runtimes = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "runtimes", "-j"]))["runtimes"]
            runtime = available_runtime(runtimes, args.ios)
        if not runtime:
            raise RuntimeError(f"iOS {args.ios} runtime unavailable; install it or use --download-runtime")
        print(f"Simulator: {runtime}", flush=True)
        suites = ["package", "app", "share"] if args.suite == "all" else [args.suite]
        for suite in suites:
            runner.build(suite, args.signed)
        runner.prepare(runtime)
        for suite in suites:
            receipt["results"][suite] = runner.test(suite, args.signed, args.only_testing)
        if fingerprint(ROOT, IOS_INPUTS) != inputs:
            raise RuntimeError("Source inputs changed during tests; results are not candidate evidence")
        receipt["status"] = "passed"
    except (RuntimeError, OSError, subprocess.SubprocessError) as error:
        receipt["error"] = str(error)
        print(error, file=sys.stderr)
    finally:
        runner.remove_device()
        receipt["setup_errors"] = runner.setup_errors
        receipt["cleanup_errors"] = runner.cleanup_errors
        receipt["leftover_owned_devices"] = sorted(runner.owned_devices)
        receipt["finished_at"] = timestamp()
        write_json(artifacts / "receipt.json", receipt)
        print(f"iOS evidence: {artifacts}")
    return int(receipt["status"] != "passed")


if __name__ == "__main__":
    sys.exit(main())
