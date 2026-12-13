// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {L1ZkToken} from "../../../src/governance/L1ZkToken.sol";
import {DeployL1Governors} from "../../../scripts/governance/DeployL1Governors.s.sol";
import {DeployL1ZkTokenLocalTestConfig} from "./DeployL1ZkTokenLocalTestConfig.sol";
import {expectedGovernorParams} from "./L1GovernorsSimulationParams.sol";
import {SIMULATION_TOKEN_ADMIN, SIMULATION_PROXY_UPGRADE_OWNER} from "./L1ZkTokenSimulationAddresses.sol";
import {L1GovernorsTest} from "./L1GovernorsTest.sol";

contract DeployL1GovernorsSimulation is DeployL1Governors {
  L1ZkToken internal immutable L1_ZK_TOKEN;

  constructor(L1ZkToken _token) {
    L1_ZK_TOKEN = _token;
  }

  function run() public override {
    DeployL1Governors.run();
  }

  function _getDeploymentParams() internal view override returns (DeploymentParams memory) {
    return expectedGovernorParams(L1_ZK_TOKEN, vm);
  }

  function _log(string memory) internal pure override {}
}

abstract contract L1GovernorsLocal is L1GovernorsTest {
  function _setUpNetwork() internal override {}

  function _fetchOrDeploySystem() internal override returns (SystemUnderTest memory) {
    DeployL1ZkTokenLocalTestConfig _token =
      new DeployL1ZkTokenLocalTestConfig(block.chainid, SIMULATION_TOKEN_ADMIN, SIMULATION_PROXY_UPGRADE_OWNER);
    _token.run();
    return _deployGovernors(_token, SIMULATION_TOKEN_ADMIN, new DeployL1GovernorsSimulation(_token.token()));
  }
}
