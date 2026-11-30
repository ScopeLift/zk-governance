// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {DeployZkProtocolUpgradeGovernanceSepolia} from "../script/DeployZkProtocolUpgradeGovernanceSepolia.s.sol";

contract L1ProtocolUpgradeSepoliaDeploymentTest is Test {
  function test_RevertIf_TheSepoliaTokenProxyIsUnconfigured() public {
    vm.chainId(11_155_111);
    DeployZkProtocolUpgradeGovernanceSepolia _script = new DeployZkProtocolUpgradeGovernanceSepolia();
    vm.expectRevert("SupermajorityGovernorChecks: zkToken has no code; set it to the ZK token");
    _script.run();
  }

  function test_RevertIf_TheSepoliaScriptRunsOnMainnet() public {
    vm.chainId(1);
    DeployZkProtocolUpgradeGovernanceSepolia _script = new DeployZkProtocolUpgradeGovernanceSepolia();
    vm.expectRevert("DeployZkProtocolUpgradeGovernance: wrong chain for the selected configuration");
    _script.run();
    vm.expectRevert("DeployZkProtocolUpgradeGovernance: wrong chain for the selected configuration");
    _script.check();
  }
}
