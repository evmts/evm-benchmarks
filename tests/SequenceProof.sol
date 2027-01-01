// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import {Factorial} from "../fixtures/Factorial.sol";
import {Fibonacci} from "../fixtures/Fibanacci.sol";

// SMTChecker postconditions for arbitrary uint256 inputs on normal return.
// Inherit the fixtures so these are internal calls to the actual loop bodies.
contract FactorialProof is Factorial {
    function check(uint256 n) public pure {
        uint256 result = Benchmark(n);
        // Make the saturation branch explicit for the CHC solver. The maximum
        // is itself >= every uint256 input, so the lower bound holds either way.
        assert(result == type(uint256).max || result >= n);
        assert((result == 1) == (n <= 1));
    }
}

contract FibonacciProof is Fibonacci {
    function check(uint256 n) public pure {
        uint256 result = Benchmark(n);
        assert((result == 0) == (n == 0));
        assert((result == 1) == (n == 1 || n == 2));
    }
}
