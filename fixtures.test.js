import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { test } from "node:test";
import { createAddressFromString, hexToBytes } from "@ethereumjs/util";
import solc from "solc";
import { runBatch } from "./src/ethereumjs_runner.js";

// A reverting fixture still produces a time, so the reports cannot show that it
// measured nothing. Compile each fixture as the harness does, install its
// runtime code without running the constructor, and require a successful call.
const read = (path) => readFileSync(new URL(`fixtures/${path}`, import.meta.url), "utf8");
const fixtures = readdirSync(new URL("fixtures/", import.meta.url))
  .filter((file) => file.endsWith(".json"))
  .map((file) => ({ file, ...JSON.parse(read(file)) }));

// 0 + 100 + 100 from the three reads, and the sum of 0 through 999.
const results = { contractcalls: 200n, memory: 499_500n };

function compile(contract) {
  const output = JSON.parse(
    solc.compile(
      JSON.stringify({
        language: "Solidity",
        sources: { [contract]: { content: read(contract) } },
        settings: {
          evmVersion: "cancun",
          optimizer: { enabled: true, runs: 200 },
          outputSelection: { "*": { "*": ["evm.deployedBytecode.object", "evm.methodIdentifiers"] } },
        },
      }),
      { import: (path) => ({ contents: read(path) }) },
    ),
  );
  const errors = (output.errors ?? []).filter((error) => error.severity === "error");
  assert.deepEqual(errors.map((error) => error.message), []);
  // The harness measures the first contract, ordered by source file and name.
  const [source] = Object.keys(output.contracts).sort();
  const [name] = Object.keys(output.contracts[source]).sort();
  return output.contracts[source][name].evm;
}

test("the fixture catalog is not empty", () => assert.ok(fixtures.length > 0));

for (const { file, name, contract, calldata, gas_limit = 30_000_000 } of fixtures) {
  test(`${file} runs to completion`, async () => {
    const { deployedBytecode, methodIdentifiers } = compile(contract);
    assert.ok(Object.values(methodIdentifiers).includes(calldata.slice(2, 10)), "calldata selects no function");
    const run = await new Promise((resolve, reject) => {
      runBatch(
        {
          senderAddress: createAddressFromString(`0x${"0".repeat(39)}1`),
          contractAddress: createAddressFromString(`0x${"0".repeat(38)}42`),
          bytecode: hexToBytes(`0x${deployedBytecode.object}`),
          calldata: hexToBytes(calldata),
          gasLimit: gas_limit,
        },
        1,
        resolve,
      ).catch(reject);
    });
    assert.equal(run.exceptionError?.error, undefined);
    if (results[name] !== undefined) {
      assert.equal(BigInt(`0x${Buffer.from(run.returnValue).toString("hex")}`), results[name]);
    }
  });
}
