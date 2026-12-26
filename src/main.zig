const std = @import("std");
const clap = @import("clap");
const fixture = @import("fixture.zig");
const measurements = @import("measurements.zig");
const c = @cImport({
    @cInclude("foundry_wrapper.h");
});
const Allocator = std.mem.Allocator;
const Args = std.ArrayList([]const u8);

const Workload = struct {
    config: fixture.Fixture,
    code: []const u8,
    companion: ?[]const u8,
};

fn cString(value: anytype) ?[]const u8 {
    if (value == null) return null;
    return std.mem.span(value);
}

fn artifactInfo(item: anytype) !fixture.Artifact {
    // Never select by index, even when the wrapper omits source paths.
    const T = @TypeOf(item);
    const name = if (@hasField(T, "contract_name")) cString(item.contract_name) else cString(item.name);
    const id = name orelse return error.MissingContractName;
    const sep = std.mem.lastIndexOfScalar(u8, id, ':');
    const source = if (@hasField(T, "source_path"))
        cString(item.source_path)
    else if (@hasField(T, "file_path"))
        cString(item.file_path)
    else if (@hasField(T, "source_file"))
        cString(item.source_file)
    else if (sep) |i| id[0..i] else null;
    return .{
        .name = if (sep) |i| id[i + 1 ..] else id,
        .source = source,
        .runtime = cString(item.deployed_bytecode),
    };
}

fn compileSolidity(arena: Allocator, dir: std.fs.Dir, config: fixture.Fixture) !Workload {
    const path = try dir.realpathAlloc(arena, config.contract);
    const path_z = try arena.dupeZ(u8, path);
    var settings = c.foundry_CompilerSettings{
        .optimizer_enabled = true,
        .optimizer_runs = 200,
        .evm_version = (try arena.dupeZ(u8, "cancun")).ptr,
        .remappings = null,
        .cache_enabled = false,
        .cache_path = null,
        .output_abi = true,
        .output_bytecode = true,
        .output_deployed_bytecode = true,
        .output_ast = false,
    };
    var result_ptr: ?*c.foundry_CompilationResult = null;
    var error_ptr: ?*c.foundry_FoundryError = null;
    const success = c.foundry_compile_file(path_z.ptr, &settings, &result_ptr, &error_ptr);
    defer if (error_ptr) |err| c.foundry_free_error(err);
    defer if (result_ptr) |result| c.foundry_free_compilation_result(result);
    if (success == 0) {
        if (error_ptr) |err| std.log.err("{s}", .{c.foundry_get_error_message(err)});
        return error.CompilationFailed;
    }
    const result = result_ptr orelse return error.NoCompilationResult;
    if (result.contracts_count == 0 or result.contracts == null) return error.NoContractsCompiled;
    const artifacts = try arena.alloc(fixture.Artifact, result.contracts_count);
    for (artifacts, 0..) |*artifact, i| artifact.* = try artifactInfo(result.contracts[i]);
    const code = try fixture.selectRuntime(arena, artifacts, path, config.contract_name);
    if (config.expected_bytecode) |file| {
        const reference = try dir.readFileAlloc(arena, file, 1024 * 1024);
        try fixture.verifyRuntime(code, reference);
    }
    return .{
        .config = config,
        .code = code,
        .companion = if (config.companion_contract) |name| try fixture.selectRuntime(arena, artifacts, path, name) else null,
    };
}

fn loadFixtures(arena: Allocator, dir: std.fs.Dir, only: ?[]const u8) ![]Workload {
    var files: Args = .empty;
    if (only) |name| {
        try files.append(arena, try std.fmt.allocPrint(arena, "{s}.json", .{name}));
    } else {
        var iter = dir.iterate();
        while (try iter.next()) |entry| {
            if (entry.kind == .file and std.mem.endsWith(u8, entry.name, ".json")) {
                try files.append(arena, try arena.dupe(u8, entry.name));
            }
        }
    }
    if (files.items.len == 0) return error.NoFixtures;
    std.sort.insertion([]const u8, files.items, {}, struct {
        fn less(_: void, a: []const u8, b: []const u8) bool {
            const priority = [_][]const u8{ "snailtracer.json", "erc20transfer.json", "erc20mint.json", "erc20approval.json", "ten-thousand-hashes.json", "bubblesort.json" };
            for (priority) |file| {
                if (std.mem.eql(u8, a, file)) return !std.mem.eql(u8, b, file);
                if (std.mem.eql(u8, b, file)) return false;
            }
            return std.mem.lessThan(u8, a, b);
        }
    }.less);
    var workloads: std.ArrayList(Workload) = .empty;
    for (files.items) |filename| {
        const text = dir.readFileAlloc(arena, filename, 1024 * 1024) catch |err| {
            std.log.err("{s}: {s}", .{ filename, @errorName(err) });
            return err;
        };
        const config = fixture.parseFixture(arena, text) catch |err| {
            std.log.err("{s}: {s}", .{ filename, @errorName(err) });
            if (err == error.OutOfMemory) return err;
            continue;
        };
        std.debug.print("Compiling {s} ({s}:{s})\n", .{ filename, config.contract, config.contract_name });
        const workload = compileSolidity(arena, dir, config) catch |err| {
            std.log.err("{s}: {s}:{s}: {s}", .{ filename, config.contract, config.contract_name, @errorName(err) });
            switch (err) {
                error.CompilationFailed, error.NoContractsCompiled, error.NoDeployedBytecode,
                error.MissingContractName, error.AmbiguousContract, error.ContractNotFound,
                error.InvalidHex, error.BytecodeMismatch, error.FileNotFound,
                => continue,
                else => return err,
            }
        };
        try workloads.append(arena, workload);
    }
    std.debug.print("Compiled {}/{} fixtures\n", .{ workloads.items.len, files.items.len });
    if (workloads.items.len != files.items.len) return error.IncompleteCompilation;
    return workloads.items;
}

// The only variable arguments are normalized hex and decimal numbers, so
// joining the very same argv for Hyperfine's shell-free mode is lossless.
fn command(arena: Allocator, index: usize, work: ?Workload) !Args {
    var argv: Args = .empty;
    const runner: measurements.Runner = @enumFromInt(index);
    const prefix: []const []const u8 = switch (runner) {
        .revm => &.{"./target/release/revm_runner"},
        .ethrex => &.{ "./target/release/revm_runner", "--evm", "ethrex" },
        .guillotine => &.{"./zig-out/bin/guillotine-runner"},
        .@"guillotine-rust" => &.{"./target/release/guillotine_runner"},
        .@"guillotine-go" => &.{"./zig-out/bin/guillotine-go-runner"},
        .@"guillotine-bun" => &.{ "bun", "src/guillotine_bun_runner.ts" },
        .@"guillotine-python" => &.{ ".venv/bin/python", "src/guillotine_python_runner.py" },
        .geth => &.{"./zig-out/bin/geth-runner"},
        .@"py-evm" => &.{ ".venv/bin/python", "./zig-out/bin/py-evm-runner" },
        .ethereumjs => &.{ "node", "./zig-out/bin/ethereumjs-runner.mjs" },
    };
    try argv.appendSlice(arena, prefix);
    const code = if (work) |w| w.code else "0x00";
    const data = if (work) |w| w.config.calldata else "0x";
    const gas = if (work) |w| try std.fmt.allocPrint(arena, "{}", .{w.config.gas_limit}) else "30000000";
    if (runner == .@"guillotine-rust") {
        try argv.appendSlice(arena, &.{ code, data, gas });
    } else {
        try argv.appendSlice(arena, &.{ "--bytecode", code, "--calldata", data, "--gas-limit", gas });
    }
    if (work) |w| {
        if (w.companion) |companion| try argv.appendSlice(arena, &.{ "--companion-code", companion });
    } else try argv.append(arena, "--measure-startup");
    return argv;
}

fn preflight(arena: Allocator, work: Workload) !measurements.Selection {
    var selected: measurements.Selection = @splat(false);
    var reference: ?[]const u8 = null;
    var mismatch = false;
    for (0..measurements.workload_count) |i| {
        var argv = try command(arena, i, work);
        try argv.append(arena, "--check");
        const result = std.process.Child.run(.{
            .allocator = arena,
            .argv = argv.items,
            .max_output_bytes = 4 * 1024 * 1024,
        }) catch |err| {
            std.log.err("{s}: cannot launch {s}: {s}", .{ work.config.name, measurements.names[i], @errorName(err) });
            return err;
        };
        if (!measurements.succeeded(result.term)) {
            std.log.err("{s}: {s} failed ({any}) {s}", .{ work.config.name, measurements.names[i], result.term, result.stderr });
            continue;
        }
        const output = std.mem.trim(u8, result.stdout, " \r\n\t");
        if (!std.mem.startsWith(u8, output, "0x")) return error.InvalidRunnerOutput;
        const bytes = try fixture.digits(output);
        if (work.config.expected_output) |expected| {
            if (!std.ascii.eqlIgnoreCase(try fixture.digits(expected), bytes)) {
                std.log.err("{s}: {s} returned unexpected bytes", .{ work.config.name, measurements.names[i] });
                continue;
            }
        }
        if (reference) |expected| {
            if (!std.ascii.eqlIgnoreCase(expected, output)) {
                std.log.err("{s}: {s} returned different bytes, excluding this fixture", .{ work.config.name, measurements.names[i] });
                mismatch = true;
            }
        } else reference = output;
        selected[i] = true;
    }
    // No oracle is available to decide which side of a disagreement is right.
    if (mismatch) selected = @splat(false);
    return selected;
}

fn hyperfine(allocator: Allocator, work: ?Workload, selected: measurements.Selection, export_path: ?[]const u8) !measurements.Means {
    var scratch = std.heap.ArenaAllocator.init(allocator);
    defer scratch.deinit();
    const a = scratch.allocator();
    const runs: u32 = if (work) |w| w.config.num_runs else 10;
    const warmup: u32 = if (work) |w| w.config.warmup else 3;
    var argv: Args = .empty;
    try argv.appendSlice(a, &.{
        "hyperfine", "--shell=none",
        "--warmup", try std.fmt.allocPrint(a, "{}", .{warmup}),
        "--runs", try std.fmt.allocPrint(a, "{}", .{runs}),
    });
    if (export_path) |path| try argv.appendSlice(a, &.{ "--export-json", path, "--style", "basic" });
    var count: usize = 0;
    for (selected, 0..) |enabled, i| {
        if (!enabled) continue;
        const cmd = try command(a, i, work);
        try argv.appendSlice(a, &.{ "-n", measurements.names[i], try std.mem.join(a, " ", cmd.items) });
        count += 1;
    }
    if (count == 0) return measurements.empty;
    const label: []const u8 = if (work) |w| w.config.name else "startup";
    var child = std.process.Child.init(argv.items, a);
    child.stderr_behavior = .Inherit;
    child.stdout_behavior = .Inherit;
    const term = child.spawnAndWait() catch |err| {
        std.log.err("{s}: cannot run hyperfine: {s}", .{ label, @errorName(err) });
        return err;
    };
    if (!measurements.succeeded(term)) {
        std.log.err("{s}: hyperfine failed ({any})", .{ label, term });
        return error.HyperfineFailed;
    }
    const path = export_path orelse return measurements.empty;
    const json = std.fs.cwd().readFileAlloc(a, path, 16 * 1024 * 1024) catch |err| {
        std.log.err("{s}: hyperfine export unavailable: {s}", .{ label, @errorName(err) });
        return err;
    };
    return measurements.parseExport(a, json, selected, runs) catch |err| {
        std.log.err("{s}: invalid hyperfine export: {s}", .{ label, @errorName(err) });
        return err;
    };
}

fn run(allocator: Allocator, workloads: []const Workload, results: bool) !void {
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const tmp = try std.fmt.allocPrint(a, ".bench-{x}", .{std.crypto.random.int(u128)});
    if (results) try std.fs.cwd().makeDir(tmp);
    defer if (results) std.fs.cwd().deleteTree(tmp) catch |err| {
        std.log.warn("Cannot remove {s}: {s}", .{ tmp, @errorName(err) });
    };
    const startup = if (results)
        try hyperfine(allocator, null, @splat(true), try std.fs.path.join(a, &.{ tmp, "startup.json" }))
    else
        measurements.empty;
    var rows: std.ArrayList(measurements.Row) = .empty;
    var incomplete = false;
    for (workloads, 0..) |work, i| {
        var scratch = std.heap.ArenaAllocator.init(allocator);
        defer scratch.deinit();
        const config = work.config;
        std.debug.print("\n=== Benchmark: {s} ===\n", .{config.name});
        const selected = try preflight(scratch.allocator(), work);
        for (selected[0..measurements.workload_count]) |ok| {
            if (!ok) incomplete = true;
        }
        const path = if (results) try std.fmt.allocPrint(a, "{s}/{}.json", .{ tmp, i }) else null;
        const raw = try hyperfine(allocator, work, selected, path);
        if (results) try rows.append(a, .{
            .name = config.name,
            .source = config.contract,
            .contract = config.contract_name,
            .runtime_id = std.hash.Wyhash.hash(std.hash.Wyhash.hash(0, work.code), work.companion orelse ""),
            .raw = raw,
        });
    }
    if (results) {
        const file = if (incomplete) "results.partial.md" else "results.md";
        try measurements.publish(std.fs.cwd(), file, rows.items, startup);
        std.debug.print("Report written to {s}\n", .{file});
    }
    if (incomplete) return error.IncompleteBenchmarks;
}

pub fn main() !void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const params = comptime clap.parseParamsComptime(
        \\-h, --help              Display this help and exit.
        \\-v, --version           Output version information and exit.
        \\-f, --fixture <STR>     Run specific fixture by name.
        \\-d, --dir <STR>         Directory containing fixtures. [default: "./fixtures"]
        \\-c, --compile-only      Only compile contracts, don't run benchmarks.
        \\-r, --results           Generate results.md file with benchmark summary.
        \\
    );

    const parsers = comptime .{
        .STR = clap.parsers.string,
    };

    var diag = clap.Diagnostic{};
    var res = clap.parse(clap.Help, &params, parsers, .{
        .diagnostic = &diag,
        .allocator = allocator,
    }) catch |err| {
        try diag.reportToFile(.stderr(), err);
        return err;
    };
    defer res.deinit();

    if (res.args.help != 0) {
        return clap.helpToFile(.stdout(), clap.Help, &params, .{});
    }

    if (res.args.version != 0) {
        const stdout = std.fs.File.stdout();
        var buf: [1024]u8 = undefined;
        var writer = stdout.writer(&buf);
        try writer.interface.print("bench version 0.1.0\n", .{});
        try writer.interface.flush();
        return;
    }

    const compile_only = res.args.@"compile-only" != 0;
    const results = res.args.results != 0;
    if (compile_only and results) {
        std.log.err("--compile-only and --results cannot be combined", .{});
        return error.IncompatibleOptions;
    }
    var dir = try std.fs.cwd().openDir(res.args.dir orelse "./fixtures", .{ .iterate = true });
    defer dir.close();
    const workloads = try loadFixtures(allocator, dir, res.args.fixture);
    if (!compile_only) try run(std.heap.page_allocator, workloads, results);
}

test {
    _ = fixture;
    _ = measurements;
}
