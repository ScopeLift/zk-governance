// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {L1ZkToken} from "../../../src/governance/L1ZkToken.sol";
import {DeployL1Governors} from "../DeployL1Governors.s.sol";

// Provisional L1 deployment settings based on Era until the Ethereum parameters are approved in issue #9.
abstract contract L1GovernorsConfig is DeployL1Governors {
  L1ZkToken internal immutable L1_ZK_TOKEN;

  constructor(L1ZkToken _token) {
    L1_ZK_TOKEN = _token;
  }

  function _getDeploymentParams() internal view virtual override returns (DeploymentParams memory _params) {
    _params.chainId = block.chainid;
    _params.token = L1_ZK_TOKEN;
    // ZKsync Era block 73,057,840, from the governor getters and their timelocks' getMinDelay().
    // Token: 0xb83FF6501214ddF40C91C9565d095400f3F45746, timelock 0xe5d21A9179CA2E1F0F327d598D464CcF60d89c3d.
    // GovOps: 0xEEEa739a8b6fB1b8f703E23C9Be03CeeA643b160, timelock 0xC9E442574958f96C026DeF9a50C3236cab17428a.
    _params.tokenGovernor = GovernorParams({
      name: "ZkTokenGovernor",
      votingDelay: 3 days,
      votingPeriod: 7 days,
      proposalThreshold: 21_000_000e18,
      quorum: 630_000_000e18,
      voteExtension: 2 days,
      timelockDelay: 3 days
    });
    _params.govOpsGovernor = GovernorParams({
      name: "ZkGovOpsGovernor",
      votingDelay: 3 days,
      votingPeriod: 7 days,
      proposalThreshold: 21_000_000e18,
      quorum: 630_000_000e18,
      voteExtension: 2 days,
      timelockDelay: 3 days
    });
    // l2-contracts/council/script/configs/ZkProtocolUpgradeEraMainnetConfig.sol at 5c666cf.
    _params.supermajorityGovernor = GovernorParams({
      name: "ZKsync Supermajority Governor",
      votingDelay: 1 days,
      votingPeriod: 7 days,
      proposalThreshold: 21_000_000e18,
      quorum: 1_260_000_000e18,
      voteExtension: 3 days,
      timelockDelay: 1 days
    });
    // Guardian identities are local test actors. Era's Token Governor had open proposals at the pinned block.
    _params.tokenVetoGuardian = vm.addr(uint256(keccak256("token veto guardian")));
    _params.tokenProposeGuardian = vm.addr(uint256(keccak256("token proposal guardian")));
    _params.isTokenProposeGuarded = false;
    _params.govOpsVetoGuardian = vm.addr(uint256(keccak256("govops veto guardian")));
  }
}
