// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {DeployL1GovernorsSepolia} from "../../scripts/governance/DeployL1GovernorsSepolia.s.sol";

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
