// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IGovernor} from "@openzeppelin/contracts/governance/IGovernor.sol";
import {ZkProtocolUpgradeGovernanceChecks} from "script/ZkProtocolUpgradeGovernanceChecks.sol";
import {ZkProtocolUpgradeGovernanceTest} from "test/helpers/ZkProtocolUpgradeGovernanceTest.sol";
import {
  ZkProtocolUpgradeGovernanceEraMainnetDeployed
} from "test/helpers/ZkProtocolUpgradeGovernanceEraMainnetDeployed.sol";
import {
  ZkProtocolUpgradeGovernanceEraMainnetScript
} from "test/helpers/ZkProtocolUpgradeGovernanceEraMainnetScript.sol";

// EraVM's system contract that stores each deployed contract's code hash.
interface IAccountCodeStorage {
  function getRawCodeHash(address _address) external view returns (bytes32);
}

/// @notice Checks the system the smoke tests start from: the council governance and the Supermajority Governor deployed
/// on EraVM and wired together, and the Protocol Timelock roles moved from `ZkProtocolGovernor` to the Veto Governor.
abstract contract ZkProtocolUpgradeGovernanceSetupTest is ZkProtocolUpgradeGovernanceTest {
  IAccountCodeStorage constant ACCOUNT_CODE_STORAGE = IAccountCodeStorage(0x0000000000000000000000000000000000008002);

  function test_VetoGovernorHoldsTheProtocolTimelockRolesZkProtocolGovernorGaveUp() public view {
    assertTrue(protocolTimelock.hasRole(PROPOSER_ROLE, address(vetoGovernor)));
    assertTrue(protocolTimelock.hasRole(EXECUTOR_ROLE, address(vetoGovernor)));
    assertTrue(protocolTimelock.hasRole(CANCELLER_ROLE, address(vetoGovernor)));
    assertFalse(protocolTimelock.hasRole(PROPOSER_ROLE, address(protocolGovernor)));
    assertFalse(protocolTimelock.hasRole(EXECUTOR_ROLE, address(protocolGovernor)));
    assertFalse(protocolTimelock.hasRole(CANCELLER_ROLE, address(protocolGovernor)));
  }

  // `setUp` deploys these two contracts without a `new` the toolchain resolves: `_registerMainProjectContract` pairs
  // the main project's EVM init code with its `zkout` bytecode, and `deployCode` relies on foundry-zksync turning its
  // CREATE into an EraVM deployment. No other check reads which code ended up at the two addresses:
  // `SupermajorityGovernorChecks` and `_requireProductionWiring` only call getters, which the EVM build or a stand-in
  // such as `FakeSupermajorityGovernor` answers the same way. This test is not circular: the expected hash comes from
  // the artifact and the actual one from `AccountCodeStorage`, whose entry for an address is written when a deployment
  // to it runs in EraVM. Registering the hash writes to neither address: the bytecode copy goes to a scratch account
  // and the marker to `KnownCodesStorage`. zksolc records no sources, so the test cannot show `zkout` matches them.
  function test_SupermajorityGovernorAndOverrideTimelockRunTheEraVmBytecodeInTheMainProjectsArtifacts() public view {
    assertEq(
      ACCOUNT_CODE_STORAGE.getRawCodeHash(address(supermajorityGovernor)),
      _mainProjectEraVmBytecodeHash(SUPERMAJORITY_GOVERNOR_ARTIFACT)
    );
    assertEq(
      ACCOUNT_CODE_STORAGE.getRawCodeHash(address(overrideTimelock)),
      _mainProjectEraVmBytecodeHash(OVERRIDE_TIMELOCK_ARTIFACT)
    );
  }

  function test_CouncilContractsRunTheEraVmBytecodeInThisProjectsArtifacts() public view {
    assertEq(
      ACCOUNT_CODE_STORAGE.getRawCodeHash(address(councilToken)), _councilEraVmBytecodeHash(COUNCIL_TOKEN_ARTIFACT)
    );
    assertEq(
      ACCOUNT_CODE_STORAGE.getRawCodeHash(address(councilGovernor)),
      _councilEraVmBytecodeHash(COUNCIL_GOVERNOR_ARTIFACT)
    );
    assertEq(
      ACCOUNT_CODE_STORAGE.getRawCodeHash(address(vetoGovernor)), _councilEraVmBytecodeHash(VETO_GOVERNOR_ARTIFACT)
    );
  }

  function test_SupermajorityGovernorIsTheOnlyProposerOnTheOverrideTimelockThatHoldsTheVetoOverrideRole() public view {
    assertEq(vetoGovernor.vetoOverrideRole(), address(overrideTimelock));
    assertTrue(overrideTimelock.hasRole(PROPOSER_ROLE, address(supermajorityGovernor)));
    assertTrue(overrideTimelock.hasRole(CANCELLER_ROLE, address(supermajorityGovernor)));
    assertFalse(overrideTimelock.hasRole(PROPOSER_ROLE, _deployer()));
    // The zero address would open the role to every account.
    assertFalse(overrideTimelock.hasRole(PROPOSER_ROLE, address(0)));
    assertFalse(overrideTimelock.hasRole(TIMELOCK_ADMIN_ROLE, _deployer()));
  }

  function test_SupermajorityGovernorIsTheOnlyExecutorOnTheOverrideTimelock() public view {
    assertTrue(overrideTimelock.hasRole(EXECUTOR_ROLE, address(supermajorityGovernor)));
    assertFalse(overrideTimelock.hasRole(EXECUTOR_ROLE, _deployer()));
    // The zero address would open the role to every account.
    assertFalse(overrideTimelock.hasRole(EXECUTOR_ROLE, address(0)));
  }

  function test_CouncilProposalPassedWithTheSharedStepsCallsTheTargetFromTheProtocolTimelock() public {
    Proposal memory _proposal = _protocolUpgradeProposal();

    uint256 _proposalId = _passCouncilProposal(_proposal);
    _warpPastVetoDeadline(_proposalId);
    _queueOnProtocolTimelock(_proposal);
    _executeThroughCouncil(_proposal);

    _assertUpgradeExecutedByProtocolTimelock(_proposal);
    _assertStates(_proposalId, IGovernor.ProposalState.Executed, IGovernor.ProposalState.Executed);
  }

  function test_MigrateProtocolTimelockRolesValidatesWithoutReProposingWhenRolesAreAlreadyMigrated() public {
    DeploymentParams memory _params = _deploymentParams();
    ZkProtocolUpgradeGovernanceChecks.Deployment memory _deployment = ZkProtocolUpgradeGovernanceChecks.Deployment({
      councilToken: councilToken,
      councilGovernor: councilGovernor,
      vetoGovernor: vetoGovernor,
      supermajorityGovernor: address(supermajorityGovernor),
      overrideTimelock: overrideTimelock
    });

    IGovernor _migratedProtocolGovernor = _migrateProtocolTimelockRoles(_params, _deployment, _deployer());

    assertEq(address(_migratedProtocolGovernor), address(protocolGovernor));
    assertTrue(protocolTimelock.hasRole(PROPOSER_ROLE, address(vetoGovernor)));
    assertTrue(protocolTimelock.hasRole(EXECUTOR_ROLE, address(vetoGovernor)));
    assertTrue(protocolTimelock.hasRole(CANCELLER_ROLE, address(vetoGovernor)));
  }
}

contract ZkProtocolUpgradeGovernanceSetupEraMainnetScript is
  ZkProtocolUpgradeGovernanceSetupTest,
  ZkProtocolUpgradeGovernanceEraMainnetScript
{}

contract ZkProtocolUpgradeGovernanceSetupEraMainnetDeployed is
  ZkProtocolUpgradeGovernanceSetupTest,
  ZkProtocolUpgradeGovernanceEraMainnetDeployed
{}
