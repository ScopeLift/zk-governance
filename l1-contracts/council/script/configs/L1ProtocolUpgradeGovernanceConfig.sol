// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {ZkProtocolUpgradeDeploymentConfig} from "./ZkProtocolUpgradeDeploymentConfig.sol";

// L1 configuration using governor settings from
// l2-contracts/council/script/configs/ZkProtocolUpgradeEraMainnetConfig.sol at commit
// 7b6129bcc10f9ef24a0852a47d9137325ef0f6a8 (ScopeLift/zk-governance#91).
abstract contract L1ProtocolUpgradeGovernanceConfig is ZkProtocolUpgradeDeploymentConfig {
  function _governanceParams(
    uint256 _chainId,
    address _token,
    address _governanceAdmin,
    address _vetoGuardian,
    address[] memory _councilMembers
  ) internal pure returns (DeploymentParams memory) {
    return DeploymentParams({
      chainId: _chainId,
      zkToken: _token,
      // getMinDelay() on the Era Protocol Timelock (0x085b8B6407f150D62adB1EF926F7f304600ec714) at block 73,057,840.
      // TODO: Confirm the Ethereum Protocol Timelock delays. Zero is provisional.
      protocolTimelockMinDelay: 0,
      governanceAdmin: _governanceAdmin,
      councilTokenName: "ZKsync Protocol Upgrade Council Seat",
      councilTokenSymbol: "ZKPUC",
      votesPerCouncilSeat: 1e18,
      councilMembers: _councilMembers,
      councilGovernorName: "ZKsync Protocol Upgrade Council",
      councilGovernorVotingDelay: 1 days,
      councilGovernorVotingPeriod: 3 days,
      councilGovernorProposalThreshold: 1e18,
      councilGovernorQuorumSeats: 2,
      vetoGovernorName: "ZKsync Protocol Upgrade Veto Governor",
      vetoGovernorVotingDelay: 1 days,
      vetoGovernorVotingPeriod: 5 days,
      vetoGovernorProposalThreshold: 0,
      vetoGovernorVetoThreshold: 630_000_000e18,
      vetoGovernorVotingPeriodExtension: 4 days,
      vetoGovernorVotingPeriodExtensionThresholdPct: 50,
      vetoGovernorVetoGuardian: _vetoGuardian,
      vetoGovernorVetoOverrideDuration: 14 days,
      supermajorityGovernorName: "ZKsync Supermajority Governor",
      supermajorityGovernorVotingDelay: 1 days,
      supermajorityGovernorVotingPeriod: 7 days,
      supermajorityGovernorProposalThreshold: 21_000_000e18,
      supermajorityGovernorQuorum: 1_260_000_000e18,
      supermajorityGovernorLateQuorumVoteExtension: 3 days,
      overrideTimelockMinDelay: 1 days
    });
  }
}
