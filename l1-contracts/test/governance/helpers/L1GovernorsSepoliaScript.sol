// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {L1ZkToken} from "../../../src/governance/L1ZkToken.sol";
import {DeployL1GovernorsSepolia} from "../../../scripts/governance/DeployL1GovernorsSepolia.s.sol";
import {DeployL1ZkTokenSepoliaSimulationConfig} from "./DeployL1ZkTokenSepoliaSimulationConfig.sol";
import {SEPOLIA_FORK_BLOCK} from "../../../council/test/utils/L1ForkBlocks.sol";
import {setSimulationAddresses} from "./L1GovernorsSimulationParams.sol";
import {SIMULATION_TOKEN_ADMIN} from "./L1ZkTokenSimulationAddresses.sol";
import {L1GovernorsTest} from "./L1GovernorsTest.sol";

contract DeployL1GovernorsSepoliaSimulationConfig is DeployL1GovernorsSepolia {
  L1ZkToken internal immutable L1_ZK_TOKEN;

  constructor(L1ZkToken _token) {
    L1_ZK_TOKEN = _token;
  }

  function _getDeploymentParams() internal view override returns (DeploymentParams memory _params) {
    _params = super._getDeploymentParams();
    setSimulationAddresses(_params, L1_ZK_TOKEN, vm);
  }

  function _log(string memory) internal pure override {}
}

abstract contract L1GovernorsSepoliaScript is L1GovernorsTest {
  function _setUpNetwork() internal override {
    vm.createSelectFork("sepolia", SEPOLIA_FORK_BLOCK);
  }

  function _fetchOrDeploySystem() internal override returns (SystemUnderTest memory) {
    DeployL1ZkTokenSepoliaSimulationConfig _token = new DeployL1ZkTokenSepoliaSimulationConfig();
    _token.run();
    return
      _deployGovernors(_token, SIMULATION_TOKEN_ADMIN, new DeployL1GovernorsSepoliaSimulationConfig(_token.token()));
  }
}
