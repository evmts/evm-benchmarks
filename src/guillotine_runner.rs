use anyhow::{anyhow, ensure, Result};
use clap::Parser;
use guillotine_rs::{u256_to_bytes_be, BlockInfoFFI, CallParams, Evm};

#[derive(Parser)]
struct Args {
    bytecode: String,
    calldata: String,
    gas_limit: u64,
    #[arg(long)]
    companion_code: Option<String>,
    #[arg(long)]
    measure_startup: bool,
    #[arg(long)]
    check: bool,
}

fn decode(value: &str) -> Result<Vec<u8>> {
    Ok(hex::decode(value.strip_prefix("0x").or_else(|| value.strip_prefix("0X")).unwrap_or(value))?)
}

fn address(last: u8) -> [u8; 20] {
    let mut bytes = [0; 20];
    bytes[19] = last;
    bytes
}

fn main() -> Result<()> {
    let args = Args::parse();
    let bytecode = decode(&args.bytecode)?;
    let calldata = decode(&args.calldata)?;
    let companion = args.companion_code.as_deref().map(decode).transpose()?;
    if args.measure_startup {
        return Ok(());
    }

    // Use the public configurable VM. The SDK convenience executor fixes
    // the target address and timestamp and cannot install a second account.
    let mut vm = Evm::with_block_info(BlockInfoFFI {
        number: 1,
        timestamp: 1,
        gas_limit: args.gas_limit.max(30_000_000),
        coinbase: [0; 20],
        base_fee: 1_000_000_000,
        chain_id: 1,
        difficulty: 0,
        prev_randao: [0; 32],
    }).map_err(|e| anyhow!(e))?;
    vm.set_balance(address(1), u256_to_bytes_be(100_000_000_000_000_000_000))
        .map_err(|e| anyhow!(e))?;
    vm.set_code(address(0x42), &bytecode).map_err(|e| anyhow!(e))?;
    if let Some(code) = companion {
        vm.set_code(address(0x43), &code).map_err(|e| anyhow!(e))?;
    }
    let result = vm.execute(&CallParams {
        caller: address(1),
        to: address(0x42),
        value: [0; 32],
        input: calldata.as_ptr(),
        input_len: calldata.len(),
        gas: args.gas_limit,
        call_type: 0,
        salt: [0; 32],
    }).map_err(|e| anyhow!(e))?;
    ensure!(result.success, "Guillotine execution failed");
    if args.check {
        println!("0x{}", hex::encode(result.output));
    }
    Ok(())
}
