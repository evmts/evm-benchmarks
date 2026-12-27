import { expect, test } from "bun:test";

// Use only shell functions so a regression cannot start real builds or downloads.
function run(args: string[], zigStatus = 0) {
  const result = Bun.spawnSync({
    cmd: ["/bin/bash", "-c", `
      zig() { echo "zig $*"; return "$ZIG_STATUS"; }
      bunx() { echo "bunx $*"; }
      source ./run.sh
    `, "run.sh", ...args],
    cwd: import.meta.dir,
    env: { PATH: "/nonexistent", ZIG_STATUS: String(zigStatus) },
  });
  return {
    status: result.exitCode,
    calls: result.stdout.toString().split("\n").filter(line => /^(zig|bunx) /.test(line)),
    error: result.stderr.toString(),
  };
}

test("only the full suite serves results after a successful build", () => {
  expect(run([])).toEqual({
    status: 0,
    calls: ["zig build benchmark", "bunx markserv ./results.md"],
    error: "",
  });
});

test("setup only builds the runners", () => {
  expect(run(["setup"])).toEqual({ status: 0, calls: ["zig build"], error: "" });
});

test("fixture stems select the single benchmark target", () => {
  for (const name of ["factorial", "factorial-recursive", "erc20mint"]) {
    expect(run([name])).toEqual({
      status: 0,
      calls: [`zig build benchmark-single -Dbench=${name}`],
      error: "",
    });
  }
});

test("invalid arguments never launch a command", () => {
  for (const args of [[""], ["missing"], ["--bad"], ["factorial.json"],
    ["../fixtures/factorial"], ["factorial", "storage"], ["setup", "extra"]]) {
    const result = run(args);
    expect(result.status).toBe(2);
    expect(result.calls).toEqual([]);
    expect(result.error).toContain("Usage");
  }
});

test("build failures propagate without serving stale results", () => {
  for (const args of [[], ["setup"], ["factorial"]]) {
    const result = run(args, 17);
    expect(result.status).toBe(17);
    expect(result.calls).toHaveLength(1);
  }
});
