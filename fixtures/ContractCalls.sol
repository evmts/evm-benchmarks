// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// The harness installs runtime code without running a constructor, so the
/// contract calls itself. Its storage starts at zero.
contract ContractCalls {
    uint256 private value;

    function getValue() public view returns (uint256) {
        return value;
    }

    function setValue(uint256 newValue) public {
        value = newValue;
    }

    function benchmark() public returns (uint256) {
        address target = address(this);

        (bool success1, bytes memory data1) = target.call(abi.encodeCall(this.getValue, ()));
        require(success1, "Call failed");
        uint256 result = abi.decode(data1, (uint256));

        (bool success2,) = target.call(abi.encodeCall(this.setValue, (100)));
        require(success2, "Call failed");

        (bool success3, bytes memory data3) = target.staticcall(abi.encodeCall(this.getValue, ()));
        require(success3, "Static call failed");
        result += abi.decode(data3, (uint256));

        (bool success4, bytes memory data4) = target.delegatecall(abi.encodeCall(this.getValue, ()));
        require(success4, "Delegate call failed");
        result += abi.decode(data4, (uint256));

        return result;
    }
}
