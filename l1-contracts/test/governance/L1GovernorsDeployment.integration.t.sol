// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {GovernorVotes} from "openzeppelin-contracts-v4/governance/extensions/GovernorVotes.sol";
import {GovernorTimelockControl} from "openzeppelin-contracts-v4/governance/extensions/GovernorTimelockControl.sol";
import {GovernorPreventLateQuorum} from "openzeppelin-contracts-v4/governance/extensions/GovernorPreventLateQuorum.sol";
import {TimelockController} from "openzeppelin-contracts-v4/governance/TimelockController.sol";
import {DeployL1Governors} from "../../scripts/governance/DeployL1Governors.s.sol";
import {expectedGovernorParams} from "./helpers/L1GovernorsSimulationParams.sol";
import {L1GovernorsTest} from "./helpers/L1GovernorsTest.sol";
import {L1GovernorsLocal} from "./helpers/L1GovernorsLocal.sol";
import {L1GovernorsMainnetScript} from "./helpers/L1GovernorsMainnetScript.sol";
import {L1GovernorsSepoliaScript} from "./helpers/L1GovernorsSepoliaScript.sol";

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

abstract contract L1GovernorsDeploymentTest is L1GovernorsTest {
  DeployL1Governors.DeploymentParams internal params;

  function test_DeploysTokenGovernorWithEraSettings() public view {
    _assertGovernor(address(system.tokenGovernor), system.tokenTimelock, params.tokenGovernor);
    assertEq(system.tokenGovernor.VETO_GUARDIAN(), params.tokenVetoGuardian);
    assertEq(system.tokenGovernor.PROPOSE_GUARDIAN(), params.tokenProposeGuardian);
    assertEq(system.tokenGovernor.isProposeGuarded(), params.isTokenProposeGuarded);
  }

  function test_DeploysGovOpsGovernorWithEraSettings() public view {
    _assertGovernor(address(system.govOpsGovernor), system.govOpsTimelock, params.govOpsGovernor);
    assertEq(system.govOpsGovernor.VETO_GUARDIAN(), params.govOpsVetoGuardian);
  }

  function test_DeploysSupermajorityGovernorWithEraSettings() public view {
    _assertGovernor(address(system.supermajorityGovernor), system.overrideTimelock, params.supermajorityGovernor);
  }

  function test_AssignsEachGovernorItsOwnSelfAdministeredTimelock() public view {
    assertNotEq(address(system.tokenTimelock), address(system.govOpsTimelock));
    assertNotEq(address(system.tokenTimelock), address(system.overrideTimelock));
    assertNotEq(address(system.govOpsTimelock), address(system.overrideTimelock));

    _assertTimelock(system.tokenTimelock, address(system.tokenGovernor), address(system.tokenGovernor));
    _assertTimelock(system.govOpsTimelock, address(system.govOpsGovernor), address(system.govOpsGovernor));
    _assertTimelock(system.overrideTimelock, address(system.supermajorityGovernor), address(0));
  }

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
    address _deployer = system.deployer;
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

  function _setUpSuite() internal override {
    params = expectedGovernorParams(system.token, vm);
  }
}

contract L1GovernorsDeploymentMainnetSimulation is L1GovernorsDeploymentTest, L1GovernorsMainnetScript {}

contract L1GovernorsDeploymentSepoliaSimulation is L1GovernorsDeploymentTest, L1GovernorsSepoliaScript {}

contract L1GovernorsDeploymentLocal is L1GovernorsDeploymentTest, L1GovernorsLocal {
  function test_RevertIf_TheConfigurationTargetsAnotherChain() public {
    DeployL1Governors.DeploymentParams memory _params = params;
    _params.chainId = block.chainid + 1;
    DeployL1GovernorsValidationHarness _script = new DeployL1GovernorsValidationHarness(_params);

    vm.expectRevert("DeployL1Governors: wrong chain for the selected configuration");
    _script.run();
  }

  function test_RevertIf_TheTokenIsAnImplementationInsteadOfTheInitializedProxy() public {
    DeployL1Governors.DeploymentParams memory _params = params;
    _params.token = system.tokenImplementation;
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
