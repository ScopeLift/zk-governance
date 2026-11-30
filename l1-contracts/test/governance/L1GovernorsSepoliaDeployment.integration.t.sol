// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {L1ZkToken} from "../../src/governance/L1ZkToken.sol";
import {DeployL1Governors} from "../../scripts/governance/DeployL1Governors.s.sol";
import {DeployL1GovernorsSepolia} from "../../scripts/governance/DeployL1GovernorsSepolia.s.sol";
import {L1GovernorsDeploymentTest} from "./L1GovernorsDeployment.integration.t.sol";
import {setSimulationAddresses} from "./helpers/L1GovernorsSimulationParams.sol";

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

contract L1GovernorsDeploymentSepoliaSimulation is L1GovernorsDeploymentTest {
  function _selectFork() internal override {
    vm.createSelectFork("sepolia", 12_005_134);
  }

  function _createDeployment(L1ZkToken _token) internal override returns (DeployL1Governors) {
    return new DeployL1GovernorsSepoliaSimulationConfig(_token);
  }
}

contract L1GovernorsSepoliaDeploymentTest is Test {
  function test_RevertIf_TheSepoliaTokenProxyIsUnconfigured() public {
    vm.chainId(11_155_111);
    DeployL1GovernorsSepolia _script = new DeployL1GovernorsSepolia();
    vm.expectRevert("DeployL1Governors: expected an initialized timestamp-based L1ZkToken proxy");
    _script.run();
  }

  function test_RevertIf_TheSepoliaDeploymentScriptRunsOnMainnet() public {
    vm.chainId(1);
    DeployL1GovernorsSepolia _script = new DeployL1GovernorsSepolia();
    vm.expectRevert("DeployL1Governors: wrong chain for the selected configuration");
    _script.run();
  }
}
