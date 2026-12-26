const std = @import("std");

pub const Fixture = struct {
    name: []const u8,
    num_runs: u32,
    solc_version: []const u8,
    contract: []const u8,
    contract_name: []const u8,
    companion_contract: ?[]const u8,
    expected_bytecode: ?[]const u8,
    expected_output: ?[]const u8,
    calldata: []const u8,
    warmup: u32,
    gas_limit: u64,
};

fn requiredString(obj: std.json.ObjectMap, key: []const u8) ?[]const u8 {
    const value = obj.get(key) orelse return null;
    if (value != .string or value.string.len == 0 or std.mem.indexOfAny(u8, value.string, "\x00\r\n|") != null) return null;
    return value.string;
}

fn unsigned(comptime T: type, value: std.json.Value) ?T {
    return switch (value) {
        .integer => |n| std.math.cast(T, n),
        .number_string => |s| std.fmt.parseInt(T, s, 10) catch null,
        else => null,
    };
}

pub fn digits(hex: []const u8) ![]const u8 {
    const data = if (std.ascii.startsWithIgnoreCase(hex, "0x")) hex[2..] else hex;
    if (data.len % 2 != 0) return error.InvalidHex;
    for (data) |ch| if (!std.ascii.isHex(ch)) return error.InvalidHex;
    return data;
}

// Strings are owned by the caller's arena, including escaped JSON strings.
// Validate the JSON tags before conversions (typed integer decoding also
// accepts quoted numbers, which are not part of the fixture schema).
pub fn parseFixture(arena: std.mem.Allocator, json: []const u8) !Fixture {
    const root = try std.json.parseFromSliceLeaky(std.json.Value, arena, json, .{ .allocate = .alloc_always });
    if (root != .object) return error.ExpectedFixtureObject;
    const obj = root.object;
    const name = requiredString(obj, "name") orelse return error.InvalidName;
    const solc = requiredString(obj, "solc_version") orelse return error.InvalidSolcVersion;
    const source = requiredString(obj, "contract") orelse return error.InvalidContract;
    const contract_name = if (obj.contains("contract_name"))
        requiredString(obj, "contract_name") orelse return error.InvalidContractName
    else
        std.fs.path.stem(source);
    if (contract_name.len == 0) return error.InvalidContractName;
    const runs = unsigned(u32, obj.get("num_runs") orelse return error.InvalidNumRuns) orelse return error.InvalidNumRuns;
    if (runs == 0) return error.InvalidNumRuns;
    const warmup = if (obj.get("warmup")) |v| unsigned(u32, v) orelse return error.InvalidWarmup else 3;
    const gas = if (obj.get("gas_limit")) |v| unsigned(u64, v) orelse return error.InvalidGasLimit else 30_000_000;
    if (gas == 0) return error.InvalidGasLimit;
    const output = if (obj.contains("expected_output"))
        requiredString(obj, "expected_output") orelse return error.InvalidExpectedOutput
    else
        null;
    if (output) |bytes| {
        _ = digits(bytes) catch return error.InvalidExpectedOutput;
    }
    const calldata = obj.get("calldata") orelse return error.InvalidCalldata;
    if (calldata != .string) return error.InvalidCalldata;
    const data = digits(calldata.string) catch return error.InvalidCalldata;
    return .{
        .name = name,
        .contract = source,
        .contract_name = contract_name,
        .companion_contract = if (obj.contains("companion_contract"))
            requiredString(obj, "companion_contract") orelse return error.InvalidCompanionContract
        else
            null,
        .expected_output = output,
        .expected_bytecode = if (obj.contains("expected_bytecode"))
            requiredString(obj, "expected_bytecode") orelse return error.InvalidExpectedBytecode
        else
            null,
        .num_runs = runs,
        .solc_version = solc,
        .calldata = try std.mem.concat(arena, u8, &.{ "0x", data }),
        .warmup = warmup,
        .gas_limit = gas,
    };
}

pub const Artifact = struct {
    source: ?[]const u8,
    name: []const u8,
    runtime: ?[]const u8,
};

fn matchesSource(absolute: []const u8, path: []const u8) bool {
    if (std.fs.path.isAbsolute(path)) return std.mem.eql(u8, absolute, path);
    const rel = if (std.mem.startsWith(u8, path, "./")) path[2..] else path;
    return rel.len > 0 and absolute.len > rel.len and absolute[absolute.len - rel.len - 1] == std.fs.path.sep and
        std.mem.endsWith(u8, absolute, rel);
}

pub fn selectRuntime(arena: std.mem.Allocator, artifacts: []const Artifact, source: []const u8, name: []const u8) ![]const u8 {
    var selected: ?Artifact = null;
    for (artifacts) |artifact| {
        if (!std.mem.eql(u8, artifact.name, name)) continue;
        if (artifact.source) |path| if (!matchesSource(source, path)) continue;
        if (selected != null) return error.AmbiguousContract;
        selected = artifact;
    }
    const artifact = selected orelse return error.ContractNotFound;
    const runtime = try digits(artifact.runtime orelse return error.NoDeployedBytecode);
    if (runtime.len == 0) return error.NoDeployedBytecode;
    return std.mem.concat(arena, u8, &.{ "0x", runtime });
}

pub fn verifyRuntime(runtime: []const u8, expected: []const u8) !void {
    const reference = try digits(std.mem.trim(u8, expected, " \r\n\t"));
    if (!std.ascii.eqlIgnoreCase(try digits(runtime), reference)) return error.BytecodeMismatch;
}

test "required types, bounds and defaults" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const base =
        \\{"name":"x","contract":"X.sol","solc_version":"0.8.20",
    ;
    const input = base ++
        \\"calldata":"0Xaa","num_runs":
    ;
    const f = try parseFixture(a, input ++ "1}");
    try std.testing.expectEqualStrings("X", f.contract_name);
    try std.testing.expectEqualStrings("0xaa", f.calldata);
    try std.testing.expect(f.warmup == 3 and f.gas_limit == 30_000_000);
    try std.testing.expectError(error.ExpectedFixtureObject, parseFixture(a, "[]"));
    try std.testing.expectError(error.InvalidName, parseFixture(a, "{}"));
    try std.testing.expectError(error.InvalidName, parseFixture(a, "{\"name\":null}"));
    inline for (.{ "null", "0", "-1", "1.5", "\"1\"", "4294967296" }) |n| {
        try std.testing.expectError(error.InvalidNumRuns, parseFixture(a, input ++ n ++ "}"));
    }
    try std.testing.expectError(error.InvalidWarmup, parseFixture(a, input ++ "1,\"warmup\":-1}"));
    try std.testing.expectError(error.InvalidGasLimit, parseFixture(a, input ++ "1,\"gas_limit\":18446744073709551616}"));
    inline for (.{ "false", "\"0x0\"", "\"qq\"" }) |bad| {
        try std.testing.expectError(error.InvalidCalldata, parseFixture(a, base ++ "\"num_runs\":1,\"calldata\":" ++ bad ++ "}"));
    }
}

test "match runtime by source and contract independent of order, never substitute by fixture name" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const helper = Artifact{ .source = "X.sol", .name = "Helper", .runtime = "ab" };
    const x = Artifact{ .source = "X.sol", .name = "X", .runtime = "0Xcd" };
    const other = Artifact{ .source = "lib/X.sol", .name = "X", .runtime = "ef" };
    const empty = Artifact{ .source = "X.sol", .name = "X", .runtime = "0x" };
    const path = "/fixtures/X.sol";
    try std.testing.expectEqualStrings("0xcd", try selectRuntime(a, &.{ helper, x, other }, path, "X"));
    try std.testing.expectEqualStrings("0xcd", try selectRuntime(a, &.{ x, helper }, path, "X"));
    try std.testing.expectError(error.ContractNotFound, selectRuntime(a, &.{helper}, path, "X"));
    try std.testing.expectError(error.AmbiguousContract, selectRuntime(a, &.{ x, x }, path, "X"));
    try std.testing.expectError(error.NoDeployedBytecode, selectRuntime(a, &.{empty}, path, "X"));
    try verifyRuntime("0xcd", " CD\n");
    try std.testing.expectError(error.BytecodeMismatch, verifyRuntime("0xcd", "ab"));
}

fn parseWithAllocator(allocator: std.mem.Allocator) !void {
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    _ = try parseFixture(arena.allocator(),
        \\{"name":"x","contract":"X.sol","solc_version":"0.8.20","calldata":"00","num_runs":1}
    );
}

test "fixture allocation cleanup on success and injected failures" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, parseWithAllocator, .{});
}
