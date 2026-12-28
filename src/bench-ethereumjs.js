import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createAddressFromString, hexToBytes } from '@ethereumjs/util';
import { runBatch } from './ethereumjs_runner.js';

const calls = 32;
const warmups = 3;
const read = path => readFileSync(new URL(path, import.meta.url), 'utf8').trim();
const fixtures = [
  { name: 'calldata-branch', code: '0x600035600757fe5b00', data: '0x01', gas: 20n },
  { name: 'storage-increment', code: '0x60005460010160005500', data: '0x', gas: 22112n },
  {
    name: 'snailtracer-out-of-gas',
    code: '0x' + read('../expected-deployed-bytecode.txt'),
    data: JSON.parse(read('../fixtures/snailtracer.json')).calldata,
    limit: 30000, gas: 30000n, error: 'out of gas',
  },
];

function stats(values) {
  const sorted = values.sort((a, b) => a - b);
  return { median: sorted[4], min: sorted[0], max: sorted.at(-1) };
}

for (const { name, code, data, gas, limit = 30000000, error } of fixtures) {
  const input = {
    bytecode: hexToBytes(code),
    calldata: hexToBytes(data),
    gasLimit: limit,
    senderAddress: createAddressFromString('0x0000000000000000000000000000000000000001'),
    contractAddress: createAddressFromString('0x0000000000000000000000000000000000000042'),
  };
  const samples = { separate: [], batch: [] };
  for (let round = -warmups; round < 9; round++) {
    const order = ['separate', 'batch'];
    for (const path of round % 2 ? order : order.reverse()) {
      const size = path === 'batch' ? calls : 1;
      const results = [];
      const report = ({ exceptionError, executionGasUsed, returnValue }) => {
        results.push({ error: exceptionError?.error, gas: executionGasUsed, bytes: returnValue.length });
      };
      const cpu = process.cpuUsage();
      const start = performance.now();
      for (let i = 0; i < calls; i += size) await runBatch(input, size, report);
      const ms = performance.now() - start;
      const { user, system } = process.cpuUsage(cpu);

      assert.equal(results.length, calls);
      for (const result of results) {
        assert.equal(result.error, error);
        assert.equal(result.gas, gas);
        assert.equal(result.bytes, 0);
      }
      if (round >= 0) samples[path].push({ ms, cpuMs: (user + system) / 1000 });
    }
  }
  for (const [path, rows] of Object.entries(samples)) {
    console.log(JSON.stringify({
      node: process.version, name, path, calls, warmups,
      ms: stats(rows.map(r => r.ms)), cpuMs: stats(rows.map(r => r.cpuMs)), samples: rows,
    }));
  }
}
