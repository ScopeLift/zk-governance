// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IGovernor} from "@openzeppelin/contracts/governance/IGovernor.sol";
import {IVotes} from "@openzeppelin/contracts/governance/utils/IVotes.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {ZkProtocolUpgradeGovernanceChecks} from "script/ZkProtocolUpgradeGovernanceChecks.sol";
import {
  ProposeProtocolTimelockRoleMigrationEraMainnetVoteHarness
} from "test/harnesses/ProposeProtocolTimelockRoleMigrationEraMainnetHarness.sol";
import {
  ZkProtocolUpgradeGovernanceEraMainnetDeployed
} from "test/helpers/ZkProtocolUpgradeGovernanceEraMainnetDeployed.sol";
import {IZkCheatcodes} from "test/interfaces/IZkCheatcodes.sol";

/// @notice The live protocol upgrade governance contracts deployed on ZKsync Era mainnet, handed the Protocol Timelock
/// roles by the six calls of the published role migration proposal rather than by the migration script. The calls pass
/// through the live `ZkProtocolGovernor`: a delegate proposes them, votes FOR with a quorum, and queues and executes
/// them. The deployment checks run before the migration and the role checks after it, as in the script.
abstract contract ZkProtocolUpgradeGovernanceEraMainnetPublishedMigration is
  ZkProtocolUpgradeGovernanceEraMainnetDeployed
{
  function _migrateDeployedProtocolTimelockRoles(
    DeploymentParams memory _params,
    ZkProtocolUpgradeGovernanceChecks.Deployment memory _deployment
  ) internal override returns (IGovernor _protocolGovernor) {
    IZkCheatcodes(address(vm)).zkVmSkip();
    ProposeProtocolTimelockRoleMigrationEraMainnetVoteHarness _migration =
      new ProposeProtocolTimelockRoleMigrationEraMainnetVoteHarness(_deployment, _deployer(), DEFAULT_SENDER);
    _migration.disableLogging();
    _protocolGovernor = IGovernor(_migration.exposed__protocolGovernor());

    _migration.exposed__validateExistingDeployment();
    _passAndExecutePublishedMigration(_params, _protocolGovernor);
    _migration.exposed__checkAfterMigration();
  }

  // Proposes the published migration calls on `_protocolGovernor` from `DEFAULT_SENDER`, which votes them through
  // with a quorum of FOR votes, then queues and executes them. The Protocol Timelock's minimum delay is 0, so the
  // proposal executes as soon as it is queued. The published proposal gives only its calls, so the description is a
  // stand-in; nothing checked depends on it.
  function _passAndExecutePublishedMigration(DeploymentParams memory _params, IGovernor _protocolGovernor) internal {
    address[] memory _targets = new address[](6);
    _targets[0] = _params.protocolTimelock;
    _targets[1] = _params.protocolTimelock;
    _targets[2] = _params.protocolTimelock;
    _targets[3] = _params.protocolTimelock;
    _targets[4] = _params.protocolTimelock;
    _targets[5] = _params.protocolTimelock;
    uint256[] memory _values = new uint256[](6);
    bytes[] memory _calldatas = new bytes[](6);
    _calldatas[0] = MIGRATION_GRANT_PROPOSER_CALLDATA;
    _calldatas[1] = MIGRATION_GRANT_EXECUTOR_CALLDATA;
    _calldatas[2] = MIGRATION_GRANT_CANCELLER_CALLDATA;
    _calldatas[3] = MIGRATION_REVOKE_PROPOSER_CALLDATA;
    _calldatas[4] = MIGRATION_REVOKE_EXECUTOR_CALLDATA;
    _calldatas[5] = MIGRATION_REVOKE_CANCELLER_CALLDATA;
    string memory _description = "# Move Protocol Timelock roles to the ZKsync Protocol Upgrade Veto Governor";

    // The governor counts votes one tick before its clock, and votes count from the second after they are delegated.
    uint256 _votes =
      Math.max(_protocolGovernor.quorum(_protocolGovernor.clock() - 1), _protocolGovernor.proposalThreshold());
    _dealAndDelegateZk(IVotes(_params.zkToken), DEFAULT_SENDER, _votes);
    vm.warp(block.timestamp + 1);

    vm.prank(DEFAULT_SENDER);
    uint256 _proposalId = _protocolGovernor.propose(_targets, _values, _calldatas, _description);
    vm.warp(_protocolGovernor.proposalSnapshot(_proposalId) + 1);
    vm.prank(DEFAULT_SENDER);
    _protocolGovernor.castVote(_proposalId, 1);
    vm.warp(_protocolGovernor.proposalDeadline(_proposalId) + 1);
    bytes32 _descriptionHash = keccak256(bytes(_description));
    _protocolGovernor.queue(_targets, _values, _calldatas, _descriptionHash);
    _protocolGovernor.execute(_targets, _values, _calldatas, _descriptionHash);
  }
}
