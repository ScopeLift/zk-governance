// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {L1ZkToken} from "../../../src/governance/L1ZkToken.sol";
import {DeployL1Governors} from "../../../scripts/governance/DeployL1Governors.s.sol";
import {VmSafe} from "forge-std/Vm.sol";

// Keep simulation actors separate from the network policy used by the deployment scripts.
function setSimulationAddresses(DeployL1Governors.DeploymentParams memory _params, L1ZkToken _token, VmSafe _vm) pure {
  _params.token = _token;
  _params.tokenVetoGuardian = _vm.addr(uint256(keccak256("token veto guardian")));
  _params.tokenProposeGuardian = _vm.addr(uint256(keccak256("token proposal guardian")));
  _params.govOpsVetoGuardian = _vm.addr(uint256(keccak256("govops veto guardian")));
}

// Independent Era policy expectations for the deployment assertions and the local deployment fixture.
function expectedGovernorParams(L1ZkToken _token, VmSafe _vm)
  view
  returns (DeployL1Governors.DeploymentParams memory _params)
{
  _params.chainId = block.chainid;
  setSimulationAddresses(_params, _token, _vm);
  // ZKsync Era block 73,057,840, from the governor getters and their timelocks' getMinDelay().
  // Token: 0xb83FF6501214ddF40C91C9565d095400f3F45746, timelock 0xe5d21A9179CA2E1F0F327d598D464CcF60d89c3d.
  // GovOps: 0xEEEa739a8b6fB1b8f703E23C9Be03CeeA643b160, timelock 0xC9E442574958f96C026DeF9a50C3236cab17428a.
  _params.tokenGovernor = DeployL1Governors.GovernorParams({
    name: "ZkTokenGovernor",
    votingDelay: 3 days,
    votingPeriod: 7 days,
    proposalThreshold: 21_000_000e18,
    quorum: 630_000_000e18,
    voteExtension: 2 days,
    timelockDelay: 3 days
  });
  _params.govOpsGovernor = DeployL1Governors.GovernorParams({
    name: "ZkGovOpsGovernor",
    votingDelay: 3 days,
    votingPeriod: 7 days,
    proposalThreshold: 21_000_000e18,
    quorum: 630_000_000e18,
    voteExtension: 2 days,
    timelockDelay: 3 days
  });
  // Supermajority and override timelock settings from ScopeLift/zk-governance#91 (7b6129b).
  _params.supermajorityGovernor = DeployL1Governors.GovernorParams({
    name: "ZKsync Supermajority Governor",
    votingDelay: 1 days,
    votingPeriod: 7 days,
    proposalThreshold: 21_000_000e18,
    quorum: 1_260_000_000e18,
    voteExtension: 3 days,
    timelockDelay: 1 days
  });
  // Era's Token Governor had open proposals at the pinned block.
  _params.isTokenProposeGuarded = false;
}
