const std = @import("std");
const guillotine = @import("guillotine");
const primitives = @import("primitives");

fn decodeHex(allocator: std.mem.Allocator, hex_str: []const u8) ![]u8 {
    var str = hex_str;
    // Remove 0x prefix if present
    if (str.len >= 2 and (std.mem.eql(u8, str[0..2], "0x") or std.mem.eql(u8, str[0..2], "0X"))) {
        str = str[2..];
    }

    if (str.len % 2 != 0) {
        return error.OddNumberOfDigits;
    }

    const result = try allocator.alloc(u8, str.len / 2);
    errdefer allocator.free(result);

    for (result, 0..) |*byte, i| {
        const high = try std.fmt.charToDigit(str[i * 2], 16);
        const low = try std.fmt.charToDigit(str[i * 2 + 1], 16);
        byte.* = (high << 4) | low;
    }

    return result;
}

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    const args = try std.process.argsAlloc(allocator);
    defer std.process.argsFree(allocator, args);

    // Simple argument parsing
    var bytecode_hex: ?[]const u8 = null;
    var calldata_hex: []const u8 = "";
    var gas_limit: u64 = 30_000_000;
    var internal_runs: u64 = 1;
    var measure_startup: bool = false;
    var check = false;
    var companion_hex: []const u8 = "";

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "--bytecode")) {
            if (i + 1 < args.len) {
                bytecode_hex = args[i + 1];
                i += 1;
            }
        } else if (std.mem.eql(u8, args[i], "--calldata")) {
            if (i + 1 < args.len) {
                calldata_hex = args[i + 1];
                i += 1;
            }
        } else if (std.mem.eql(u8, args[i], "--gas-limit")) {
            if (i + 1 < args.len) {
                gas_limit = try std.fmt.parseInt(u64, args[i + 1], 10);
                i += 1;
            }
        } else if (std.mem.eql(u8, args[i], "--internal-runs")) {
            if (i + 1 < args.len) {
                internal_runs = try std.fmt.parseInt(u64, args[i + 1], 10);
                i += 1;
            }
        } else if (std.mem.eql(u8, args[i], "--measure-startup")) {
            measure_startup = true;
        } else if (std.mem.eql(u8, args[i], "--check")) {
            check = true;
        } else if (std.mem.eql(u8, args[i], "--companion-code")) {
            i += 1;
            if (i >= args.len) return error.MissingCompanion;
            companion_hex = args[i];
        }
    }

    if (internal_runs == 0) return error.InvalidRunCount;
    const bytecode = try decodeHex(allocator, bytecode_hex orelse return error.MissingBytecode);
    defer allocator.free(bytecode);
    const calldata = try decodeHex(allocator, calldata_hex);
    defer allocator.free(calldata);
    const companion = try decodeHex(allocator, companion_hex);
    defer allocator.free(companion);
    if (measure_startup) return;

    for (0..internal_runs) |_| {
        // Set up addresses
        const sender_address = primitives.Address.fromBytes(&([_]u8{0} ** 19 ++ [_]u8{0x01})) catch unreachable;
        const contract_address = primitives.Address.fromBytes(&([_]u8{0} ** 19 ++ [_]u8{0x42})) catch unreachable;
        const origin = sender_address;
        // Create block info
        const block_info = guillotine.BlockInfo{
            .number = 1,
            .timestamp = 1,
            .gas_limit = @max(30_000_000, gas_limit),
            .coinbase = primitives.Address.zero(),
            .base_fee = 1_000_000_000,
            .chain_id = 1,
            .difficulty = 0,
            .prev_randao = [_]u8{0} ** 32,
            .blob_base_fee = 0,
            .blob_versioned_hashes = &.{},
        };

        // Create transaction context
        const tx_context = guillotine.TransactionContext{
            .gas_limit = gas_limit,
            .coinbase = primitives.Address.zero(),
            .chain_id = 1,
            .blob_versioned_hashes = &.{},
            .blob_base_fee = 0,
        };

        // Create database inside loop for fresh state each run
        var database = guillotine.Database.init(allocator);
        defer database.deinit();

        // Set sender balance (100 ETH)
        const balance: u256 = 100_000_000_000_000_000_000; // 100 ETH in wei
        const sender_account = guillotine.Account{
            .balance = balance,
            .code_hash = [_]u8{0} ** 32,
            .storage_root = [_]u8{0} ** 32,
            .nonce = 0,
            .delegated_address = null,
        };
        try database.set_account(sender_address.bytes, sender_account);

        // Store the bytecode as contract code
        const code_hash = try database.set_code(bytecode);
        const contract_account = guillotine.Account{
            .balance = 0,
            .code_hash = code_hash,
            .storage_root = [_]u8{0} ** 32,
            .nonce = 0,
            .delegated_address = null,
        };
        try database.set_account(contract_address.bytes, contract_account);

        if (companion.len != 0) {
            var account = contract_account;
            account.code_hash = try database.set_code(companion);
            var address = contract_address.bytes;
            address[19] = 0x43;
            try database.set_account(address, account);
        }

        // Create EVM instance
        var evm = try guillotine.MainnetEvm.init(
            allocator,
            &database,
            block_info,
            tx_context,
            1_000_000_000, // gas_price
            origin,
        );
        defer evm.deinit();

        // Create call parameters
        const call_params = guillotine.MainnetEvm.CallParams{
            .call = .{
                .caller = sender_address,
                .to = contract_address,
                .value = 0,
                .input = calldata,
                .gas = gas_limit,
            },
        };

        // Execute the call
        var result = evm.simulate(call_params);
        defer result.deinit(allocator);
        if (!result.success) return error.ExecutionFailed;
        if (check) {
            var buffer: [4096]u8 = undefined;
            var out = std.fs.File.stdout().writer(&buffer);
            try out.interface.print("0x{x}\n", .{result.output});
            try out.interface.flush();
        }
    }
}
