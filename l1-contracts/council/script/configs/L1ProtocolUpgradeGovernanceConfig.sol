// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {VmSafe} from "forge-std/Vm.sol";
import {ZkProtocolUpgradeDeploymentConfig} from "./ZkProtocolUpgradeDeploymentConfig.sol";

// Governor values from l2-contracts/council/script/configs/ZkProtocolUpgradeEraMainnetConfig.sol at
// 5c666cfff9df834c351d49c48026b10632bc11e2. The Ethereum settings and authorities are pending #9.
abstract contract L1ProtocolUpgradeGovernanceConfig is ZkProtocolUpgradeDeploymentConfig {
  VmSafe private constant VM = VmSafe(address(uint160(uint256(keccak256("hevm cheat code")))));
  address internal immutable L1_ZK_TOKEN;
  uint256 internal immutable CHAIN_ID;

  constructor(address _token, uint256 _chainId) {
    L1_ZK_TOKEN = _token;
    CHAIN_ID = _chainId;
  }

  function _deploymentParams() internal view virtual override returns (DeploymentParams memory) {
    address[] memory _councilMembers = new address[](2);
    _councilMembers[0] = VM.addr(uint256(keccak256("council member 1")));
    _councilMembers[1] = VM.addr(uint256(keccak256("council member 2")));

    return DeploymentParams({
      chainId: CHAIN_ID,
      zkToken: L1_ZK_TOKEN,
      // getMinDelay() on the Era Protocol Timelock (0x085b8B6407f150D62adB1EF926F7f304600ec714) at block 73,057,840.
      protocolTimelockMinDelay: 0,
      governanceAdmin: VM.addr(uint256(keccak256("governance admin"))),
      councilTokenName: "ZKsync Protocol Upgrade Council Seat",
      councilTokenSymbol: "ZKPUC",
      votesPerCouncilSeat: 1e18,
      councilMembers: _councilMembers,
      councilGovernorName: "ZKsync Protocol Upgrade Council",
      councilGovernorVotingDelay: 1 days,
      councilGovernorVotingPeriod: 3 days,
      councilGovernorProposalThreshold: 1e18,
      vetoGovernorName: "ZKsync Protocol Upgrade Veto Governor",
      vetoGovernorVotingDelay: 1 days,
      vetoGovernorVotingPeriod: 7 days,
      vetoGovernorProposalThreshold: 0,
      vetoGovernorVetoThreshold: 630_000_000e18,
      vetoGovernorVotingPeriodExtension: 2 days,
      vetoGovernorVotingPeriodExtensionThresholdPct: 50,
      vetoGovernorVetoGuardian: VM.addr(uint256(keccak256("foundation veto guardian"))),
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
