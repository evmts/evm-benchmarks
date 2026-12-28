import { expect, test } from "bun:test";
import { readdirSync } from "node:fs";
import { join } from "node:path";

// Use only shell functions so a regression cannot start real builds or downloads.
function run(args: string[], zigStatus = 0, hasViewer = true) {
  const result = Bun.spawnSync({
    cmd: ["/bin/bash", "-c", `
      zig() { echo "zig $*"; return "$ZIG_STATUS"; }
      if [[ $HAS_VIEWER == true ]]; then bunx() { echo "bunx $*"; }; fi
      source ./run.sh
    `, "run.sh", ...args],
    cwd: import.meta.dir,
    env: { PATH: "/nonexistent", ZIG_STATUS: String(zigStatus), HAS_VIEWER: String(hasViewer) },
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

test("every documented benchmark selects a fixture and every fixture is documented", async () => {
  const readme = await Bun.file(join(import.meta.dir, "README.md")).text();
  const catalog = readme.split("### Available benchmarks")[1].split("### Command-line options")[0];
  const names = Array.from(catalog.matchAll(/^\| \x60([^\x60]+)\x60 \|/gm), match => match[1]);
  const fixtures = readdirSync(join(import.meta.dir, "fixtures"))
    .filter(name => name.endsWith(".json"))
    .map(name => name.slice(0, -5));
  expect(names.sort()).toEqual(fixtures.sort());
  for (const name of names) {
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

test("a missing results viewer stops only full runs before building", () => {
  const full = run([], 0, false);
  expect(full.status).toBe(1);
  expect(full.calls).toEqual([]);
  expect(full.error).toContain("bunx");
  expect(run(["setup"], 0, false).calls).toEqual(["zig build"]);
  expect(run(["factorial"], 0, false).calls).toEqual(["zig build benchmark-single -Dbench=factorial"]);
});
