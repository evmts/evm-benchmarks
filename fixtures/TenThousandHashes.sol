// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.17;

contract TenThousandHashes {
    function Benchmark() external pure returns (bytes32 result) {
        for (uint256 i = 0; i < 10_000; i++) {
            result = keccak256(abi.encodePacked(result, i));
        }
    }
}