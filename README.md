# EVM Benchmark Suite

A comprehensive benchmark suite for comparing different EVM (Ethereum Virtual Machine) implementations across various workloads.

## Overview

This project benchmarks multiple EVM implementations across different languages:

### Primary EVMs:
- **REVM** - High-performance Rust-based EVM implementation
- **ethrex** - Alternative Rust EVM implementation
- **Guillotine** - Zig-based EVM with multiple language bindings:
  - Native Zig implementation
  - Rust bindings
  - TypeScript/Bun bindings
  - Python bindings
  - Go bindings

### Additional EVMs (checked at startup, not reported in results):
- **Geth** - Go Ethereum reference implementation
- **py-evm** - Python EVM implementation
- **ethereumjs** - JavaScript/Node.js implementation

The suite compiles Solidity contracts using the Guillotine compiler and measures execution performance across all EVMs using Hyperfine for precise, statistically rigorous benchmarking.

## Quick Start

From the repository root, initialize submodules and build the runners before the first run. The build installs runner dependencies.

```bash
git submodule update --init --recursive
./run.sh setup
```

Choose a single fixture or the full suite. Benchmarks require Hyperfine.

```bash
# Print timings for one fixture without starting a server
./run.sh factorial

# Run the full suite, write results.md and serve it with bunx markserv
./run.sh
```

Use the filename from `fixtures/` without `.json`, for example `factorial-recursive`. Unknown names and extra arguments exit with status 2 before the build starts. To check the wrapper offline with stubbed commands, run `bun test ./run.test.ts`.

The report validates all eight Hyperfine command names, including Geth. The compact table and fastest-runner comparison omit Geth. A failed command or a missing, duplicate, nonnumeric, nonpositive, or nonfinite timing stops report generation and leaves the last report in place.

Run `zig test src/measurements.zig` to check the report parser without compiling the EVM runners.

📊 **[View Latest Benchmark Results](./results.md)**

## Offline EthereumJS batches

With Node.js 22 or later, run `npm ci`, `node --test src/ethereumjs_runner.test.js`
and `npm run bench:ethereumjs` at the repository root. This focused benchmark
needs no native runners. It compares 32 separate VM setups with one batch
of 32 independent calls using the CLI's `--internal-runs` path. The batch prepares
the sender and contract once, then copies the initial VM before each call
except the last. Each call starts from the same storage root.

A calldata branch and a storage increment must succeed with the expected
gas, including a cold write on every increment. A third case runs the bundled
SnailTracer bytecode with a 30,000 gas cap to measure setup and exception
handling. It must exhaust that budget. The runner test separately checks a
successful full SnailTracer call. JSON reports wall and CPU milliseconds per 32 calls,
medians and ranges for nine alternating pairs after three warmup pairs.
Times include VM setup and execution and exclude process startup, argument
parsing, output and assertions. Compare on the same machine and Node version.

## Manual Setup

### Prerequisites

1. **Zig** (v0.15.1+)
   ```bash
   # macOS
   brew install zig
   
   # Linux - Download from https://ziglang.org/download/
   ```

2. **Rust**
   ```bash
   curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
   ```

3. **Hyperfine** (benchmarking tool)
   ```bash
   # macOS
   brew install hyperfine
   
   # Linux/Other
   cargo install hyperfine
   ```

4. **Node.js 22 or later and npm** for the EthereumJS runner. Run `npm ci` and `node --test src/ethereumjs_runner.test.js` from the repository root to check the locked dependencies against the bundled SnailTracer bytecode.

5. **Bun** provides `bunx` for the results viewer. The full `./run.sh` checks for it before building. Setup and single-fixture runs do not launch the viewer.

### Building

For an existing checkout, run `git submodule update --init --recursive` from the repository root before building.

```bash
# Clone repository with submodules
git clone --recursive https://github.com/evmts/evm-benchmarks.git
cd evm-benchmarks

# Build everything
zig build
```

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
| `logs` | Event logging |
| `modulararithmetic` | Modular arithmetic |
| `returndata` | Return data operations |
| `shifts` | Bit shifts |
| `signedarithmetic` | Signed integer arithmetic |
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
  -r, --results           Run every fixture and write results.md
```

`bench` exits nonzero if any fixture fails to compile or run. `--results`
cannot be combined with `--fixture`, because the report covers every fixture.

## Understanding Output

When you run a benchmark, you'll see output like this:

```
=== Benchmark: factorial ===
Contract: Factorial.sol
Calldata: 0x239b51bf0000000000000000000000000000000000000000000000000000000000000014
Gas limit: 30000000
Warmup runs: 2
Benchmark runs: 5

Benchmark 1: revm
  Time (mean ± σ):       1.6 ms ±   0.0 ms    [User: 0.9 ms, System: 0.6 ms]
  Range (min … max):     1.5 ms …   1.7 ms    5 runs

Benchmark 2: ethrex
  Time (mean ± σ):       1.6 ms ±   0.1 ms    [User: 0.9 ms, System: 0.6 ms]
  Range (min … max):     1.5 ms …   1.8 ms    5 runs

Benchmark 3: guillotine
  Time (mean ± σ):       2.3 ms ±   0.1 ms    [User: 1.2 ms, System: 0.9 ms]
  Range (min … max):     2.2 ms …   2.5 ms    5 runs

Benchmark 4: guillotine-rust
  Time (mean ± σ):       2.1 ms ±   0.1 ms    [User: 1.1 ms, System: 0.8 ms]
  Range (min … max):     2.0 ms …   2.3 ms    5 runs

Benchmark 5: guillotine-bun
  Time (mean ± σ):      12.5 ms ±   0.3 ms    [User: 10.2 ms, System: 2.1 ms]
  Range (min … max):    12.0 ms …  13.1 ms    5 runs

Benchmark 6: guillotine-python
  Time (mean ± σ):      18.3 ms ±   0.5 ms    [User: 15.8 ms, System: 2.3 ms]
  Range (min … max):    17.5 ms …  19.2 ms    5 runs

Benchmark 7: guillotine-go
  Time (mean ± σ):       3.2 ms ±   0.2 ms    [User: 2.1 ms, System: 0.9 ms]
  Range (min … max):     3.0 ms …   3.5 ms    5 runs

Summary
  'revm' ran
    1.00 ± 0.07 times faster than 'ethrex'
    1.31 ± 0.08 times faster than 'guillotine-rust'
    1.44 ± 0.09 times faster than 'guillotine'
    2.00 ± 0.14 times faster than 'guillotine-go'
    7.81 ± 0.28 times faster than 'guillotine-bun'
   11.44 ± 0.42 times faster than 'guillotine-python'
```

### Metrics explained

- **Time (mean ± σ)**: Average execution time ± standard deviation
- **User/System time**: CPU time spent in user mode vs kernel mode
- **Range**: Minimum and maximum execution times observed
- **Summary**: Relative performance comparison with confidence intervals
- **Gas usage**: Varies between implementations based on their gas metering approach

### Performance Notes

- Native implementations (Rust, Zig, Go) typically show the best performance
- Language bindings add overhead, especially for interpreted languages
- Reported times are wall-clock times per runner process and include startup
- Multiple runs with warmup ensure statistically significant results

## Project Structure

```
evm-benchmarks/
├── src/
│   ├── main.zig                   # Main benchmark orchestrator
│   ├── fixture.zig                # Fixture parsing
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
│   ├── guillotine_go_runner.go    # Guillotine Go runner
│   │
│   ├── geth_runner.go              # Geth runner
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

2. Create `fixtures/mybenchmark.json` with this configuration:
```json
{
  "name": "mybenchmark",
  "num_runs": 5,
  "solc_version": "0.8.0",
  "contract": "MyBenchmark.sol",
  "calldata": "0x239b51bf0000000000000000000000000000000000000000000000000000000000000005",
  "warmup": 2,
  "gas_limit": 30000000
}
```

Run `node --test fixtures.test.js` after adding a fixture. It compiles every contract, installs the runtime code without running the constructor as the harness does, and fails if the call reverts.

Note: The calldata should include the function selector for `Benchmark(uint256)` which is `0x239b51bf` followed by the ABI-encoded parameter.

Use strings for `name`, `solc_version`, `contract`, and `calldata`. Set
`num_runs` to a positive 32-bit unsigned integer. Optional `warmup` is
an unsigned 32-bit integer and defaults to 3. Set it to 0 to skip warmup.
Optional `gas_limit` is an unsigned 64-bit integer and defaults to 30000000.
Use JSON numbers without quotes or fractional parts. Additional fields are ignored.

3. From the repository root, check all fixture files and their contract paths
   with Zig 0.15.1. This step requires no runner builds or Hyperfine.

```bash
zig test src/fixture.zig
```

4. Run your benchmark:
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
- Zig 0.15.1 or later
- Rust toolchain installed
- All submodules properly initialized

### Benchmark failures
If benchmarks show "Success: false", check:
- The function selector in the calldata matches your contract function
- The contract compiles without errors
- Gas limit is sufficient

## Technical Details

### How it works

1. **Compilation**: Solidity contracts are compiled using the Guillotine compiler via FFI
2. **Bytecode extraction**: The deployed bytecode (runtime code) is extracted from compilation artifacts
3. **Startup check**: With `--results`, every runner is timed on minimal bytecode first, which stops the run early if one cannot start. These times are not subtracted from results
4. **Execution**: Each EVM implementation executes the bytecode with provided calldata
5. **Internal batching**: Runners can execute multiple iterations internally to amortize startup costs
6. **Measurement**: Hyperfine performs multiple runs with warmup to ensure accurate timing
7. **Statistical analysis**: Results include mean, standard deviation, and confidence intervals
8. **Comparison**: Results are aggregated and compared across implementations

### Key features

- **Fair comparison**: All EVMs execute the same deployed bytecode
- **Statistical rigor**: Multiple runs with warmup ensure accurate measurements
- **Internal run batching**: Reduces measurement noise for fast operations
- **Multiple language support**: Tests EVMs across Rust, Zig, Go, JavaScript, and Python
- **Comprehensive benchmarks**: 34 different test scenarios covering all EVM operations
- **Extensible**: Easy to add new benchmarks or EVM implementations

### Benchmark Categories

1. **Core Operations**: Basic EVM opcodes and arithmetic
2. **Memory & Storage**: State and memory manipulation
3. **Cryptographic**: Hashing and signature operations
4. **Contract Interactions**: Calls, creates, and deployments
5. **Complex Algorithms**: Sorting, recursion, and computation-heavy tasks
6. **Real-world Scenarios**: ERC20 operations and typical smart contract patterns

## Related Benchmarks & Maintained Forks

- **[evmts/evm-client-benchmarks](https://github.com/evmts/evm-client-benchmarks)** — Actively maintained full Ethereum execution client benchmark suite over the Engine API (Geth, Reth, Nethermind, Besu, Erigon, Ethrex) using [`evmts/benchmark-methodology`](https://github.com/evmts/benchmark-methodology).
- **[DaniPopes/evm-bench](https://github.com/DaniPopes/evm-bench)** — Actively maintained fork of `ziyadedher/evm-bench` providing a portable suite of EVM stress tests and contract benchmarks across multiple EVM runners.
- **[karalabe/burntpix-benchmark](https://github.com/karalabe/burntpix-benchmark)** — Alternative compute-intensive EVM benchmarking method ("EVM killer 2.0") using a pre-seeded genesis file that renders generative SVG images requiring billions to trillions of gas.

## Contributing

To contribute:
1. Add new benchmarks following the structure above
2. Ensure all benchmarks pass on all three EVMs
3. Update this README if adding new features

## License

[License information here]

## Tested behavior

Use a fixture stem such as `./run.sh factorial`. Adding `.json` causes a usage error and exit code 2. The [launcher tests](run.test.ts) intercept the build commands and check that a failed build stops before serving results. The [EthereumJS tests](src/ethereumjs_runner.test.js) execute bytecode and check the reported gas.

Run the linked tests from the repository root after installing dependencies.

```sh
bun test run.test.ts
node --test src/ethereumjs_runner.test.js
node --test fixtures.test.js
```

If you change a linked test, update this page in the same change. [How Smithers checks the links](https://github.com/smithersai/action/blob/2c1ef951d3fdb397325333f7c3a26429e5a315af/docs/impact.md)
