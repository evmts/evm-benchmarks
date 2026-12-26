#!/usr/bin/env bun
import { createEVM, CallType, hexToBytes } from "../guillotine/sdks/bun/src/index";
import { parseArgs } from "util";

const { values } = parseArgs({
  args: Bun.argv.slice(2),
  options: {
    check: { type: "boolean" },
    "companion-code": { type: "string" },
    bytecode: {
      type: "string",
    },
    calldata: {
      type: "string",
      default: "",
    },
    "gas-limit": {
      type: "string",
      default: "30000000",
    },
    "internal-runs": {
      type: "string",
      default: "1",
    },
    "measure-startup": {
      type: "boolean",
      default: false,
    },
  },
});

const bytecodeHex = values.bytecode;
if (!bytecodeHex) {
  process.exit(1);
}

const calldataHex = values.calldata || "";
const gasLimit = BigInt(values["gas-limit"] || "30000000");
const internalRuns = Number(values["internal-runs"]);
if (!Number.isSafeInteger(internalRuns) || internalRuns < 1) {
  throw new Error("Expected a positive internal run count");
}

const bytecode = hexToBytes(bytecodeHex);
const calldata = calldataHex && calldataHex.length > 0
  ? hexToBytes(calldataHex)
  : new Uint8Array(0);

const companion = values["companion-code"] ? hexToBytes(values["companion-code"]) : null;
if (values["measure-startup"]) process.exit(0);

const senderAddress = "0x0000000000000000000000000000000000000001";
const contractAddress = "0x0000000000000000000000000000000000000042";

for (let i = 0; i < internalRuns; i++) {
  // Create EVM instance inside loop for fresh state each run
  const evm = createEVM({
    number: 1n,
    timestamp: 1n,
    gasLimit: gasLimit > 30_000_000n ? gasLimit : 30_000_000n,
    coinbase: "0x0000000000000000000000000000000000000000",
    baseFee: 1_000_000_000n,
    chainId: 1n,
    difficulty: 0n,
  });

  evm.setBalance(senderAddress, 10n ** 20n); // 100 ETH

  evm.setCode(contractAddress, bytecode);
  if (companion) evm.setCode("0x0000000000000000000000000000000000000043", companion);

  const result = evm.call({
    caller: senderAddress,
    to: contractAddress,
    value: 0n,
    input: calldata,
    gas: gasLimit,
    callType: CallType.CALL,
  });

  if (!result.success) throw new Error("Guillotine execution failed");
  if (values.check) console.log("0x" + Buffer.from(result.output).toString("hex"));
}
