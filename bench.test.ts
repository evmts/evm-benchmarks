import { afterEach, beforeEach, expect, test } from "bun:test";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

// Needs the real CLI (`zig build`), but no runners: a stub replaces Hyperfine.
const bench = resolve(process.env.BENCH_BIN ?? "zig-out/bin/bench");
const cli = test.skipIf(!existsSync(bench));

let dir: string;

beforeEach(() => {
  dir = mkdtempSync(join(tmpdir(), "bench-cli-"));
  mkdirSync(join(dir, "bin"));
  mkdirSync(join(dir, "fixtures"));
  // Logs each call, fails for calldata 0xbad0, and otherwise reports 250 ms
  // for every named command.
  writeFileSync(
    join(dir, "bin/hyperfine"),
    `#!/bin/sh
echo "$*" >> "${dir}/calls"
case "$*" in *0xbad0*) exit 1 ;; *"--export-json"*) ;; *) exit 0 ;; esac
sep=""
printf '{"results":['
while [ $# -gt 0 ]; do
  if [ "$1" = "-n" ]; then
    printf '%s{"command":"%s","mean":0.25,"times":[0.25],"exit_codes":[0]}' "$sep" "$2"
    sep=","
  fi
  shift
done
printf ']}'
`,
    { mode: 0o755 },
  );
});

afterEach(() => rmSync(dir, { recursive: true, force: true }));

function fixture(name: string, calldata: string, body = "") {
  writeFileSync(
    join(dir, "fixtures", `${name}.json`),
    JSON.stringify({ name, num_runs: 1, solc_version: "0.8.17", contract: `${name}.sol`, calldata, warmup: 0 }),
  );
  writeFileSync(
    join(dir, "fixtures", `${name}.sol`),
    `// SPDX-License-Identifier: MIT\npragma solidity ^0.8.17;\ncontract C { ${body} }\n`,
  );
}

function run(...args: string[]) {
  const child = Bun.spawnSync([bench, ...args], {
    cwd: dir,
    env: { ...process.env, PATH: `${join(dir, "bin")}:${process.env.PATH}` },
  });
  const calls = existsSync(join(dir, "calls")) ? readFileSync(join(dir, "calls"), "utf8").trim().split("\n") : [];
  return { code: child.exitCode, output: `${child.stdout}${child.stderr}`, calls };
}

cli("a failed benchmark makes the single-fixture run fail", () => {
  fixture("bad", "0xbad0");
  expect(run("-f", "bad").code).not.toBe(0);
});

cli("a failed benchmark does not stop later fixtures, but the run fails", () => {
  fixture("bad", "0xbad0");
  fixture("good", "0x01");
  const result = run();
  expect(result.calls).toHaveLength(2);
  expect(result.output).toContain("1 fixture(s) failed");
  expect(result.code).not.toBe(0);
});

cli("a compile failure makes compile-only mode fail", () => {
  fixture("broken", "0x01", "not solidity");
  expect(run("-c").code).not.toBe(0);
});

cli("passing fixtures exit 0", () => {
  fixture("good", "0x01");
  expect(run().code).toBe(0);
  expect(run("-c").code).toBe(0);
  expect(run("-f", "good").code).toBe(0);
});

cli("--results rejects a single fixture and leaves results.md alone", () => {
  fixture("good", "0x01");
  writeFileSync(join(dir, "results.md"), "full report");
  const result = run("-f", "good", "-r");
  expect(result.code).not.toBe(0);
  expect(result.calls).toHaveLength(0);
  expect(readFileSync(join(dir, "results.md"), "utf8")).toBe("full report");
});

cli("--results times each fixture once and says startup is included", () => {
  fixture("good", "0x01");
  const result = run("-r");
  expect(result.code).toBe(0);
  // One startup check and one benchmark.
  expect(result.calls).toHaveLength(2);
  const report = readFileSync(join(dir, "results.md"), "utf8");
  expect(report).toContain("including startup");
  expect(report).toContain("250.00");
});
