#!/usr/bin/env node

import { parseArgs } from 'node:util';
import { createVM } from '@ethereumjs/vm';
import { Common, Mainnet, Hardfork } from '@ethereumjs/common';
import { createAccount, createAddressFromString, hexToBytes } from '@ethereumjs/util';

const { values } = parseArgs({
  options: {
    bytecode: { type: 'string' },
    calldata: { type: 'string', default: '' },
    'companion-code': { type: 'string', default: '' },
    'gas-limit': { type: 'string', default: '30000000' },
    'internal-runs': { type: 'string', default: '1' },
    'measure-startup': { type: 'boolean' },
    check: { type: 'boolean' },
  },
});

function decode(value) {
  return hexToBytes('0x' + value.replace(/^0x/i, ''));
}

if (!values.bytecode) throw new Error('Missing --bytecode');
const bytecode = decode(values.bytecode);
const data = decode(values.calldata);
const companion = decode(values['companion-code']);
const gasLimit = BigInt(values['gas-limit']);
const runs = Number(values['internal-runs']);
if (!Number.isSafeInteger(runs) || runs < 1) throw new Error('Invalid run count');
if (values['measure-startup']) process.exit(0);

const sender = createAddressFromString('0x0000000000000000000000000000000000000001');
const contract = createAddressFromString('0x0000000000000000000000000000000000000042');
const target = createAddressFromString('0x0000000000000000000000000000000000000043');
const coinbase = createAddressFromString('0x0000000000000000000000000000000000000000');

for (let run = 0; run < runs; run++) {
  const common = new Common({ chain: Mainnet, hardfork: Hardfork.Cancun });
  const vm = await createVM({ common });
  await vm.stateManager.putAccount(sender, createAccount({ balance: 10n ** 20n }));
  // putCode updates the account's code hash. Never overwrite it afterwards.
  await vm.stateManager.putAccount(contract, createAccount({ nonce: 0n }));
  await vm.stateManager.putCode(contract, bytecode);
  if (companion.length) {
    await vm.stateManager.putAccount(target, createAccount({ nonce: 0n }));
    await vm.stateManager.putCode(target, companion);
  }

  const { execResult } = await vm.evm.runCall({
    caller: sender, origin: sender, to: contract, value: 0n, data, gasLimit,
    gasPrice: 1_000_000_000n,
    block: {
      header: {
        coinbase, number: 1n, timestamp: 1n, difficulty: 0n,
        gasLimit: gasLimit > 30_000_000n ? gasLimit : 30_000_000n,
        baseFeePerGas: 1_000_000_000n,
        prevRandao: new Uint8Array(32),
        getBlobGasPrice: () => 1n,
      },
    },
  });
  if (execResult.exceptionError) throw new Error(String(execResult.exceptionError));
  if (values.check) console.log('0x' + Buffer.from(execResult.returnValue).toString('hex'));
}
