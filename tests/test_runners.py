"""Post-build checks, run with the provisioned .venv/bin/python."""

import json
from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
RUNNERS = {
    "revm": ["target/release/revm_runner"],
    "ethrex": ["target/release/revm_runner", "--evm", "ethrex"],
    "native": ["zig-out/bin/guillotine-runner"],
    "rust": ["target/release/guillotine_runner"],
    "go": ["zig-out/bin/guillotine-go-runner"],
    "bun": ["bun", "src/guillotine_bun_runner.ts"],
    "python": [".venv/bin/python", "src/guillotine_python_runner.py"],
    "geth": ["zig-out/bin/geth-runner"],
    "py-evm": [".venv/bin/python", "zig-out/bin/py-evm-runner"],
    "ethereumjs": ["node", "zig-out/bin/ethereumjs-runner.mjs"],
}


def execute(name, code, *flags, gas=30_000_000):
    args = [code, "0x", str(gas)] if name == "rust" else [
        "--bytecode", code, "--gas-limit", str(gas)]
    return subprocess.run([*RUNNERS[name], *args, *flags], cwd=ROOT, text=True, capture_output=True)


def word(value):
    return value.to_bytes(32, "big")


class RunnerTests(unittest.TestCase):
    def test_status_and_startup(self):
        # Store 42, return one word, using PUSH0. REVERT must never run during startup.
        code = "0x602a5f5260205ff3"
        revert = "0x5f5ffd"
        for name in RUNNERS:
            with self.subTest(name=name):
                startup = execute(name, revert, "--measure-startup", "--check")
                self.assertEqual(startup.returncode, 0, startup.stderr)
                self.assertEqual(startup.stdout, "")
                check = execute(name, code, "--check")
                self.assertEqual(check.returncode, 0, check.stderr)
                self.assertEqual(check.stdout.strip(), "0x" + word(42).hex())
                self.assertNotEqual(execute(name, revert).returncode, 0)
                self.assertNotEqual(execute(name, code, gas=1).returncode, 0)
                for workload in ("0x5f5fa0" + code[2:], "0x6110005ff3"):
                    timed = execute(name, workload)
                    self.assertEqual(timed.returncode, 0, timed.stderr)
                    self.assertEqual(timed.stdout, "")

    def test_context_and_block_inputs(self):
        # ADDRESS, CALLER, ORIGIN, TIMESTAMP, PREVRANDAO, NUMBER, GASLIMIT,
        # BASEFEE, CHAINID and GASPRICE. Also checks the BubbleSort seed.
        code = "0x305f52336020523260405242606052446080524360a0524560c0524860e05246610100523a610120526101405ff3"
        expected = b"".join(map(word, [66, 1, 1, 1, 0, 1, 30_000_000, 10**9, 1, 10**9]))
        for name in RUNNERS:
            with self.subTest(name=name):
                result = execute(name, code, "--check")
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout.strip(), "0x" + expected.hex())

    def test_pyrevm_rejects_unsupported_adapter(self):
        result = subprocess.run([".venv/bin/python", "src/pyrevm_runner.py", "--bytecode", "00"],
                                cwd=ROOT, capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("PyREVM is not integrated", result.stderr)


class CompiledFixtureTests(unittest.TestCase):
    def test_all_compile(self):
        result = subprocess.run(["zig-out/bin/bench", "--compile-only"], cwd=ROOT,
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Compiled 34/34 fixtures", result.stderr)

    def test_compiled_outputs(self):
        from eth_utils import keccak

        digest = bytes(32)
        for i in range(10_000):
            digest = keccak(digest + word(i))
        expected = {"contractcalls": word(42 + 100 + 42), "ten-thousand-hashes": digest,
                    "stack": word(2550), "logs": word(45), "factorial": word(2432902008176640000)}
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            # Exercise real compilation and every real preflight. Do not time
            # these checks or replace a report in the developer's checkout.
            stub = path / "hyperfine"
            stub.write_text("#!/bin/sh\nexit 0\n")
            stub.chmod(0o755)
            for name in [*expected, "calldata", "bubblesort", "context", "blockinfo", "snailtracer"]:
                config = json.loads((ROOT / "fixtures" / (name + ".json")).read_text())
                shutil.copy(ROOT / "fixtures" / config["contract"], path)
                if name in expected:
                    config["expected_output"] = "0x" + expected[name].hex()
                (path / (name + ".json")).write_text(json.dumps(config))

            # Exercise the real recurrence with the first pixel's seed.
            source = (path / "SnailTracer.sol").read_text()
            (path / "Seed.sol").write_text(source + """
contract Seed is SnailTracer {
    function benchmark() public returns (uint32) {
        seed = 384 * 1024 + 512;
        return rand();
    }
}
""")
            (path / "seed.json").write_text(json.dumps({
                "name": "seed", "contract": "Seed.sol", "solc_version": "0.8.20",
                "num_runs": 1, "calldata": "0x8903c5a2", "expected_output": "0x" + word(1663765049).hex(),
            }))
            env = dict(os.environ, PATH=f"{path}:{os.environ['PATH']}")
            result = subprocess.run(["zig-out/bin/bench", "-d", path], cwd=ROOT, env=env,
                                    capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == "__main__":
    unittest.main()
