const std = @import("std");

pub const Fixture = struct {
    name: []const u8,
    num_runs: u32,
    solc_version: []const u8,
    contract: []const u8,
    calldata: []const u8,
    warmup: u32 = 3,
    gas_limit: u64 = 30_000_000,
};

fn stringField(object: std.json.ObjectMap, key: []const u8) ![]const u8 {
    const value = object.get(key) orelse return error.MissingFixtureField;
    return switch (value) {
        .string => |s| s,
        else => error.InvalidFixtureField,
    };
}

fn unsigned(comptime T: type, value: std.json.Value) !T {
    return switch (value) {
        .integer => |n| std.math.cast(T, n) orelse error.InvalidFixtureNumber,
        // The JSON parser preserves integer literals outside i64 as text.
        .number_string => |digits| std.fmt.parseUnsigned(T, digits, 10) catch error.InvalidFixtureNumber,
        else => error.InvalidFixtureNumber,
    };
}

/// Parse an object and own its strings independently of the input.
/// Release a successful result with freeFixture using the same allocator.
pub fn parseFixture(allocator: std.mem.Allocator, json_text: []const u8) !Fixture {
    const parsed = try std.json.parseFromSlice(std.json.Value, allocator, json_text, .{});
    defer parsed.deinit();
    if (parsed.value != .object) return error.ExpectedFixtureObject;
    const object = parsed.value.object;

    const runs = try unsigned(u32, object.get("num_runs") orelse return error.MissingFixtureField);
    if (runs == 0) return error.InvalidFixtureNumber;
    var result: Fixture = .{
        .name = try stringField(object, "name"),
        .num_runs = runs,
        .solc_version = try stringField(object, "solc_version"),
        .contract = try stringField(object, "contract"),
        .calldata = try stringField(object, "calldata"),
    };
    if (object.get("warmup")) |value| result.warmup = try unsigned(u32, value);
    if (object.get("gas_limit")) |value| result.gas_limit = try unsigned(u64, value);

    // Validate the entire object before copying any strings out of the parse arena.
    result.name = try allocator.dupe(u8, result.name);
    errdefer allocator.free(result.name);
    result.solc_version = try allocator.dupe(u8, result.solc_version);
    errdefer allocator.free(result.solc_version);
    result.contract = try allocator.dupe(u8, result.contract);
    errdefer allocator.free(result.contract);
    result.calldata = try allocator.dupe(u8, result.calldata);
    return result;
}

pub fn freeFixture(allocator: std.mem.Allocator, fixture: Fixture) void {
    allocator.free(fixture.name);
    allocator.free(fixture.solc_version);
    allocator.free(fixture.contract);
    allocator.free(fixture.calldata);
}

const fields =
    \\"name":"factorial","solc_version":"0.8.17","contract":"Factorial.sol","calldata":"0x"
;

fn checkOwnership(allocator: std.mem.Allocator) !void {
    var input = ("{" ++ fields ++ ",\"num_runs\":5}").*;
    const fixture = try parseFixture(allocator, &input);
    defer freeFixture(allocator, fixture);
    @memset(&input, 0);
    try std.testing.expectEqualStrings("factorial", fixture.name);
    try std.testing.expectEqualStrings("0.8.17", fixture.solc_version);
    try std.testing.expectEqualStrings("Factorial.sol", fixture.contract);
    try std.testing.expectEqualStrings("0x", fixture.calldata);
    try std.testing.expectEqual(5, fixture.num_runs);
    try std.testing.expectEqual(3, fixture.warmup);
    try std.testing.expectEqual(30_000_000, fixture.gas_limit);
}

test "defaults and independent ownership, including every allocation failure" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, checkOwnership, .{});
}

test "explicit zero warmup and full-width unsigned limits" {
    const fixture = try parseFixture(std.testing.allocator, "{" ++ fields ++
        ",\"num_runs\":4294967295,\"warmup\":0,\"gas_limit\":18446744073709551615,\"extra\":true}");
    defer freeFixture(std.testing.allocator, fixture);
    try std.testing.expectEqual(std.math.maxInt(u32), fixture.num_runs);
    try std.testing.expectEqual(0, fixture.warmup);
    try std.testing.expectEqual(std.math.maxInt(u64), fixture.gas_limit);
}

test "missing, mistyped and out-of-range fields return errors" {
    const a = std.testing.allocator;
    try std.testing.expectError(error.ExpectedFixtureObject, parseFixture(a, "[]"));
    try std.testing.expectError(error.MissingFixtureField, parseFixture(a, "{}"));
    try std.testing.expectError(error.MissingFixtureField, parseFixture(a, "{\"num_runs\":1}"));
    try std.testing.expectError(error.InvalidFixtureField, parseFixture(a, "{\"num_runs\":1,\"name\":null}"));
    inline for (.{
        "0",               "-1",                      "4294967296",         "1.5",                "\"5\"",                                "null",
        "1,\"warmup\":-1", "1,\"warmup\":4294967296", "1,\"warmup\":false", "1,\"gas_limit\":-1", "1,\"gas_limit\":18446744073709551616",
    }) |suffix| {
        try std.testing.expectError(error.InvalidFixtureNumber, parseFixture(a, "{" ++ fields ++ ",\"num_runs\":" ++ suffix ++ "}"));
    }
}

test "all checked-in JSON fixtures parse without running benchmarks" {
    const a = std.testing.allocator;
    var dir = try std.fs.cwd().openDir("fixtures", .{ .iterate = true });
    defer dir.close();
    var it = dir.iterate();
    var count: usize = 0;
    while (try it.next()) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".json")) continue;
        const json = try dir.readFileAlloc(a, entry.name, 1024 * 1024);
        defer a.free(json);
        const fixture = try parseFixture(a, json);
        defer freeFixture(a, fixture);
        try dir.access(fixture.contract, .{});
        count += 1;
    }
    try std.testing.expect(count > 0);
}
