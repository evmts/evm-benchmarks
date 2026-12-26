"""Root package tests. No language toolchains or EVM dependencies required."""

import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "fixtures"


class FixtureTests(unittest.TestCase):
    def test_inventory_and_contract_identities(self):
        names = set()
        for path in FIXTURES.glob("*.json"):
            data = json.loads(path.read_text())
            self.assertEqual(data["name"], path.stem)
            names.add(path.stem)
            source = FIXTURES / data["contract"]
            contracts = re.findall(r"^contract (\w+)", source.read_text(), re.MULTILINE)
            self.assertIn(data.get("contract_name", source.stem), contracts)
            if "companion_contract" in data:
                self.assertIn(data["companion_contract"], contracts)
            self.assertRegex(data["calldata"], r"^0x(?:[a-fA-F0-9]{2}){4,}$")
        self.assertEqual(len(names), 34)
        listed = re.findall(r"^\| `([\w-]+)` \|", (ROOT / "README.md").read_text(), re.MULTILINE)
        self.assertCountEqual(names, listed)

    def test_calldata_roundtrip(self):
        data = bytes.fromhex(json.loads((FIXTURES / "calldata.json").read_text())["calldata"][2:])
        payload = b"Hello world, this is some test data for benchmarking calldata operations"
        self.assertEqual(len(payload), 72)
        self.assertEqual(data[:4], bytes.fromhex("3c1d9500"))
        start = 4 + int.from_bytes(data[4:36], "big")
        self.assertEqual(start, 36)
        length = int.from_bytes(data[start:start + 32], "big")
        self.assertEqual(length, len(payload))
        self.assertEqual(data[start + 32:], payload + bytes(-length % 32))

    def test_build_graph(self):
        build = (ROOT / "build.zig").read_text()
        for step in ("benchmark_cmd", "single_bench_cmd"):
            self.assertIn(f"    {step}.step.dependOn(b.getInstallStep());", build)
        self.assertIn("b.installArtifact(guillotine_exe);", build)
        self.assertNotRegex(build, r"(pip3?|npm) install|npm ci|chmod \+x src/")


class ShellTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.directory = Path(temp.name)
        shutil.copy(ROOT / "run.sh", self.directory)
        (self.directory / "fixtures").mkdir()
        (self.directory / "fixtures/factorial.json").touch()
        (self.directory / ".venv/bin").mkdir(parents=True)
        for name in ("zig", "go", "cargo", "bun", "node", "npm", "python3",
                     ".venv/bin/python", "hyperfine", "markserv"):
            command = self.directory / name
            command.write_text("""#!/bin/bash
echo "${0##*/} $*" >> calls
if [[ "$*" == "build benchmark" ]]; then
    [[ -z "$FAIL" ]] || exit 7
    echo complete > results.md
fi
""")
            command.chmod(0o755)

    def invoke(self, *args, status=0):
        calls = self.directory / "calls"
        calls.write_text("")
        result = subprocess.run(["/bin/bash", "run.sh", *args], cwd=self.directory,
                                capture_output=True, text=True,
                                env={"PATH": f"{self.directory}:/usr/bin:/bin",
                                     "FAIL": "yes" if status == 7 else ""})
        self.assertEqual(result.returncode, status, result.stderr)
        return calls.read_text().splitlines()

    def test_modes(self):
        self.assertEqual(self.invoke("setup"), [
            "python3 -m venv .venv", "python -m pip install -r requirements.txt",
            "npm ci", "zig build"])
        self.assertEqual(self.invoke("factorial"), ["zig build benchmark-single -Dbench=factorial"])
        self.assertEqual(self.invoke(), ["zig build benchmark"])
        self.assertEqual(self.invoke("--serve"), ["zig build benchmark", "markserv ./results.md"])
        self.assertEqual(self.invoke("--serve", status=7), ["zig build benchmark"])
        self.assertEqual(self.invoke("missing", status=2), [])
        self.assertEqual(self.invoke("factorial", "extra", status=2), [])


if __name__ == "__main__":
    unittest.main()
