// SPDX-License-Identifier: MIT

// Copied from l2-contracts/council/script/configs/ZkProtocolUpgradeDeploymentConfig.sol at commit
// 7b6129bcc10f9ef24a0852a47d9137325ef0f6a8 and modified for L1.
// L1-specific changes are marked inline.

pragma solidity ^0.8.24;

// Deployment parameters for the L1 Council and Veto Governors and their timelock.
//
// The Supermajority Governor and override timelock addresses are outputs of `DeployL1Governors`, so they are
// not params: `DeployZkProtocolUpgradeGovernance` reads them from the environment.
abstract contract ZkProtocolUpgradeDeploymentConfig {
  struct DeploymentParams {
    // L1 uses the expected chain ID to reject deployment on the wrong network.
    uint256 chainId;
    // Existing contracts.
    // The initialized L1ZkToken proxy used by the Veto and Supermajority Governors.
    address zkToken;
    // L1 supplies a delay for the Protocol Timelock created by the deployment script.
    uint256 protocolTimelockMinDelay;
    // Administers the Council Governor, the Veto Governor and `CouncilERC20`.
    address governanceAdmin;
    // CouncilERC20. Each member is minted exactly one seat, which is also the per-member maximum.
    string councilTokenName;
    string councilTokenSymbol;
    uint256 votesPerCouncilSeat;
    address[] councilMembers;
    // ZkProtocolUpgradeCouncilGovernor. Its quorum and super-quorum are both `councilGovernorQuorumSeats` seats.
    string councilGovernorName;
    uint48 councilGovernorVotingDelay;
    uint32 councilGovernorVotingPeriod;
    uint256 councilGovernorProposalThreshold;
    uint256 councilGovernorQuorumSeats;
    // ZkProtocolUpgradeVetoGovernor. The extension threshold is a percentage of the veto threshold.
    string vetoGovernorName;
    uint48 vetoGovernorVotingDelay;
    uint32 vetoGovernorVotingPeriod;
    uint256 vetoGovernorProposalThreshold;
    uint256 vetoGovernorVetoThreshold;
    uint48 vetoGovernorVotingPeriodExtension;
    uint16 vetoGovernorVotingPeriodExtensionThresholdPct;
    address vetoGovernorVetoGuardian;
    uint48 vetoGovernorVetoOverrideDuration;
    // The Supermajority Governor (`ZkProtocolGovernor`); the types match its constructor.
    string supermajorityGovernorName;
    uint48 supermajorityGovernorVotingDelay;
    uint32 supermajorityGovernorVotingPeriod;
    uint256 supermajorityGovernorProposalThreshold;
    uint224 supermajorityGovernorQuorum;
    uint64 supermajorityGovernorLateQuorumVoteExtension;
    // The override timelock, an OpenZeppelin v4 `TimelockController`.
    uint256 overrideTimelockMinDelay;
  }

  // The admin role of an OpenZeppelin v4 `TimelockController`, which v5 replaced with `DEFAULT_ADMIN_ROLE`. The
  // override timelock is v4 and the new Protocol Timelock is v5.
  bytes32 internal constant TIMELOCK_ADMIN_ROLE = keccak256("TIMELOCK_ADMIN_ROLE");

  function _deploymentParams() internal view virtual returns (DeploymentParams memory);
}
