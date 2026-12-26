// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

contract CallTarget {
    // The harness installs runtime code into fresh, zeroed storage. Encode
    // the initial value in the getter so no constructor transaction is needed.
    uint256 private encodedValue;

    function getValue() public view returns (uint256) {
        return encodedValue ^ 42;
    }

    function setValue(uint256 value) public {
        encodedValue = value ^ 42;
    }
}

contract ContractCalls {
    address constant target = address(0x43);

    function benchmark() public returns (uint256) {
        (bool read, bytes memory first) = target.call(abi.encodeCall(CallTarget.getValue, ()));
        require(read && abi.decode(first, (uint256)) == 42, "Missing initial value");

        (bool updated,) = target.call(abi.encodeCall(CallTarget.setValue, (100)));
        require(updated, "Update failed");

        (bool readBack, bytes memory second) = target.staticcall(abi.encodeCall(CallTarget.getValue, ()));
        require(readBack && abi.decode(second, (uint256)) == 100, "Update missing");

        // DELEGATECALL reads this contract's independent zeroed storage.
        (bool delegated, bytes memory third) = target.delegatecall(abi.encodeCall(CallTarget.getValue, ()));
        require(delegated && abi.decode(third, (uint256)) == 42, "Delegate read failed");
        return abi.decode(first, (uint256)) + abi.decode(second, (uint256)) + abi.decode(third, (uint256));
    }
}
