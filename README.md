# EVM Benchmark Suite

A comprehensive benchmark suite for comparing different EVM (Ethereum Virtual Machine) implementations across various workloads.

## Overview

This project benchmarks multiple EVM implementations across different languages:

### Workload runners
- **Geth** - Go Ethereum reference implementation
- **REVM** - High-performance Rust-based EVM implementation
- **ethrex** - Alternative Rust EVM implementation
- **Guillotine** - Zig-based EVM with multiple language bindings:
  - Native Zig implementation
  - Rust bindings
  - TypeScript/Bun bindings
  - Python bindings
  - Go bindings

### Startup-only measurements
- **py-evm** - Python EVM implementation
- **ethereumjs** - JavaScript/Node.js implementation

The suite compiles Solidity contracts through the Guillotine compiler and compares eight runners with Hyperfine. EthereumJS and py-evm also support direct execution. PyREVM exits with an unsupported-adapter error.

## Quick start

Start with a checkout containing all recursive submodules. Install Zig 0.15.1 (the manifest minimum), Rust and Cargo, Go 1.24.6 (module minimum 1.24.0), Bun, Node.js 22 or newer with npm, Python 3.11 with venv and pip, and a Cancun-capable Solidity compiler for the Foundry wrapper. Benchmarking requires Hyperfine with JSON exports including sample exit codes. Use the default `zig-out` installation prefix.

```bash
./run.sh setup          # Create .venv, install Python dependencies, run npm ci and build
./run.sh factorial      # Run one interactive benchmark without replacing results.md
./run.sh                # Run the suite and write results.md
./run.sh --serve        # Run the suite, then serve the new report using installed markserv
```

On upgrade, run setup again to provision the isolated Python interpreter and install the new `.mjs` entry point. Setup uses the npm lockfile and pins the direct Python dependencies in `requirements.txt`. A provisioned checkout can rebuild with `zig build`. The root build no longer runs pip or npm. Recreate `.venv` if the Python version changes.

A successful factorial run compiles one fixture, checks eight executions and prints Hyperfine's process timings. If a runner fails, check the fixture and runner diagnostics before comparing results. **Historical [results.md](./results.md) predates execution checks and startup adjustment.** Regenerate it before drawing comparisons.

## Running Benchmarks

### Run all benchmarks
```bash
./zig-out/bin/bench
```

### Run specific benchmark
```bash
./zig-out/bin/bench -f factorial
```

### Available benchmarks

The suite includes 34 comprehensive benchmarks covering various EVM operations:

#### Computation & Algorithms
| Benchmark | Description |
|-----------|-------------|
| `factorial` | Iterative factorial calculation |
| `factorial-recursive` | Recursive factorial calculation |
| `fibonacci` | Iterative Fibonacci sequence |
| `fibonacci-recursive` | Recursive Fibonacci sequence |
| `bubblesort` | Bubble sort algorithm |
| `snailtracer` | Ray tracing benchmark |

#### Cryptographic Operations
| Benchmark | Description |
|-----------|-------------|
| `hashing` | Basic keccak256 operations |
| `manyhashes` | Multiple keccak256 hash operations |
| `ten-thousand-hashes` | 10,000 hash operations |

#### Memory & Storage
| Benchmark | Description |
|-----------|-------------|
| `push` | Stack push operations |
| `mstore` | Memory store operations |
| `sstore` | Storage operations |
| `memory` | Memory operations benchmark |
| `storage` | Storage access patterns |

#### ERC20 Token Operations
| Benchmark | Description |
|-----------|-------------|
| `erc20transfer` | ERC20 token transfer |
| `erc20mint` | ERC20 token minting |
| `erc20approval` | ERC20 approval operations |

#### EVM Operations
| Benchmark | Description |
|-----------|-------------|
| `arithmetic` | Arithmetic operations |
| `bitwise` | Bitwise operations |
| `blockinfo` | Block information access |
| `calldata` | Calldata operations |
| `codecopy` | Code copy operations |
| `comparison` | Comparison operations |
| `context` | Execution context operations |
| `controlflow` | Control flow operations |
| `contractcalls` | Inter-contract calls |
| `contractcreation` | Contract creation |
| `externalcode` | External code access |
| `modulararithmetic` | Modular multiplication and addition |
| `logs` | Event logging |
| `returndata` | Return data access and copying |
| `shifts` | Signed and unsigned shifts |
| `signedarithmetic` | Signed integer operations |
| `stack` | Stack operations |

### Command-line options

```bash
./zig-out/bin/bench [options]

Options:
  -h, --help              Display help
  -v, --version           Show version
  -f, --fixture <name>    Run specific benchmark
  -d, --dir <path>        Fixtures directory (default: ./fixtures)
  -c, --compile-only      Compile contracts without running benchmarks
  -r, --results           Generate results.md for the selected fixtures
```

Compile-only and results mode are mutually exclusive. A single-fixture report is available with `./zig-out/bin/bench -f factorial --results`. It replaces the previous complete report on success.

## Understanding output

Each runner parses its inputs and exits before VM construction when passed `--measure-startup`. Preflight runs with `--check` print the hex return bytes. Revert, halt, insufficient gas and initialization errors must return nonzero. The harness excludes failed checks. If successful outputs disagree, the entire fixture is excluded. A fixture can supply `expected_output` to check each output independently.

Timed invocations are silent and run one call per process on fresh state. Their costs include decoding the workload, preparing accounts, VM setup, execution and teardown. Transaction-based backends can also charge intrinsic gas. Interactive Hyperfine output shows raw process times.

Reports include raw process means, startup means and adjusted milliseconds per execution. The harness measures startup once with minimal inputs and subtracts each runner's mean from its workload mean. Differences at or below zero are marked `noise` and excluded from ranking. Successful coverage includes those calls. Ranked coverage and each runner's mean use positive differences only. The shared mean uses the intersection of ranked fixtures.

An empty selection, compilation error, child failure or invalid export stops report generation. Failed or mismatched preflights produce `results.partial.md` and a nonzero status. The previous complete report stays intact. The shell serves a report only after a successful full run with `--serve`.

## Project Structure

```
evm-benchmarks/
├── src/
│   ├── main.zig                   # Main benchmark orchestrator
│   ├── fixture.zig                # Fixture parsing and runtime selection
│   ├── measurements.zig           # Export validation and reporting
│   ├── root.zig                   # Library exports
│   │
│   ├── main.rs                    # Rust runner entry point
│   ├── evm.rs                     # EVM executor trait
│   ├── revm_executor.rs           # REVM implementation
│   ├── ethrex_executor.rs         # ethrex implementation
│   │
│   ├── guillotine_runner.zig      # Guillotine Zig runner
│   ├── guillotine_runner.rs       # Guillotine Rust runner
│   ├── guillotine_bun_runner.ts   # Guillotine TypeScript/Bun runner
│   ├── guillotine_python_runner.py # Guillotine Python runner
│   ├── cmd/guillotine/main.go     # Guillotine Go runner
│   │
│   ├── cmd/geth/main.go            # Geth runner
│   ├── py_evm_runner.py            # py-evm runner
│   ├── ethereumjs_runner.js        # ethereumjs runner
│   └── pyrevm_runner.py            # pyrevm runner (not yet integrated)
├── fixtures/
│   ├── *.sol                      # 34 Solidity contracts
│   └── *.json                     # 34 benchmark configurations
├── build.zig                      # Zig build configuration
├── build.zig.zon                  # Zig dependencies
├── Cargo.toml                     # Rust dependencies
├── run.sh                         # Setup and benchmark runner
├── results.md                     # Benchmark results (auto-generated)
└── submodules/
    ├── geth/                      # Go Ethereum
    ├── revm/                      # REVM
    ├── ethrex/                    # ethrex
    ├── ethereumjs/                # EthereumJS
    ├── py-evm/                    # Python EVM
    └── guillotine/                # Guillotine tools
```

## Adding New Benchmarks

1. Create a Solidity contract in `fixtures/`:
```solidity
// fixtures/MyBenchmark.sol
pragma solidity ^0.8.0;

contract MyBenchmark {
    function Benchmark(uint256 n) public pure returns (uint256) {
        // Your benchmark code
        return n * 2;
    }
}
```

2. Create a JSON fixture configuration:
```json
{
  "name": "mybenchmark",
  "num_runs": 5,
  "solc_version": "0.8.0",
  "contract": "MyBenchmark.sol",
  "contract_name": "MyBenchmark",
  "calldata": "0x239b51bf0000000000000000000000000000000000000000000000000000000000000005",
  "warmup": 2,
  "gas_limit": 30000000
}
```

Note: The calldata should include the function selector for `Benchmark(uint256)` which is `0x239b51bf` followed by the ABI-encoded parameter.

The compiler targets Cancun. The `solc_version` field records fixture metadata. The source pragma and compiler installation determine the actual compiler version. Use `contract_name` for multi-contract sources or names that differ from the file stem. Optionally set `expected_bytecode` to a fixture-relative file containing hex runtime bytes. A mismatch fails validation. Execution always uses the compiled runtime.

Runners install runtime code at address `0x42` with a funded caller at `0x01`, a zero value and fresh storage. Constructors do not run. A `companion_contract` from the same source installs an additional runtime at `0x43`. ContractCalls encodes the initial value 42 in its getter so the zeroed state is sufficient.

3. Run your benchmark:
```bash
./run.sh mybenchmark
```

## Troubleshooting

### Hyperfine not found
Install hyperfine using the package manager for your OS or `cargo install hyperfine`

### Build failures
Ensure all submodules are initialized:
```bash
git submodule update --init --recursive
```

### Compilation errors
Make sure you have:
- Zig 0.15.1 as specified in build.zig.zon
- Rust toolchain installed
- All submodules properly initialized

### Benchmark failures
If a runner reports a failed preflight, check the following items.
- The function selector in the calldata matches your contract function
- The contract compiles without errors
- Gas limit is sufficient

## Verification

Run the package checks from the repository root. The first three commands need no EVM dependencies.

```bash
python3 -B tests/test_package.py
zig test src/fixture.zig
zig test src/measurements.zig

# With submodules and the setup step completed
zig build test
go test ./...
cargo test --locked
.venv/bin/python -B tests/test_harness.py
.venv/bin/python -B tests/test_runners.py
```

The harness tests use isolated temporary directories and controlled child processes. The runner tests exercise the installed binaries, compile the bundled fixtures and execute real calls, including SnailTracer. Verify clean installation by running `zig build benchmark-single -Dbench=factorial` and `zig build benchmark` in separate provisioned checkouts with no existing `zig-out` directory.

## Related Benchmarks & Maintained Forks

- **[evmts/evm-client-benchmarks](https://github.com/evmts/evm-client-benchmarks)** — Actively maintained full Ethereum execution client benchmark suite over the Engine API (Geth, Reth, Nethermind, Besu, Erigon, Ethrex) using [`evmts/benchmark-methodology`](https://github.com/evmts/benchmark-methodology).
- **[DaniPopes/evm-bench](https://github.com/DaniPopes/evm-bench)** — Actively maintained fork of `ziyadedher/evm-bench` providing a portable suite of EVM stress tests and contract benchmarks across multiple EVM runners.
- **[karalabe/burntpix-benchmark](https://github.com/karalabe/burntpix-benchmark)** — Alternative compute-intensive EVM benchmarking method ("EVM killer 2.0") using a pre-seeded genesis file that renders generative SVG images requiring billions to trillions of gas.

## Contributing

To contribute:
1. Add new benchmarks following the structure above
2. Ensure all benchmarks pass on every workload runner
3. Update this README if adding new features

## License

[License information here]