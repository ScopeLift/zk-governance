// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {GovernorVotes} from "openzeppelin-contracts-v4/governance/extensions/GovernorVotes.sol";
import {GovernorTimelockControl} from "openzeppelin-contracts-v4/governance/extensions/GovernorTimelockControl.sol";
import {GovernorPreventLateQuorum} from "openzeppelin-contracts-v4/governance/extensions/GovernorPreventLateQuorum.sol";
import {TimelockController} from "openzeppelin-contracts-v4/governance/TimelockController.sol";
import {L1ZkToken} from "../../src/governance/L1ZkToken.sol";
import {DeployL1Governors} from "../../scripts/governance/DeployL1Governors.s.sol";
import {expectedGovernorParams} from "./helpers/L1GovernorsSimulationParams.sol";
import {DeployL1ZkTokenLocalTestConfig} from "./helpers/DeployL1ZkTokenLocalTestConfig.sol";

contract DeployL1GovernorsSimulation is DeployL1Governors {
  L1ZkToken internal immutable L1_ZK_TOKEN;

  constructor(L1ZkToken _token) {
    L1_ZK_TOKEN = _token;
  }

  function run() public override {
    DeployL1Governors.run();
  }

  function _getDeploymentParams() internal view override returns (DeploymentParams memory) {
    return expectedGovernorParams(L1_ZK_TOKEN, vm);
  }

  function _log(string memory) internal pure override {}
}

contract DeployL1GovernorsValidationHarness is DeployL1Governors {
  DeploymentParams internal params;

  constructor(DeploymentParams memory _params) {
    params = _params;
  }

  function run() public override {
    DeployL1Governors.run();
  }

  function _getDeploymentParams() internal view override returns (DeploymentParams memory) {
    return params;
  }

  function _log(string memory) internal pure override {}
}

abstract contract L1GovernorsDeploymentTest is Test {
  DeployL1Governors internal deployment;
  DeployL1Governors.DeploymentParams internal params;
  L1ZkToken internal tokenImplementation;

  function setUp() public virtual {
    _selectFork();
    DeployL1ZkTokenLocalTestConfig _tokenDeployment =
      new DeployL1ZkTokenLocalTestConfig(block.chainid, makeAddr("token admin"), makeAddr("proxy owner"));
    _tokenDeployment.run();
    tokenImplementation = _tokenDeployment.implementation();
    params = expectedGovernorParams(_tokenDeployment.token(), vm);
    deployment = _createDeployment(_tokenDeployment.token());
    deployment.run();
  }

  function test_DeploysTokenGovernorWithEraSettings() public view {
    _assertGovernor(address(deployment.tokenGovernor()), deployment.tokenTimelock(), params.tokenGovernor);
    assertEq(deployment.tokenGovernor().VETO_GUARDIAN(), params.tokenVetoGuardian);
    assertEq(deployment.tokenGovernor().PROPOSE_GUARDIAN(), params.tokenProposeGuardian);
    assertEq(deployment.tokenGovernor().isProposeGuarded(), params.isTokenProposeGuarded);
  }

  function test_DeploysGovOpsGovernorWithEraSettings() public view {
    _assertGovernor(address(deployment.govOpsGovernor()), deployment.govOpsTimelock(), params.govOpsGovernor);
    assertEq(deployment.govOpsGovernor().VETO_GUARDIAN(), params.govOpsVetoGuardian);
  }

  function test_DeploysSupermajorityGovernorWithEraSettings() public view {
    _assertGovernor(
      address(deployment.supermajorityGovernor()), deployment.overrideTimelock(), params.supermajorityGovernor
    );
  }

  function test_AssignsEachGovernorItsOwnSelfAdministeredTimelock() public view {
    assertNotEq(address(deployment.tokenTimelock()), address(deployment.govOpsTimelock()));
    assertNotEq(address(deployment.tokenTimelock()), address(deployment.overrideTimelock()));
    assertNotEq(address(deployment.govOpsTimelock()), address(deployment.overrideTimelock()));

    _assertTimelock(
      deployment.tokenTimelock(), address(deployment.tokenGovernor()), address(deployment.tokenGovernor())
    );
    _assertTimelock(
      deployment.govOpsTimelock(), address(deployment.govOpsGovernor()), address(deployment.govOpsGovernor())
    );
    _assertTimelock(deployment.overrideTimelock(), address(deployment.supermajorityGovernor()), address(0));
  }

  function _selectFork() internal virtual {}

  function _createDeployment(L1ZkToken _token) internal virtual returns (DeployL1Governors);

  function _assertGovernor(
    address _governorAddress,
    TimelockController _timelock,
    DeployL1Governors.GovernorParams memory _settings
  ) internal view {
    GovernorVotes _governor = GovernorVotes(payable(_governorAddress));
    assertEq(address(_governor.token()), address(params.token));
    assertEq(_governor.clock(), params.token.clock());
    assertEq(_governor.CLOCK_MODE(), "mode=timestamp");
    assertEq(_governor.name(), _settings.name);
    assertEq(_governor.votingDelay(), _settings.votingDelay);
    assertEq(_governor.votingPeriod(), _settings.votingPeriod);
    assertEq(_governor.proposalThreshold(), _settings.proposalThreshold);
    assertEq(_governor.quorum(_governor.clock()), _settings.quorum);
    assertEq(GovernorPreventLateQuorum(payable(_governorAddress)).lateQuorumVoteExtension(), _settings.voteExtension);
    assertEq(GovernorTimelockControl(payable(_governorAddress)).timelock(), address(_timelock));
    assertEq(_timelock.getMinDelay(), _settings.timelockDelay);
  }

  function _assertTimelock(TimelockController _timelock, address _governor, address _executor) internal view {
    address _deployer = deployment.deployer();
    assertTrue(_timelock.hasRole(_timelock.TIMELOCK_ADMIN_ROLE(), address(_timelock)));
    assertTrue(_timelock.hasRole(_timelock.PROPOSER_ROLE(), _governor));
    assertTrue(_timelock.hasRole(_timelock.CANCELLER_ROLE(), _governor));
    assertTrue(_timelock.hasRole(_timelock.EXECUTOR_ROLE(), _executor));
    assertEq(_timelock.hasRole(_timelock.EXECUTOR_ROLE(), address(0)), _executor == address(0));
    assertFalse(_timelock.hasRole(_timelock.TIMELOCK_ADMIN_ROLE(), _deployer));
    assertFalse(_timelock.hasRole(_timelock.PROPOSER_ROLE(), _deployer));
    assertFalse(_timelock.hasRole(_timelock.CANCELLER_ROLE(), _deployer));
    assertFalse(_timelock.hasRole(_timelock.EXECUTOR_ROLE(), _deployer));
  }
}

contract L1GovernorsDeploymentLocal is L1GovernorsDeploymentTest {
  function _createDeployment(L1ZkToken _token) internal override returns (DeployL1Governors) {
    return new DeployL1GovernorsSimulation(_token);
  }

  function test_RevertIf_TheConfigurationTargetsAnotherChain() public {
    DeployL1Governors.DeploymentParams memory _params = params;
    _params.chainId = block.chainid + 1;
    DeployL1GovernorsValidationHarness _script = new DeployL1GovernorsValidationHarness(_params);

    vm.expectRevert("DeployL1Governors: wrong chain for the selected configuration");
    _script.run();
  }

  function test_RevertIf_TheTokenIsAnImplementationInsteadOfTheInitializedProxy() public {
    DeployL1Governors.DeploymentParams memory _params = params;
    _params.token = tokenImplementation;
    DeployL1GovernorsValidationHarness _script = new DeployL1GovernorsValidationHarness(_params);

    vm.expectRevert("DeployL1Governors: expected an initialized timestamp-based L1ZkToken proxy");
    _script.run();
  }

  function test_RevertIf_ARequiredGuardianIsMissing() public {
    DeployL1Governors.DeploymentParams memory _params = params;
    _params.tokenProposeGuardian = address(0);
    DeployL1GovernorsValidationHarness _script = new DeployL1GovernorsValidationHarness(_params);

    vm.expectRevert("DeployL1Governors: a guardian address is missing");
    _script.run();
  }

  function test_RevertIf_TheTokenGovernorQuorumIsZero() public {
    DeployL1Governors.DeploymentParams memory _params = params;
    _params.tokenGovernor.quorum = 0;
    DeployL1GovernorsValidationHarness _script = new DeployL1GovernorsValidationHarness(_params);

    vm.expectRevert("DeployL1Governors: a governor has a zero quorum");
    _script.run();
  }

  function test_RevertIf_TheGovOpsGovernorProposalThresholdIsZero() public {
    DeployL1Governors.DeploymentParams memory _params = params;
    _params.govOpsGovernor.proposalThreshold = 0;
    DeployL1GovernorsValidationHarness _script = new DeployL1GovernorsValidationHarness(_params);

    vm.expectRevert("DeployL1Governors: a governor has a zero proposal threshold");
    _script.run();
  }

  function test_RevertIf_TheSupermajorityTimelockDelayIsZero() public {
    DeployL1Governors.DeploymentParams memory _params = params;
    _params.supermajorityGovernor.timelockDelay = 0;
    DeployL1GovernorsValidationHarness _script = new DeployL1GovernorsValidationHarness(_params);

    vm.expectRevert("DeployL1Governors: a governor has a zero timelock delay");
    _script.run();
  }
}
