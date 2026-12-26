package runner

import (
	"encoding/hex"
	"flag"
	"fmt"
	"os"
	"strings"
)

type Options struct {
	Code, Data, Companion []byte
	Gas                   uint64
	Runs                  int
	Startup, Check        bool
}

func Decode(input string) ([]byte, error) {
	if strings.HasPrefix(input, "0x") || strings.HasPrefix(input, "0X") {
		input = input[2:]
	}
	return hex.DecodeString(input)
}

func Parse() Options {
	var opts Options
	code := flag.String("bytecode", "", "Hex-encoded runtime code")
	data := flag.String("calldata", "", "Hex-encoded calldata")
	companion := flag.String("companion-code", "", "Runtime code for address 0x43")
	flag.Uint64Var(&opts.Gas, "gas-limit", 30000000, "Execution gas limit")
	flag.IntVar(&opts.Runs, "internal-runs", 1, "Number of internal runs")
	flag.BoolVar(&opts.Startup, "measure-startup", false, "Only measure startup")
	flag.BoolVar(&opts.Check, "check", false, "Print return bytes")
	flag.Parse()

	if *code == "" || opts.Runs < 1 {
		fmt.Fprintln(os.Stderr, "Expected --bytecode and a positive run count")
		os.Exit(1)
	}
	var err error
	opts.Code, err = Decode(*code)
	if err == nil {
		opts.Data, err = Decode(*data)
	}
	if err == nil {
		opts.Companion, err = Decode(*companion)
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	return opts
}
