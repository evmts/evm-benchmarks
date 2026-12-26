package main

import (
	"fmt"
	"math/big"
	"os"

	"bench/src/internal/runner"

	"github.com/ethereum/go-ethereum/common"
	"github.com/ethereum/go-ethereum/core/rawdb"
	"github.com/ethereum/go-ethereum/core/state"
	"github.com/ethereum/go-ethereum/core/tracing"
	"github.com/ethereum/go-ethereum/core/vm"
	"github.com/ethereum/go-ethereum/params"
	"github.com/ethereum/go-ethereum/triedb"
	"github.com/holiman/uint256"
)

func main() {
	opts := runner.Parse()
	if opts.Startup {
		return
	}

	// Set up addresses
	senderAddress := common.HexToAddress("0x0000000000000000000000000000000000000001")
	contractAddress := common.HexToAddress("0x0000000000000000000000000000000000000042")

	// Execute the call multiple times
	for i := 0; i < opts.Runs; i++ {
		// Create a new state database for each run
		memDb := rawdb.NewMemoryDatabase()
		tdb := triedb.NewDatabase(memDb, nil)
		statedb, err := state.New(common.Hash{}, state.NewDatabase(tdb, nil))
		if err != nil {
			fmt.Fprintf(os.Stderr, "Error creating state: %v\n", err)
			os.Exit(1)
		}

		// Set sender balance (100 ETH in wei)
		balance, _ := new(big.Int).SetString("100000000000000000000", 10)
		balanceU256 := new(uint256.Int)
		balanceU256.SetBytes(balance.Bytes())
		statedb.SetBalance(senderAddress, balanceU256, tracing.BalanceChangeUnspecified)

		// Set contract code
		statedb.SetCode(contractAddress, opts.Code, tracing.CodeChangeUnspecified)
		if len(opts.Companion) > 0 {
			statedb.SetCode(common.HexToAddress("0x43"), opts.Companion, tracing.CodeChangeUnspecified)
		}

		// Create block context
		blockContext := vm.BlockContext{
			CanTransfer: func(db vm.StateDB, addr common.Address, amount *uint256.Int) bool {
				return db.GetBalance(addr).Cmp(amount) >= 0
			},
			Transfer: func(db vm.StateDB, sender, recipient common.Address, amount *uint256.Int) {
				db.SubBalance(sender, amount, tracing.BalanceChangeTransfer)
				db.AddBalance(recipient, amount, tracing.BalanceChangeTransfer)
			},
			GetHash: func(uint64) common.Hash {
				return common.Hash{}
			},
			Coinbase:    common.Address{},
			BlockNumber: big.NewInt(1),
			Time:        1,
			Difficulty:  big.NewInt(0),
			GasLimit:    max(30000000, opts.Gas),
			Random:      &common.Hash{},
			BlobBaseFee: big.NewInt(1),
			BaseFee:     big.NewInt(1000000000),
		}

		// Create transaction context
		txContext := vm.TxContext{
			Origin:     senderAddress,
			GasPrice:   big.NewInt(1000000000),
			BlobFeeCap: big.NewInt(0),
		}

		// The benchmark uses block one. Activate Cancun at genesis.
		zero := big.NewInt(0)
		genesis := uint64(0)
		config := &params.ChainConfig{
			ChainID: big.NewInt(1), HomesteadBlock: zero,
			EIP150Block: zero, EIP155Block: zero, EIP158Block: zero,
			ByzantiumBlock: zero, ConstantinopleBlock: zero, PetersburgBlock: zero,
			IstanbulBlock: zero, BerlinBlock: zero, LondonBlock: zero,
			TerminalTotalDifficulty: zero, ShanghaiTime: &genesis, CancunTime: &genesis,
		}
		rules := config.Rules(blockContext.BlockNumber, true, blockContext.Time)
		statedb.Prepare(rules, senderAddress, blockContext.Coinbase, &contractAddress, vm.ActivePrecompiles(rules), nil)
		vmConfig := vm.Config{}
		evm := vm.NewEVM(blockContext, statedb, config, vmConfig)
		evm.SetTxContext(txContext)

		// Execute the contract call
		ret, _, err := evm.Call(
			senderAddress,
			contractAddress,
			opts.Data,
			opts.Gas,
			uint256.NewInt(0),
		)

		if err != nil {
			fmt.Fprintln(os.Stderr, "Geth execution failed", err)
			os.Exit(1)
		}
		if opts.Check {
			fmt.Printf("0x%x\n", ret)
		}
	}
}
