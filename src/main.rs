mod evm;
mod revm_executor;
mod ethrex_executor;

use anyhow::Result;
use clap::Parser;
use revm_executor::RevmExecutor;
use ethrex_executor::EthrexExecutor;
use evm::EvmExecutor;

#[derive(Parser, Debug)]
#[command(author, version, about, long_about = None)]
struct Args {
    /// Bytecode to execute (hex encoded)
    #[arg(short, long)]
    bytecode: String,

    /// Calldata for the transaction (hex encoded)
    #[arg(short, long, default_value = "")]
    calldata: String,

    /// Gas limit for execution
    #[arg(short, long, default_value_t = 30_000_000)]
    gas_limit: u64,

    /// EVM implementation to use (revm or ethrex)
    #[arg(short = 'e', long, default_value = "revm")]
    evm: String,

    /// Number of internal runs for benchmarking
    #[arg(short = 'i', long, default_value_t = 1)]
    internal_runs: u32,

    /// Optional companion runtime at address 0x43
    #[arg(long)]
    companion_code: Option<String>,

    /// Print return bytes for the untimed preflight
    #[arg(long)]
    check: bool,

    /// Measure startup overhead only
    #[arg(short = 'm', long)]
    measure_startup: bool,
}

fn decode_hex(s: &str) -> Result<Vec<u8>> {
    let s = if s.starts_with("0x") || s.starts_with("0X") {
        &s[2..]
    } else {
        s
    };
    hex::decode(s).map_err(|e| anyhow::anyhow!("Failed to decode hex: {}", e))
}

fn main() -> Result<()> {
    let args = Args::parse();

    // Decode hex inputs
    let bytecode = decode_hex(&args.bytecode)?;
    let calldata = decode_hex(&args.calldata)?;
    let companion = args.companion_code.as_deref().map(decode_hex).transpose()?;
    anyhow::ensure!(args.internal_runs > 0, "Expected at least one run");
    anyhow::ensure!(matches!(args.evm.as_str(), "revm" | "ethrex"), "Unknown EVM");
    if args.measure_startup {
        return Ok(());
    }

    // Execute multiple internal runs
    for _ in 0..args.internal_runs {
        // Create executor inside loop for fresh state each run
        let mut executor: Box<dyn EvmExecutor> = match args.evm.as_str() {
            "revm" => Box::new(RevmExecutor::new()?),
            "ethrex" => Box::new(EthrexExecutor::new()?),
            _ => unreachable!("validated above"),
        };

        let result = executor.execute(
            bytecode.clone(),
            calldata.clone(),
            args.gas_limit,
            companion.clone(),
            args.check,
        )?;
        anyhow::ensure!(result.success, "{} execution failed", args.evm);
        if args.check {
            println!("0x{}", hex::encode(result.output));
        }
    }
    Ok(())
}
