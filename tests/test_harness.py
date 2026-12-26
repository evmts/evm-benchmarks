"""Exercise the built CLI with real Solidity compilation and controlled children."""

from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
BENCH = ROOT / "zig-out/bin/bench"

RUNNER = """#!/bin/sh
case " $* " in
    *" --check "*) ;;
    *) exit 3 ;;
esac
case "$0" in
    *geth-runner)
        if [ "$MODE" = fail ]; then echo "revert" >&2; exit 1; fi
        if [ "$MODE" = mismatch ]; then echo 0x01; exit 0; fi ;;
esac
echo 0x2a
"""

HYPERFINE = r"""#!/usr/bin/env python3
import json, os, signal, sys

args = sys.argv[1:]
commands = {args[i+1]: args[i+2] for i, arg in enumerate(args) if arg == '-n'}
startup = all('--measure-startup' in c for c in commands.values())
assert all('--check' not in c for c in commands.values())
with open('calls', 'a') as calls:
    print(json.dumps(commands), file=calls)
mode = os.getenv('MODE')
if mode == 'startup-fail' or (mode == 'exit' and not startup):
    print('measurement broke', file=sys.stderr)
    sys.exit(7)
if not startup and mode == 'signal':
    os.kill(os.getpid(), signal.SIGTERM)
if '--export-json' in args:
    path = args[args.index('--export-json') + 1]
    runs = int(args[args.index('--runs') + 1])
    seconds = 0.010 if startup else float(os.getenv('SECONDS_RAW', '0.012'))
    items = [dict(command=name, mean=seconds, times=[seconds]*runs, exit_codes=[0]*runs)
             for name in reversed(list(commands))]
    if not startup and mode == 'partial':
        items.pop()
    if not startup and mode == 'failed-sample':
        items[0]['exit_codes'][0] = 1
    if mode != 'missing':
        with open(path, 'w') as f:
            json.dump(dict(results=items), f)
"""


def install(path, source):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(source)
    path.chmod(0o755)


class HarnessTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.cwd = Path(folder.name)
        self.fixtures = self.cwd / "fixtures"
        self.fixtures.mkdir()
        for name in ("factorial.json", "Factorial.sol"):
            shutil.copy(ROOT / "fixtures" / name, self.fixtures)
        for cmd in ("target/release/revm_runner", "target/release/guillotine_runner",
                    "zig-out/bin/guillotine-runner", "zig-out/bin/guillotine-go-runner",
                    "zig-out/bin/geth-runner", ".venv/bin/python", "bun", "node"):
            install(self.cwd / cmd, RUNNER)
        install(self.cwd / "hyperfine", HYPERFINE)
        self.report = self.cwd / "results.md"
        self.report.write_text("previous")
        self.calls = self.cwd / "calls"
        self.calls.touch()

    def bench(self, *args, mode="", success=True, cwd=None, seconds="0.012"):
        cwd = cwd or self.cwd
        env = dict(os.environ, PATH=f"{cwd}:{os.environ['PATH']}", MODE=mode, SECONDS_RAW=seconds)
        result = subprocess.run([BENCH, *args], cwd=cwd, env=env, text=True, capture_output=True)
        self.assertEqual(result.returncode == 0, success, result.stderr)
        self.assertFalse(list(cwd.glob(".bench-*")))
        return result.stderr

    def test_option_matrix(self):
        for selection in ([], ["-f", "factorial"]):
            self.calls.write_text("")
            self.bench(*selection, "-c", "-r", success=False)
            self.bench(*selection, "-c")
            self.assertEqual(self.calls.read_text(), "")
            self.bench(*selection)
            self.assertEqual(len(self.calls.read_text().splitlines()), 1)
            self.calls.write_text("")
            self.bench(*selection, "--results")
            startup, workload = map(json.loads, self.calls.read_text().splitlines())
            self.assertEqual(len(startup), 10)
            self.assertEqual(len(workload), 8)
            self.assertIn("--measure-startup", startup["geth"])
            self.assertNotIn("--measure-startup", workload["geth"])
            self.assertIn("| factorial | 2.000000 |", self.report.read_text())

    def test_child_failure_never_publishes(self):
        for mode, diagnostic in (("startup-fail", "measurement broke"), ("exit", "Exited"),
                                 ("signal", "Signal"), ("partial", "IncompleteExport"),
                                 ("missing", "export unavailable"), ("failed-sample", "FailedSample")):
            with self.subTest(mode=mode):
                self.assertIn(diagnostic, self.bench("-r", success=False, mode=mode))
                self.assertEqual(self.report.read_text(), "previous")
        self.assertIn("measurement broke", self.bench(mode="exit", success=False))

    def test_preflight_filters_failures_and_rejects_disagreement(self):
        self.assertIn("revert", self.bench("-r", mode="fail", success=False))
        self.assertNotIn("geth", json.loads(self.calls.read_text().splitlines()[-1]))
        self.assertIn("| failed |", (self.cwd / "results.partial.md").read_text())
        self.calls.write_text("")
        self.bench("-r", mode="mismatch", success=False)
        self.assertEqual(len(self.calls.read_text().splitlines()), 1)  # startup only
        self.assertEqual(self.report.read_text(), "previous")

    def test_invalid_batch_and_compile_only(self):
        bad = json.loads((self.fixtures / "factorial.json").read_text())
        bad.update(name="bad", contract="Bad.sol")
        (self.fixtures / "bad.json").write_text(json.dumps(bad))
        (self.fixtures / "Bad.sol").write_text("pragma solidity ^0.8.20; contract Bad {")
        self.assertIn("1/2 fixtures", self.bench("-r", success=False))
        (self.fixtures / "factorial.json").unlink()
        self.assertIn("0/1 fixtures", self.bench("-c", success=False))
        (self.fixtures / "bad.json").unlink()
        self.assertIn("NoFixtures", self.bench("-r", success=False))
        self.assertEqual(self.report.read_text(), "previous")
        self.assertEqual(self.calls.read_text(), "")

    def test_custom_snailtracer_never_substitutes(self):
        config = self.fixtures / "factorial.json"
        config.write_text(json.dumps(dict(json.loads(config.read_text()), name="snailtracer")))
        (self.cwd / "expected-deployed-bytecode.txt").write_text("00")
        self.bench("-r")
        first = json.loads(self.calls.read_text().splitlines()[-1])["revm"]
        source = self.fixtures / "Factorial.sol"
        source.write_text(source.read_text().replace("return 1;", "return 2;"))
        self.bench("-r")
        second = json.loads(self.calls.read_text().splitlines()[-1])["revm"]
        self.assertNotEqual(first, second)
        config.write_text(json.dumps(dict(json.loads(config.read_text()), expected_bytecode="ref.hex")))
        (self.fixtures / "ref.hex").write_text("00")
        self.assertIn("BytecodeMismatch", self.bench("-c", success=False))

    def test_overlapping_names_in_separate_checkouts(self):
        with tempfile.TemporaryDirectory() as other:
            second = Path(other) / "suite"
            shutil.copytree(self.cwd, second)
            with ThreadPoolExecutor(2) as pool:
                one = pool.submit(self.bench, "-r")
                two = pool.submit(self.bench, "-r", cwd=second, seconds="0.017")
                one.result()
                two.result()
            self.assertIn("| factorial | 2.000000 |", self.report.read_text())
            self.assertIn("| factorial | 7.000000 |", (second / "results.md").read_text())


if __name__ == "__main__":
    unittest.main()
