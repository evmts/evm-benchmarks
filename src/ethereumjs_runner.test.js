import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

function run(...args) {
  const script = fileURLToPath(new URL('./ethereumjs_runner.js', import.meta.url));
  const result = spawnSync(process.execPath, [script, ...args], { encoding: 'utf8' });
  assert.equal(result.status, 0, result.stderr);
  return result.stdout;
}

test('startup mode returns without executing the bytecode', () => {
  assert.equal(run('--bytecode', '0xfe', '--measure-startup'), '');
});

test('each VM executes the supplied bytecode and calldata and reports gas in decimal', () => {
  // Jump over INVALID only when the first calldata word is nonzero.
  const code = '0x600035600757fe5b00';
  assert.equal(run('--bytecode', code, '--calldata', '0x01', '--internal-runs', '2'), 'true\n20\ntrue\n20\n');
  assert.equal(run('--bytecode', code, '--gas-limit', '12345'), 'false\n12345\n');
});

test('each internal run reads an empty slot and pays the cold write cost', () => {
  // SLOAD(0), increment, SSTORE(0). Reusing state would reduce the next charge.
  const code = '0x60005460010160005500';
  assert.equal(run('--bytecode', code, '--internal-runs', '4'), 'true\n22112\n'.repeat(4));
});

test('the Cancun block context supports environmental opcodes', () => {
  // COINBASE, TIMESTAMP, NUMBER, PREVRANDAO, GASLIMIT, BASEFEE, BLOBBASEFEE, STOP.
  assert.equal(run('--bytecode', '0x4142434445484a00'), 'true\n14\n');
});

test('the checked-in SnailTracer workload succeeds and consumes gas', () => {
  const read = path => readFileSync(new URL(path, import.meta.url), 'utf8').trim();
  const fixture = JSON.parse(read('../fixtures/snailtracer.json'));
  const output = run('--bytecode', read('../expected-deployed-bytecode.txt'),
    '--calldata', fixture.calldata, '--gas-limit', String(fixture.gas_limit));
  assert.match(output, /^true\n[1-9]\d*\n$/);
  assert.ok(Number(output.split('\n')[1]) < fixture.gas_limit);
});
