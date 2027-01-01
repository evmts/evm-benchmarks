"""Offline fixture checks with native solc 0.8.30 (Z3) and pyrevm 0.3.6.

Run from the repository root with python3 -B tests/test_sequences.py -v.
"""

import json
import math
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MAX = 2**256 - 1
SENDER = "0x0000000000000000000000000000000000000001"
CONTRACT = "0x0000000000000000000000000000000000000042"


def fibonacci(n):
    # F(n) counts tilings of n-1 cells by squares and dominoes. Choose the
    # positions of the k dominoes among the n-1-k tiles, using unbounded ints.
    return sum(math.comb(n - 1 - k, k) for k in range((n + 1) // 2))


class SequenceTests(unittest.TestCase):
    def check_fixture(self, name, model, last, *, check_max=False):
        # The separate SMTChecker test only needs solc with Z3.
        from pyrevm import AccountInfo, EVM

        fixture = json.loads((ROOT / "fixtures" / f"{name}.json").read_text())
        source = "fixtures/" + fixture["contract"]
        output = subprocess.check_output(
            [
                "solc",
                "--optimize",
                "--optimize-runs",
                "200",
                "--evm-version",
                "cancun",
                "--combined-json",
                "bin-runtime,hashes",
                source,
            ],
            cwd=ROOT,
        )
        contract_name = name.title().replace("-", "")
        contract = json.loads(output)["contracts"][f"{source}:{contract_name}"]
        code = bytes.fromhex(contract["bin-runtime"])
        selector = bytes.fromhex(contract["hashes"]["Benchmark(uint256)"])
        calldata = bytes.fromhex(fixture["calldata"].removeprefix("0x"))
        self.assertEqual(len(calldata), 36)
        self.assertEqual(calldata[:4], selector)
        self.assertLessEqual(int.from_bytes(calldata[4:], "big"), last)

        # Both sequences are nondecreasing. Once the exact value exceeds MAX,
        # the saturated value at the largest possible input is known as well.
        cases = [(n, min(model(n), MAX)) for n in range(last + 1)]
        if check_max:
            self.assertGreater(model(last), MAX)
            cases.append((MAX, MAX))
        for n, expected in cases:
            with self.subTest(fixture=name, n=n):
                # Install runtime code in fresh state, just like the harness.
                # Recursive benchmarks must be able to call their own address.
                vm = EVM(spec_id="CANCUN")
                vm.set_balance(SENDER, 10**20)
                vm.insert_account_info(CONTRACT, AccountInfo(code=code))
                result = vm.message_call(
                    caller=SENDER,
                    to=CONTRACT,
                    calldata=selector + n.to_bytes(32, "big"),
                    gas=fixture["gas_limit"],
                )
                self.assertTrue(vm.result.is_success)
                self.assertEqual(result, expected.to_bytes(32, "big"))

    def test_factorial(self):
        # 57! fits and 58! saturates.
        self.check_fixture("factorial", math.factorial, 59, check_max=True)

    def test_recursive_factorial(self):
        # 59! must propagate saturation up the recursion.
        self.check_fixture("factorial-recursive", math.factorial, 59)

    def test_fibonacci(self):
        # F(370) fits and F(371) saturates.
        self.check_fixture("fibonacci", fibonacci, 372, check_max=True)

    def test_recursive_fibonacci(self):
        # External recursion grows exponentially. Include the catalog input (10).
        self.check_fixture("fibonacci-recursive", fibonacci, 16)

    def test_postconditions(self):
        proof = "tests/SequenceProof.sol"
        settings = {
            "engine": "chc",
            "solvers": ["z3"],
            "targets": ["assert"],
            "showProvedSafe": True,
            "showUnproved": True,
            "timeout": 5000,
        }
        request = {
            "language": "Solidity",
            "sources": {proof: {"urls": [proof]}},
            "settings": {"modelChecker": settings},
        }
        output = subprocess.check_output(
            ["solc", "--base-path", ".", "--standard-json"],
            cwd=ROOT,
            input=json.dumps(request).encode(),
        )
        diagnostics = json.loads(output).get("errors", [])
        # solc exits successfully even for an unavailable solver or an unknown
        # result. Require positive CHC verdicts at four distinct assertions.
        proved = set()
        for entry in diagnostics:
            if entry["severity"] != "info" or entry.get("errorCode") != "9576":
                self.fail(entry["formattedMessage"])
            location = entry["sourceLocation"]
            self.assertEqual(location["file"], proof)
            proved.add(location["start"])
        self.assertEqual(len(proved), 4, "expected four distinct CHC proofs")


if __name__ == "__main__":
    unittest.main()
