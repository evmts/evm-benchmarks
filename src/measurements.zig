const std = @import("std");

pub const Runner = enum {
    revm,
    ethrex,
    guillotine,
    @"guillotine-rust",
    @"guillotine-go",
    @"guillotine-bun",
    @"guillotine-python",
    geth,
    // The remaining adapters are startup-only.
    @"py-evm",
    ethereumjs,
};
pub const names = std.meta.fieldNames(Runner);
pub const workload_count = @intFromEnum(Runner.@"py-evm");
pub const Selection = [names.len]bool;
pub const Means = [names.len]?f64; // milliseconds
pub const empty: Means = @splat(null);

pub fn succeeded(term: std.process.Child.Term) bool {
    return switch (term) {
        .Exited => |status| status == 0,
        else => false,
    };
}

fn seconds(v: std.json.Value) !f64 {
    const value: f64 = switch (v) {
        .integer => |n| @floatFromInt(n),
        .float => |n| n,
        else => return error.InvalidDuration,
    };
    if (value <= 0 or !std.math.isFinite(value * 1000)) return error.InvalidDuration;
    return value;
}

const Export = struct {
    results: []const struct {
        command: []const u8,
        mean: std.json.Value,
        times: []const std.json.Value,
        exit_codes: []const std.json.Value,
    },
};

pub fn parseExport(allocator: std.mem.Allocator, json: []const u8, selected: Selection, runs: u32) !Means {
    const parsed = try std.json.parseFromSlice(Export, allocator, json, .{ .ignore_unknown_fields = true });
    defer parsed.deinit();
    var means = empty;
    for (parsed.value.results) |item| {
        const i = for (names, 0..) |name, index| {
            if (std.mem.eql(u8, name, item.command)) break index;
        } else return error.UnknownCommand;
        if (!selected[i] or means[i] != null) return error.UnexpectedCommand;
        if (runs == 0 or item.times.len != runs or item.exit_codes.len != runs) return error.IncompleteSamples;
        var sum: f64 = 0;
        for (item.times, item.exit_codes) |sample, status| {
            if (status != .integer or status.integer != 0) return error.FailedSample;
            sum += try seconds(sample);
        }
        const mean = try seconds(item.mean);
        if (!std.math.isFinite(sum) or !std.math.approxEqRel(f64, mean, sum / @as(f64, @floatFromInt(runs)), 1e-6)) return error.InconsistentMean;
        means[i] = mean * 1000;
    }
    for (selected, means) |wanted, mean| {
        if (wanted and mean == null) return error.IncompleteExport;
    }
    return means;
}

pub const Row = struct {
    name: []const u8,
    source: []const u8,
    contract: []const u8,
    runtime_id: u64,
    raw: Means = empty,

    pub fn complete(self: Row) bool {
        for (self.raw[0..workload_count]) |v| if (v == null) return false;
        return true;
    }
};

// The harness performs exactly one execution per process on every runner.
fn adjusted(raw: ?f64, baseline: ?f64) ?f64 {
    const elapsed = (raw orelse return null) - (baseline orelse return null);
    return if (elapsed > 0) elapsed else null;
}

const Stats = struct {
    total: f64 = 0,
    count: usize = 0,

    fn observe(self: *Stats, sample: ?f64) void {
        self.total += sample orelse return;
        self.count += 1;
    }

    fn mean(self: Stats) ?f64 {
        if (self.count == 0) return null;
        return self.total / @as(f64, @floatFromInt(self.count));
    }
};

fn tableHeader(out: *std.Io.Writer, ranked: bool) !void {
    try out.writeAll("| Benchmark |");
    for (names[0..workload_count]) |name| try out.print(" {s} |", .{name});
    if (ranked) try out.writeAll(" Fastest |");
    try out.writeAll("\n|---|");
    for (0..workload_count) |_| try out.writeAll("---:|");
    if (ranked) try out.writeAll("---|");
    try out.writeAll("\n");
}

fn writeMean(out: *std.Io.Writer, mean: ?f64, missing: []const u8) !void {
    if (mean) |ms| {
        try out.print(" {d:.6} |", .{ms});
    } else {
        try out.print(" {s} |", .{missing});
    }
}

pub fn report(out: *std.Io.Writer, rows: []const Row, startup: Means) !void {
    if (rows.len == 0) return error.NoFixtures;
    for (startup) |v| if (v == null) return error.MissingStartup;
    const complete = for (rows) |row| {
        if (!row.complete()) break false;
    } else true;
    try out.writeAll("# EVM benchmark results\n\n");
    if (!complete) try out.writeAll("**Incomplete run.** Some runners failed preflight or disagreed on output.\n\n");
    try out.writeAll("One execution per process. Adjusted times in ms subtract the startup mean. " ++
        "Failed checks and differences at or below zero (noise) are excluded from rankings and averages.\n\n");
    try tableHeader(out, true);
    var stats: [workload_count]Stats = @splat(.{});
    var shared: [workload_count]Stats = @splat(.{});
    var successes: [workload_count]usize = @splat(0);
    for (rows) |row| {
        try out.print("| {s} |", .{row.name});
        var fastest: []const u8 = "N/A";
        var best = std.math.inf(f64);
        var all = true;
        for (0..workload_count) |i| {
            if (row.raw[i] != null) successes[i] += 1;
            const value = adjusted(row.raw[i], startup[i]);
            stats[i].observe(value);
            try writeMean(out, value, if (row.raw[i] == null) "failed" else "noise");
            if (value) |ms| {
                if (ms < best) {
                    fastest = names[i];
                    best = ms;
                } else if (ms == best) {
                    fastest = "tie";
                }
            } else all = false;
        }
        if (all) {
            for (0..workload_count) |i| shared[i].observe(adjusted(row.raw[i], startup[i]));
        }
        try out.print(" {s} |\n", .{fastest});
    }
    try out.print("\n## Summary\n\nShared means include only the {}/{} fixtures with positive adjusted times on every runner.\n\n", .{ shared[0].count, rows.len });
    try out.writeAll("| Runner | Successful | Ranked | Mean (ms) | Shared mean (ms) | Startup (ms) |\n|---|---:|---:|---:|---:|---:|\n");
    for (names, 0..) |name, i| {
        try out.print("| {s} |", .{name});
        if (i < workload_count) {
            try out.print(" {}/{} | {}/{} |", .{ successes[i], rows.len, stats[i].count, rows.len });
            try writeMean(out, stats[i].mean(), "N/A");
            try writeMean(out, shared[i].mean(), "N/A");
        } else try out.writeAll(" startup only | — | — | — |");
        try writeMean(out, startup[i], "N/A");
        try out.writeAll("\n");
    }
    try out.writeAll("\n## Raw process means (ms)\n\nRuntime IDs are Wyhash fingerprints of the compiled hex and any companion runtime.\n\n");
    try tableHeader(out, false);
    for (rows) |row| {
        try out.print("| {s} (\x60{s}:{s}\x60, {x}) |", .{ row.name, row.source, row.contract, row.runtime_id });
        for (row.raw[0..workload_count]) |value| try writeMean(out, value, "failed");
        try out.writeAll("\n");
    }
}

// Create a sibling exclusively so concurrent writers never share a file.
// The old report stays intact through formatting, flush, sync and close.
pub fn publish(dir: std.fs.Dir, destination: []const u8, rows: []const Row, startup: Means) !void {
    return publishWith(dir, destination, rows, startup, report);
}

fn publishWith(dir: std.fs.Dir, destination: []const u8, rows: []const Row, startup: Means, comptime write: anytype) !void {
    var path: [80]u8 = undefined;
    const tmp = try std.fmt.bufPrint(&path, ".bench-report-{x}.tmp", .{std.crypto.random.int(u128)});
    const file = try dir.createFile(tmp, .{ .exclusive = true });
    errdefer dir.deleteFile(tmp) catch {};
    {
        defer file.close();
        var buffer: [4096]u8 = undefined;
        var writer = file.writer(&buffer);
        try write(&writer.interface, rows, startup);
        try writer.interface.flush();
        try file.sync();
    }
    try dir.rename(tmp, destination);
}

test "export validates named commands, sample counts, statuses and means" {
    const a = std.testing.allocator;
    const revm =
        \\{"command":"revm","mean":0.012,"times":[0.012],"exit_codes":[0]}
    ;
    const ethrex =
        \\{"command":"ethrex","mean":0.009,"times":[0.009],"exit_codes":[0]}
    ;
    const start = "{\"results\":[";
    var selection: Selection = @splat(false);
    selection[0] = true;
    selection[1] = true;
    const values = try parseExport(a, start ++ ethrex ++ "," ++ revm ++ "]}", selection, 1);
    try std.testing.expectApproxEqAbs(@as(f64, 2), adjusted(values[0], 10).?, 1e-9);
    try std.testing.expect(adjusted(values[1], 10) == null);
    try std.testing.expectError(error.IncompleteExport, parseExport(a, start ++ revm ++ "]}", selection, 1));
    try std.testing.expectError(error.UnexpectedCommand, parseExport(a, start ++ revm ++ "," ++ revm ++ "]}", selection, 1));
    try std.testing.expectError(error.IncompleteSamples, parseExport(a, start ++ revm ++ "]}", selection, 2));
    const failed =
        \\{"command":"revm","mean":1,"times":[1],"exit_codes":[1]}
    ;
    try std.testing.expectError(error.FailedSample, parseExport(a, start ++ failed ++ "]}", selection, 1));
    const malformed =
        \\{"command":"revm","mean":"0.1","times":[0.1],"exit_codes":[0]}
    ;
    try std.testing.expectError(error.InvalidDuration, parseExport(a, start ++ malformed ++ "]}", selection, 1));
    const inconsistent =
        \\{"command":"revm","mean":0.1,"times":[2],"exit_codes":[0]}
    ;
    try std.testing.expectError(error.InconsistentMean, parseExport(a, start ++ inconsistent ++ "]}", selection, 1));
    try std.testing.expect(!succeeded(.{ .Exited = 1 }));
    try std.testing.expect(!succeeded(.{ .Signal = 9 }));
    try std.testing.expect(!succeeded(.{ .Stopped = 1 }));
    try std.testing.expect(!succeeded(.{ .Unknown = 1 }));
}

test "coverage excludes failures and compares like fixtures" {
    var rows = [_]Row{.{ .name = "test", .source = "Test.sol", .contract = "Test", .runtime_id = 1, .raw = @splat(12) }} ** 3;
    rows[1].raw[0] = 14;
    rows[2].raw[0] = null;
    rows[1].raw[1] = 10;
    var out = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer out.deinit();
    try report(&out.writer, &rows, @splat(10));
    try std.testing.expect(std.mem.indexOf(u8, out.written(), "| revm | 2/3 | 2/3 | 3.000000 | 2.000000 |") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.written(), "| ethrex | 3/3 | 2/3 |") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.written(), "1/3 fixtures") != null);
}

test "publication failure keeps the previous report" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(.{ .sub_path = "results.md", .data = "previous" });
    const fail = struct {
        fn midway(out: *std.Io.Writer, _: []const Row, _: Means) !void {
            try out.writeAll("# Partial report");
            try out.flush();
            return error.InjectedFailure;
        }
    }.midway;
    try std.testing.expectError(error.InjectedFailure, publishWith(tmp.dir, "results.md", &.{}, empty, fail));
    try std.testing.expectError(error.NoFixtures, publish(tmp.dir, "results.md", &.{}, empty));
    const old = try tmp.dir.readFileAlloc(std.testing.allocator, "results.md", 1024);
    defer std.testing.allocator.free(old);
    try std.testing.expectEqualStrings("previous", old);
}
