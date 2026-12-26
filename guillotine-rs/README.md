# guillotine-rs

Rust bindings for the Guillotine EVM - a high-performance Ethereum Virtual Machine implementation written in Zig.

## Note

These bindings target the Guillotine revision pinned by the benchmark suite.
The build generates Rust declarations from [wrapper.h](wrapper.h) and links
them to the static library from the `guillotine` submodule.

## Architecture

This package uses the C FFI exported by Guillotine's `evm_c_api.zig` to provide:
- Safe Rust wrappers around the unsafe FFI calls
- An `EvmExecutor` implementation compatible with the benchmark suite
- Zero-copy operations where possible for optimal performance

## Building

Run these commands from the repository root to build the bindings. Use Zig
0.15.1, Rust with Cargo, a C compiler and `libclang` for `bindgen`. The linker
also needs `libc++`.

```bash
git submodule update --init --recursive -- guillotine
(cd guillotine && zig build static -Doptimize=ReleaseFast)
cargo build --release --manifest-path guillotine-rs/Cargo.toml
```

[build.rs](build.rs) links `guillotine_ffi_static`. On Linux and macOS the
static archive is `guillotine/zig-out/lib/libguillotine_ffi_static.a`.

To build the benchmark executables, initialize [all submodules](../README.md#building)
and run `zig build rust-runners` from the repository root. The [root build](../build.zig)
builds Guillotine before invoking Cargo for the runners.

## Usage

The [Rust runner](../src/guillotine_runner.rs) imports the executor and its
trait from the same module. This example executes a single `STOP` with empty calldata.

```rust
use anyhow::Result;
use guillotine_rs::executor::{EvmExecutor, GuillotineExecutor};

fn main() -> Result<()> {
    let mut executor = GuillotineExecutor::new()?;

    let result = executor.execute(vec![0x00], Vec::new(), 1_000_000)?;

    println!("Gas used: {}", result.gas_used);
    Ok(())
}
```

## Implementation Details

The bindings use:
- `bindgen` to generate FFI bindings from the C header
- Instance pooling in the Zig layer for performance
- Zero-copy interfaces where possible
- Safe wrappers to prevent memory leaks

## Performance

Guillotine is designed for high performance and includes:
- Instance pooling to avoid allocation overhead
- Efficient state management
- Optimized opcode dispatch
- Zero-copy FFI interface
