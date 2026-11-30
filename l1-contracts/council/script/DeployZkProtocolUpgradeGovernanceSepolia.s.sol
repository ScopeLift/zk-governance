// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {DeployZkProtocolUpgradeGovernance} from "./DeployZkProtocolUpgradeGovernance.s.sol";
import {L1ProtocolUpgradeGovernanceConfig} from "./configs/L1ProtocolUpgradeGovernanceConfig.sol";

contract DeployZkProtocolUpgradeGovernanceSepolia is
  DeployZkProtocolUpgradeGovernance,
  L1ProtocolUpgradeGovernanceConfig
{
  // Set the Ethereum Sepolia token proxy, authorities and Council roster before deployment.
  address internal constant L1_ZK_TOKEN = address(0);
  address internal constant GOVERNANCE_ADMIN = address(0);
  address internal constant VETO_GUARDIAN = address(0);

  function run() public override {
    DeployZkProtocolUpgradeGovernance.run();
  }

  function _deploymentParams() internal pure override returns (DeploymentParams memory) {
    address[] memory _councilMembers = new address[](0);
    return _governanceParams(11_155_111, L1_ZK_TOKEN, GOVERNANCE_ADMIN, VETO_GUARDIAN, _councilMembers);
  }
}
