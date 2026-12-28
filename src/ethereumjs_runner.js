#!/usr/bin/env node

import { realpathSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { createVM } from '@ethereumjs/vm';
import { Common, Mainnet, Hardfork } from '@ethereumjs/common';
import { createAccount, createAddressFromString, hexToBytes } from '@ethereumjs/util';

async function main() {
  // Parse command line arguments
  const args = process.argv.slice(2);
  let bytecodeHex = '';
  let calldataHex = '';
  let gasLimit = 30000000;
  let internalRuns = 1;
  let measureStartup = false;

  for (let i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--bytecode':
        bytecodeHex = args[++i];
        break;
      case '--calldata':
        calldataHex = args[++i];
        break;
      case '--gas-limit':
        gasLimit = parseInt(args[++i]);
        break;
      case '--internal-runs':
        internalRuns = parseInt(args[++i]);
        break;
      case '--measure-startup':
        measureStartup = true;
        break;
    }
  }

  if (!bytecodeHex) {
    console.error('Error: --bytecode is required');
    process.exit(1);
  }

  // Remove 0x prefix if present
  if (bytecodeHex.startsWith('0x') || bytecodeHex.startsWith('0X')) {
    bytecodeHex = bytecodeHex.slice(2);
  }
  if (calldataHex && (calldataHex.startsWith('0x') || calldataHex.startsWith('0X'))) {
    calldataHex = calldataHex.slice(2);
  }

  // Parse hex inputs
  const bytecode = hexToBytes('0x' + bytecodeHex);
  const calldata = calldataHex ? hexToBytes('0x' + calldataHex) : new Uint8Array();

  // Set up addresses
  const senderAddress = createAddressFromString('0x0000000000000000000000000000000000000001');
  const contractAddress = createAddressFromString('0x0000000000000000000000000000000000000042');

  // Exit here if measuring startup overhead
  if (measureStartup) {
    process.exit(0);
  }

  const batch = { senderAddress, contractAddress, bytecode, calldata, gasLimit };
  await runBatch(batch, internalRuns, (execResult, run) => {
    // A VM exception is an execution result. Let host errors fail the
    // process so Hyperfine cannot treat a broken runner as a measurement.
    const success = execResult.exceptionError === undefined;
    console.log(success);
    console.log(execResult.executionGasUsed.toString());
    if (!success && run === 0) {
      console.error('Execution failed:', execResult.exceptionError.toString());
      if (execResult.returnValue.length > 0) {
        console.error('Output: 0x' + Buffer.from(execResult.returnValue).toString('hex'));
      }
    }
  });
}

// Each run needs a fresh VM and storage root. Copy the initialized state
// before executing any code so writes, warm slots and nonces cannot carry over.
export async function runBatch({ senderAddress, contractAddress, bytecode, calldata, gasLimit }, runs, report) {
  const common = new Common({ chain: Mainnet, hardfork: Hardfork.Cancun });
  const initial = await createVM({ common });
  const sender = createAccount({ balance: 100n * 10n ** 18n });
  await initial.stateManager.putAccount(senderAddress, sender);
  // putCode creates the account and sets its code hash.
  await initial.stateManager.putCode(contractAddress, bytecode);

  for (let run = 0; run < runs; run++) {
    // Keep the configured caches and use the original only on the final call.
    const vm = run === runs - 1 ? initial : await initial.shallowCopy(false);
    const { execResult } = await vm.evm.runCall({
      caller: senderAddress,
      to: contractAddress,
      value: 0n,
      data: calldata,
      gasLimit: BigInt(gasLimit),
      origin: senderAddress,
      block: {
        header: {
          baseFeePerGas: 1_000_000_000n,
          gasLimit: BigInt(gasLimit),
          number: 1n,
          timestamp: 1n,
          coinbase: createAddressFromString('0x0000000000000000000000000000000000000000'),
          difficulty: 0n,
          prevRandao: new Uint8Array(32),
          getBlobGasPrice: () => 1n,
        }
      }
    });

    report(execResult, run);
  }
}

if (process.argv[1] && realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch(err => {
    console.error('Fatal error:', err);
    process.exit(1);
  });
}
