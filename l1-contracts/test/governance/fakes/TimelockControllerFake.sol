// SPDX-License-Identifier: MIT

// Copied from l2-contracts/test/fakes/TimelockControllerFake.sol at commit
// 5c666cfff9df834c351d49c48026b10632bc11e2.

pragma solidity ^0.8.24;

import {TimelockController} from "openzeppelin-contracts-v4/governance/TimelockController.sol";

contract TimelockControllerFake is TimelockController {
  constructor(address _admin) TimelockController(0 days, new address[](0), new address[](0), _admin) {}
}
