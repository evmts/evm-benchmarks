#!/usr/bin/env python3
import argparse

from eth.db.atomic import AtomicDB
from eth.vm.chain_context import ChainContext
from eth.vm.forks.cancun import CancunVM
from eth.vm.message import Message
from eth.vm.transaction_context import BaseTransactionContext
from eth_utils import to_canonical_address


def decode(value):
    return bytes.fromhex(value[2:] if value[:2].lower() == '0x' else value)


def main():
    parser = argparse.ArgumentParser(description='py-evm runner for benchmarks')
    parser.add_argument('--bytecode', required=True)
    parser.add_argument('--calldata', default='')
    parser.add_argument('--companion-code', default='')
    parser.add_argument('--gas-limit', type=int, default=30_000_000)
    parser.add_argument('--internal-runs', type=int, default=1)
    parser.add_argument('--measure-startup', action='store_true')
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()

    bytecode = decode(args.bytecode)
    calldata = decode(args.calldata)
    companion = decode(args.companion_code)
    if args.internal_runs < 1:
        parser.error('Expected a positive internal run count')
    if args.measure_startup:
        return

    sender = to_canonical_address('0x0000000000000000000000000000000000000001')
    contract = to_canonical_address('0x0000000000000000000000000000000000000042')
    for _ in range(args.internal_runs):
        # Direct message execution needs a state and block context, not
        # a canonical head lookup in an uninitialized chain database.
        header = CancunVM.create_genesis_header(
            difficulty=0, timestamp=1, gas_limit=max(30_000_000, args.gas_limit),
            base_fee_per_gas=1_000_000_000,
        ).copy(block_number=1)
        state = CancunVM.build_state(AtomicDB(), header, ChainContext(1))
        state.set_balance(sender, 100 * 10**18)
        state.set_code(contract, bytecode)
        if companion:
            state.set_code(to_canonical_address('0x0000000000000000000000000000000000000043'), companion)
        message = Message(gas=args.gas_limit, to=contract, sender=sender,
                          value=0, data=calldata, code=bytecode)
        context = BaseTransactionContext(gas_price=1_000_000_000, origin=sender)
        result = state.computation_class.apply_message(state, message, context)
        if result.is_error:
            raise SystemExit(f"py-evm execution failed: {result.error}")
        if args.check:
            print("0x" + result.output.hex())


if __name__ == '__main__':
    main()
