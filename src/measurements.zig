const std = @import("std");

pub const BenchmarkResult = struct {
    name: []const u8,
    revm_mean: f64,
    ethrex_mean: f64,
    guillotine_mean: f64,
    guillotine_rust_mean: f64,
    guillotine_bun_mean: f64,
    guillotine_python_mean: f64,
    guillotine_go_mean: f64,
    geth_mean: f64,
};

pub const OverheadMeasurement = struct {
    revm_overhead: f64,
    ethrex_overhead: f64,
    guillotine_overhead: f64,
    guillotine_rust_overhead: f64,
    guillotine_bun_overhead: f64,
    guillotine_python_overhead: f64,
    guillotine_go_overhead: f64,
    geth_overhead: f64,
    py_evm_overhead: f64,
    ethereumjs_overhead: f64,
};

pub fn checkExit(term: std.process.Child.Term) !void {
    if (term != .Exited or term.Exited != 0) return error.HyperfineFailed;
}

const Report = struct {
    results: []const struct {
        command: []const u8,
        mean: std.json.Value,
        exit_codes: []const i32 = &.{},
    },

    fn parse(allocator: std.mem.Allocator, json: []const u8, count: usize) !std.json.Parsed(Report) {
        const parsed = std.json.parseFromSlice(Report, allocator, json, .{ .ignore_unknown_fields = true }) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return error.InvalidHyperfineReport,
        };
        errdefer parsed.deinit();
        if (parsed.value.results.len != count) return error.WrongMeasurementCount;
        return parsed;
    }

    // Match the labels supplied with -n. Array order is not an engine identifier.
    fn meanMs(self: Report, command: []const u8) !f64 {
        var measured: ?f64 = null;
        for (self.results) |row| {
            if (!std.mem.eql(u8, row.command, command)) continue;
            if (measured != null) return error.DuplicateMeasurement;
            for (row.exit_codes) |code| {
                if (code != 0) return error.HyperfineFailed;
            }
            const seconds: f64 = switch (row.mean) {
                .integer => |n| @floatFromInt(n),
                .float => |n| n,
                else => return error.InvalidMeasurement,
            };
            const ms = seconds * 1000;
            if (!std.math.isFinite(ms) or ms <= 0) return error.InvalidMeasurement;
            measured = ms;
        }
        return measured orelse error.MissingMeasurement;
    }
};

/// The caller owns the returned fixture name. All means are milliseconds.
pub fn parseBenchmark(allocator: std.mem.Allocator, name: []const u8, json: []const u8) !BenchmarkResult {
    const parsed = try Report.parse(allocator, json, 8);
    defer parsed.deinit();
    const report = parsed.value;
    var result = BenchmarkResult{
        .name = undefined,
        .revm_mean = try report.meanMs("revm"),
        .ethrex_mean = try report.meanMs("ethrex"),
        .guillotine_mean = try report.meanMs("guillotine"),
        .guillotine_rust_mean = try report.meanMs("guillotine-rust"),
        .guillotine_bun_mean = try report.meanMs("guillotine-bun"),
        .guillotine_python_mean = try report.meanMs("guillotine-python"),
        .guillotine_go_mean = try report.meanMs("guillotine-go"),
        .geth_mean = try report.meanMs("geth"),
    };
    result.name = try allocator.dupe(u8, name);
    return result;
}

pub fn parseOverhead(allocator: std.mem.Allocator, json: []const u8) !OverheadMeasurement {
    const parsed = try Report.parse(allocator, json, 10);
    defer parsed.deinit();
    const report = parsed.value;
    return .{
        .revm_overhead = try report.meanMs("revm"),
        .ethrex_overhead = try report.meanMs("ethrex"),
        .guillotine_overhead = try report.meanMs("guillotine"),
        .guillotine_rust_overhead = try report.meanMs("guillotine-rust"),
        .guillotine_bun_overhead = try report.meanMs("guillotine-bun"),
        .guillotine_python_overhead = try report.meanMs("guillotine-python"),
        .guillotine_go_overhead = try report.meanMs("guillotine-go"),
        .geth_overhead = try report.meanMs("geth"),
        .py_evm_overhead = try report.meanMs("py-evm"),
        .ethereumjs_overhead = try report.meanMs("ethereumjs"),
    };
}

// Parser fixtures only. These are abbreviated Hyperfine 1.19 exports from
// /usr/bin/true under the runner labels, deliberately in a different order.
// They do not measure EVM performance and never enter the generated report.
const rows =
    \\{"command":"geth","mean":0.010623180666666667,"exit_codes":[0,0,0]},
    \\{"command":"guillotine-bun","mean":0.010031125333333335},
    \\{"command":"ethrex","mean":0.011735111333333334},
    \\{"command":"guillotine","mean":0.0096635},
    \\{"command":"guillotine-rust","mean":0.009641166666666668},
    \\{"command":"guillotine-go","mean":0.012281305666666667},
    \\{"command":"revm","mean":0.010076249666666667},
    \\{"command":"guillotine-python","mean":0.009725389000000001}
;
const extra =
    \\,{"command":"py-evm","mean":0.011496222333333334},
    \\{"command":"ethereumjs","mean":0.010020652666666668}
;
const start = "{\"results\": [";
const finish = "]}";

test "Hyperfine labels map every engine and startup command to milliseconds" {
    const allocator = std.testing.allocator;
    const result = try parseBenchmark(allocator, "fixture", start ++ rows ++ finish);
    defer allocator.free(result.name);
    try std.testing.expectEqualStrings("fixture", result.name);
    const startup = try parseOverhead(allocator, start ++ rows ++ extra ++ finish);
    const expected = .{
        .revm = 10.076249666666667,
        .ethrex = 11.735111333333334,
        .guillotine = 9.6635,
        .guillotine_rust = 9.641166666666668,
        .guillotine_bun = 10.031125333333335,
        .guillotine_python = 9.725389000000001,
        .guillotine_go = 12.281305666666667,
        .geth = 10.623180666666667,
    };
    inline for (std.meta.fields(@TypeOf(expected))) |field| {
        const ms: f64 = @field(expected, field.name);
        try std.testing.expectApproxEqAbs(ms, @field(result, field.name ++ "_mean"), 1e-12);
        try std.testing.expectApproxEqAbs(ms, @field(startup, field.name ++ "_overhead"), 1e-12);
    }
    try std.testing.expectApproxEqAbs(@as(f64, 11.496222333333334), startup.py_evm_overhead, 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 10.020652666666668), startup.ethereumjs_overhead, 1e-12);
}

test "invalid means, failed commands and incomplete exports never become zero times" {
    const allocator = std.testing.allocator;
    const json = start ++ rows ++ finish;
    for ([_][]const u8{ "\"invalid\"", "\"0.01\"", "null", "true", "0", "-1", "1e308" }) |invalid| {
        const bad = try std.mem.replaceOwned(u8, allocator, json, "0.010623180666666667", invalid);
        defer allocator.free(bad);
        try std.testing.expectError(error.InvalidMeasurement, parseBenchmark(allocator, "fixture", bad));
    }
    try std.testing.expectError(error.InvalidHyperfineReport, parseBenchmark(allocator, "fixture", start ++ rows));
    try std.testing.expectError(error.WrongMeasurementCount, parseBenchmark(allocator, "fixture", start ++ finish));
    try std.testing.expectError(error.WrongMeasurementCount, parseOverhead(allocator, json));
    const missing = try std.mem.replaceOwned(u8, allocator, json, "\"mean\"", "\"median\"");
    defer allocator.free(missing);
    try std.testing.expectError(error.InvalidHyperfineReport, parseBenchmark(allocator, "fixture", missing));
    const wrong = try std.mem.replaceOwned(u8, allocator, json, "geth", "another-runner");
    defer allocator.free(wrong);
    try std.testing.expectError(error.MissingMeasurement, parseBenchmark(allocator, "fixture", wrong));
    const duplicate = try std.mem.replaceOwned(u8, allocator, json, "geth", "revm");
    defer allocator.free(duplicate);
    try std.testing.expectError(error.DuplicateMeasurement, parseBenchmark(allocator, "fixture", duplicate));
    const failed = try std.mem.replaceOwned(u8, allocator, json, "[0,0,0]", "[0,1,0]");
    defer allocator.free(failed);
    try std.testing.expectError(error.HyperfineFailed, parseBenchmark(allocator, "fixture", failed));
    try std.testing.expectError(error.HyperfineFailed, checkExit(.{ .Exited = 1 }));
    try std.testing.expectError(error.HyperfineFailed, checkExit(.{ .Signal = 9 }));
    try checkExit(.{ .Exited = 0 });
}
