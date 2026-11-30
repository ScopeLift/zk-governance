// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {DeployZkProtocolUpgradeGovernanceMainnet} from "../script/DeployZkProtocolUpgradeGovernanceMainnet.s.sol";

contract L1ProtocolUpgradeMainnetDeploymentTest is Test {
  function test_RevertIf_TheMainnetTokenProxyIsUnconfigured() public {
    vm.chainId(1);
    DeployZkProtocolUpgradeGovernanceMainnet _script = new DeployZkProtocolUpgradeGovernanceMainnet();
    vm.expectRevert("SupermajorityGovernorChecks: zkToken has no code; set it to the ZK token");
    _script.run();
  }

  function test_RevertIf_TheMainnetScriptRunsOnSepolia() public {
    vm.chainId(11_155_111);
    DeployZkProtocolUpgradeGovernanceMainnet _script = new DeployZkProtocolUpgradeGovernanceMainnet();
    vm.expectRevert("DeployZkProtocolUpgradeGovernance: wrong chain for the selected configuration");
    _script.run();
    vm.expectRevert("DeployZkProtocolUpgradeGovernance: wrong chain for the selected configuration");
    _script.check();
  }
}
