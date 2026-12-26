package main

import (
	"fmt"
	"math/big"
	"os"

	"bench/src/internal/runner"

	"bench/guillotine/sdks/go/evm"
	"bench/guillotine/sdks/go/primitives"
)

func main() {
	opts := runner.Parse()
	if opts.Startup {
		return
	}

	// Set up addresses
	senderAddress, _ := primitives.AddressFromHex("0x0000000000000000000000000000000000000001")
	contractAddress, _ := primitives.AddressFromHex("0x0000000000000000000000000000000000000042")

	// Execute the call multiple times
	for i := 0; i < opts.Runs; i++ {
		// Create EVM instance inside loop for fresh state each run
		vm, err := evm.New()
		if err != nil {
			os.Exit(1)
		}

		// Set sender balance (100 ETH)
		balance := new(big.Int)
		balance.SetString("100000000000000000000", 10) // 100 ETH in wei
		err = vm.SetBalance(senderAddress, balance)
		if err != nil {
			os.Exit(1)
		}

		// Deploy contract code
		err = vm.SetCode(contractAddress, opts.Code)
		if err != nil {
			os.Exit(1)
		}

		if len(opts.Companion) > 0 {
			target, err := primitives.AddressFromHex("0x0000000000000000000000000000000000000043")
			if err != nil || vm.SetCode(target, opts.Companion) != nil {
				fmt.Fprintln(os.Stderr, "Could not install companion runtime")
				os.Exit(1)
			}
		}

		// Call the contract
		result, err := vm.Call(evm.Call{
			Caller: senderAddress,
			To:     contractAddress,
			Value:  big.NewInt(0),
			Input:  opts.Data,
			Gas:    opts.Gas,
		})

		if err != nil || !result.Success {
			vm.Destroy()
			fmt.Fprintln(os.Stderr, "Guillotine execution failed", err)
			os.Exit(1)
		}
		if opts.Check {
			fmt.Printf("0x%x\n", result.Output)
		}
		vm.Destroy()
	}
}
