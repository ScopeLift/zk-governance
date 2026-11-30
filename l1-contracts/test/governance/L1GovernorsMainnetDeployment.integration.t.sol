// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {L1ZkToken} from "../../src/governance/L1ZkToken.sol";
import {DeployL1Governors} from "../../scripts/governance/DeployL1Governors.s.sol";
import {DeployL1GovernorsMainnet} from "../../scripts/governance/DeployL1GovernorsMainnet.s.sol";
import {L1GovernorsDeploymentTest} from "./L1GovernorsDeployment.integration.t.sol";
import {setSimulationAddresses} from "./helpers/L1GovernorsSimulationParams.sol";

contract DeployL1GovernorsMainnetSimulationConfig is DeployL1GovernorsMainnet {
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

contract L1GovernorsDeploymentMainnetSimulation is L1GovernorsDeploymentTest {
  function _selectFork() internal override {
    vm.createSelectFork("mainnet", 26_284_066);
  }

  function _createDeployment(L1ZkToken _token) internal override returns (DeployL1Governors) {
    return new DeployL1GovernorsMainnetSimulationConfig(_token);
  }
}

contract L1GovernorsMainnetDeploymentTest is Test {
  function test_RevertIf_TheMainnetTokenProxyIsUnconfigured() public {
    vm.chainId(1);
    DeployL1GovernorsMainnet _script = new DeployL1GovernorsMainnet();
    vm.expectRevert("DeployL1Governors: expected an initialized timestamp-based L1ZkToken proxy");
    _script.run();
  }

  function test_RevertIf_TheMainnetDeploymentScriptRunsOnSepolia() public {
    vm.chainId(11_155_111);
    DeployL1GovernorsMainnet _script = new DeployL1GovernorsMainnet();
    vm.expectRevert("DeployL1Governors: wrong chain for the selected configuration");
    _script.run();
  }
}
