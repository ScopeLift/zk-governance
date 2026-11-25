// SPDX-License-Identifier: MIT

// Copied from l2-contracts/council/test/utils/TestHelpers.sol at commit
// 5c666cfff9df834c351d49c48026b10632bc11e2.
// The L1 helper filters zero, Ethereum precompiles, and Foundry-reserved addresses.

pragma solidity 0.8.30;

import {Test, Vm} from "forge-std/Test.sol";

abstract contract TestHelpers is Test {
  // Counts the recorded logs emitted by the given contract.
  function _countLogsEmittedBy(address _emitter) internal returns (uint256 _count) {
    Vm.Log[] memory _logs = vm.getRecordedLogs();
    for (uint256 _i = 0; _i < _logs.length; _i += 1) {
      if (_logs[_i].emitter == _emitter) {
        _count += 1;
      }
    }
  }

  // Excludes the zero address, EVM precompiles, and addresses reserved by Forge.
  function _assumeValidCaller(address _account) internal pure {
    assumeNotZeroAddress(_account);
    assumeNotForgeAddress(_account);
    assumeNotPrecompile(_account);
    // The pinned forge-std predates Cancun's point evaluation precompile.
    vm.assume(_account != address(0x0a));
  }
}
