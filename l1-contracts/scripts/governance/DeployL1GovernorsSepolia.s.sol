// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {L1ZkToken} from "../../src/governance/L1ZkToken.sol";
import {DeployL1Governors} from "./DeployL1Governors.s.sol";

contract DeployL1GovernorsSepolia is DeployL1Governors {
  function run() public override {
    DeployL1Governors.run();
  }

  function _getDeploymentParams() internal view virtual override returns (DeploymentParams memory _params) {
    _params.chainId = 11_155_111;
    // Set the initialized L1 token proxy and the approved Ethereum guardian addresses before deployment.
    _params.token = L1ZkToken(address(0));
    _params.tokenVetoGuardian = address(0);
    _params.tokenProposeGuardian = address(0);
    _params.isTokenProposeGuarded = false;
    _params.govOpsVetoGuardian = address(0);

    // Token and GovOps settings from their Era governors and timelocks at block 73,057,840 (#39).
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
    // Supermajority and override timelock settings from ScopeLift/zk-governance#91 (7b6129b).
    _params.supermajorityGovernor = GovernorParams({
      name: "ZKsync Supermajority Governor",
      votingDelay: 1 days,
      votingPeriod: 7 days,
      proposalThreshold: 21_000_000e18,
      quorum: 1_260_000_000e18,
      voteExtension: 3 days,
      timelockDelay: 1 days
    });
  }
}
