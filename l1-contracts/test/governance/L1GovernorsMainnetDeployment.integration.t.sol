// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {DeployL1GovernorsMainnet} from "../../scripts/governance/DeployL1GovernorsMainnet.s.sol";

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
