// SPDX-License-Identifier: MIT

// Copied from l2-contracts/test/harnesses/ZkTokenFakeV2ClockChange.sol at commit
// 405a9fbfb828b508342f1ae5393b722dee60b0b6.
pragma solidity 0.8.24;

import {ZkTokenV1} from "../../../src/governance/ZkTokenV1.sol";
import {SafeCastUpgradeable} from "openzeppelin-contracts-upgradeable-v4/utils/math/SafeCastUpgradeable.sol";

/// @dev This is a "fake" version 2 of the ZkToken, used only for testing that an upgrade fails when the
/// clock mode changes.
/// @custom:oz-upgrades-from ZkTokenV1
contract ZkTokenFakeV2ClockChange is ZkTokenV1 {
  function initializeFakeV2(uint256 _initialValue) public reinitializer(2) {}

  function clock() public view virtual override returns (uint48) {
    return SafeCastUpgradeable.toUint48(block.number);
  }
}
