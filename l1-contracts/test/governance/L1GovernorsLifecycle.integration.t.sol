// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IGovernor} from "openzeppelin-contracts-v4/governance/IGovernor.sol";
import {TimelockController} from "openzeppelin-contracts-v4/governance/TimelockController.sol";
import {GovernorSettings} from "openzeppelin-contracts-v4/governance/extensions/GovernorSettings.sol";
import {GovernorTimelockControl} from "openzeppelin-contracts-v4/governance/extensions/GovernorTimelockControl.sol";
import {IGovernorTimelock} from "openzeppelin-contracts-v4/governance/extensions/IGovernorTimelock.sol";
import {SafeCast} from "openzeppelin-contracts-v4/utils/math/SafeCast.sol";
import {GovernorGuardianVeto} from "../../src/governance/extensions/GovernorGuardianVeto.sol";
import {GovernorSettableFixedQuorum} from "../../src/governance/extensions/GovernorSettableFixedQuorum.sol";
import {ZkTokenGovernor} from "../../src/governance/ZkTokenGovernor.sol";
import {L1GovernorsTest} from "./helpers/L1GovernorsTest.sol";
import {L1GovernorsLocal} from "./helpers/L1GovernorsLocal.sol";
import {L1GovernorsMainnetScript} from "./helpers/L1GovernorsMainnetScript.sol";
import {L1GovernorsSepoliaScript} from "./helpers/L1GovernorsSepoliaScript.sol";

contract L1GovernorExecutionTarget {
  address public caller;
  uint256 public calls;

  function recordExecution() external {
    caller = msg.sender;
    calls += 1;
  }
}

/// @notice Runs each proposal against its Governor and the Timelock assigned by the deployment script.
abstract contract L1GovernorsLifecycleTest is L1GovernorsTest {
  GovernorTimelockControl internal governor;
  TimelockController internal timelock;
  L1GovernorExecutionTarget internal target;
  address internal voter = makeAddr("quorum voter");
  address internal outsider = makeAddr("outsider");
  uint256 internal quorumVotes;

  function test_PassedProposalExecutesOnceThroughItsTimelockAtTheEarliestAllowedTime() external {
    Proposal memory _proposal = _targetProposal();
    uint256 _id = _governorProposalId(governor, _proposal);
    bytes32 _operation = _operationId(timelock, _proposal);
    uint256 _snapshot = governor.clock() + governor.votingDelay();
    uint256 _deadline = _snapshot + governor.votingPeriod();

    _expectProposalCreated(_proposal, _id, _snapshot, _deadline);
    assertEq(_propose(governor, proposer, _proposal), _id);
    assertEq(governor.proposalProposer(_id), proposer);
    assertEq(governor.proposalSnapshot(_id), _snapshot);
    assertEq(governor.proposalDeadline(_id), _deadline);
    assertFalse(timelock.isOperation(_operation));

    // Voting starts the second after the snapshot and includes the deadline.
    vm.warp(_snapshot);
    _assertState(governor, _id, IGovernor.ProposalState.Pending);
    _warpToVoting(governor, _id);
    _assertState(governor, _id, IGovernor.ProposalState.Active);
    vm.expectEmit(address(governor));
    emit IGovernor.VoteCast(voter, _id, FOR, quorumVotes, "");
    assertEq(_castVote(governor, voter, _id, FOR), quorumVotes);
    assertTrue(governor.hasVoted(_id, voter));
    vm.warp(_deadline);
    _assertState(governor, _id, IGovernor.ProposalState.Active);
    vm.warp(_deadline + 1);
    _assertState(governor, _id, IGovernor.ProposalState.Succeeded);
    vm.expectRevert("TimelockController: operation is not ready");
    _execute(governor, _proposal);
    assertFalse(timelock.isOperation(_operation));

    // The Governor queues the exact batch under the proposal's description hash.
    uint256 _eta = governor.clock() + timelock.getMinDelay();
    _expectProposalQueued(_proposal, _id, _operation, _eta);
    assertEq(_queue(governor, _proposal), _id);
    _assertState(governor, _id, IGovernor.ProposalState.Queued);
    assertEq(governor.proposalEta(_id), _eta);
    assertEq(timelock.getTimestamp(_operation), _eta);
    assertTrue(timelock.isOperationPending(_operation));

    vm.warp(_eta - 1);
    assertFalse(timelock.isOperationReady(_operation));
    vm.expectRevert("TimelockController: operation is not ready");
    _execute(governor, _proposal);
    _assertState(governor, _id, IGovernor.ProposalState.Queued);
    assertTrue(timelock.isOperationPending(_operation));
    assertEq(target.calls(), 0);

    // Anyone may submit the approved proposal through the Governor.
    vm.warp(_eta);
    assertTrue(timelock.isOperationReady(_operation));
    vm.expectEmit(address(governor));
    emit IGovernor.ProposalExecuted(_id);
    _expectCallExecuted(_proposal, _operation);
    vm.prank(outsider);
    assertEq(_execute(governor, _proposal), _id);
    _assertExecutedOnce(_id, _operation);

    vm.expectRevert("Governor: proposal not successful");
    _execute(governor, _proposal);
    _assertExecutedOnce(_id, _operation);
  }

  function test_ProposerNeedsTheFullThresholdAtThePreviousTimestamp() external {
    Proposal memory _proposal = _targetProposal();
    uint256 _id = _governorProposalId(governor, _proposal);
    vm.prank(proposer);
    system.token.burn(1);
    vm.warp(governor.clock() + 1);

    // The replacement vote is not available until the next clock tick.
    _mintMigratedBalance(proposer, 1);
    assertEq(system.token.getPastVotes(proposer, governor.clock() - 1), governor.proposalThreshold() - 1);
    vm.expectRevert("Governor: proposer votes below proposal threshold");
    _propose(governor, proposer, _proposal);
    assertEq(governor.proposalSnapshot(_id), 0);
    assertFalse(timelock.isOperation(_operationId(timelock, _proposal)));

    vm.warp(governor.clock() + 1);
    assertEq(_propose(governor, proposer, _proposal), _id);
    _assertState(governor, _id, IGovernor.ProposalState.Pending);
  }

  function test_ProposalOneVoteUnitBelowQuorumNeverReachesTheTimelock() external {
    _assertProposalFallsShortOfQuorum(quorumVotes - 1);
  }

  function testFuzz_ProposalWithFewerForVotesThanQuorumNeverReachesTheTimelock(uint256 _forVotes) external {
    _assertProposalFallsShortOfQuorum(_bound(_forVotes, 1, quorumVotes - 1));
  }

  function test_ProposalWithOneMoreForVoteThanAgainstAtQuorumCanBeQueued() external {
    Proposal memory _proposal = _targetProposal();
    uint256 _id = _voteAtQuorumWithOpposition(_proposal, quorumVotes - 1);
    vm.warp(governor.proposalDeadline(_id) + 1);
    _assertState(governor, _id, IGovernor.ProposalState.Succeeded);
    _queue(governor, _proposal);
    _assertState(governor, _id, IGovernor.ProposalState.Queued);
    assertTrue(timelock.isOperationPending(_operationId(timelock, _proposal)));
  }

  function test_TieAtQuorumNeverReachesTheTimelock() external {
    Proposal memory _proposal = _targetProposal();
    uint256 _id = _voteAtQuorumWithOpposition(_proposal, quorumVotes);
    _assertDefeatedProposalCannotExecute(_proposal, _id);
  }

  function testFuzz_ProposalWithQuorumButNoMajorityNeverReachesTheTimelock(uint256 _againstVotes) external {
    _againstVotes = _bound(_againstVotes, quorumVotes, system.token.maxSupply() - system.token.totalSupply());
    Proposal memory _proposal = _targetProposal();
    uint256 _id = _voteAtQuorumWithOpposition(_proposal, _againstVotes);
    _assertDefeatedProposalCannotExecute(_proposal, _id);
  }

  function testFuzz_OnlyTheGovernorCanScheduleTheApprovedBatchOnItsTimelock(address _caller) external {
    _assumeExternalCaller(_caller);
    vm.assume(_caller != address(governor));
    Proposal memory _proposal = _targetProposal();
    uint256 _id = _passProposal(governor, voter, _proposal);
    bytes32 _operation = _operationId(timelock, _proposal);
    uint256 _delay = timelock.getMinDelay();

    _expectMissingTimelockRole(_caller, timelock.PROPOSER_ROLE());
    vm.prank(_caller);
    timelock.scheduleBatch(
      _proposal.targets, _proposal.values, _proposal.calldatas, bytes32(0), _descriptionHash(_proposal), _delay
    );
    assertFalse(timelock.isOperation(_operation));
    _assertState(governor, _id, IGovernor.ProposalState.Succeeded);

    _queue(governor, _proposal);
    assertTrue(timelock.isOperationPending(_operation));
    _assertState(governor, _id, IGovernor.ProposalState.Queued);
  }

  function test_ApprovedVotingDelayChangeAppliesToTheNextProposalOnlyAfterExecution() external {
    uint256 _oldDelay = governor.votingDelay();
    uint256 _newDelay = _oldDelay + 1 days;
    Proposal memory _proposal = _singleCallProposal(
      address(governor), abi.encodeCall(GovernorSettings.setVotingDelay, (_newDelay)), "Increase the voting delay"
    );

    vm.expectRevert("Governor: onlyGovernance");
    vm.prank(proposer);
    GovernorSettings(payable(address(governor))).setVotingDelay(_newDelay);

    uint256 _id = _passAndQueue(governor, timelock, voter, _proposal);
    uint256 _snapshot = governor.proposalSnapshot(_id);
    vm.warp(governor.proposalEta(_id));
    assertEq(governor.votingDelay(), _oldDelay);
    vm.expectEmit(address(governor));
    emit GovernorSettings.VotingDelaySet(_oldDelay, _newDelay);
    _execute(governor, _proposal);
    _assertExecuted(governor, timelock, _id, _operationId(timelock, _proposal));
    assertEq(governor.votingDelay(), _newDelay);
    assertEq(governor.proposalSnapshot(_id), _snapshot);

    uint256 _next = _propose(governor, proposer, _targetProposal());
    assertEq(governor.proposalSnapshot(_next), governor.clock() + _newDelay);
  }

  function _governorAndTimelock() internal view virtual returns (GovernorTimelockControl, TimelockController);

  function _assumeExternalCaller(address _caller) internal pure {
    assumeNotZeroAddress(_caller);
    assumeNotPrecompile(_caller);
    assumeNotForgeAddress(_caller);
  }

  function _targetProposal() internal view returns (Proposal memory) {
    return
      _singleCallProposal(address(target), abi.encodeCall(L1GovernorExecutionTarget.recordExecution, ()), "Call target");
  }

  function _assertExecutedOnce(uint256 _id, bytes32 _operation) internal view {
    _assertExecuted(governor, timelock, _id, _operation);
    assertEq(target.caller(), address(timelock));
    assertEq(target.calls(), 1);
  }

  function _setUpSuite() internal override {
    (governor, timelock) = _governorAndTimelock();
    target = new L1GovernorExecutionTarget();
    _authorizeBridgeMinting();
    quorumVotes = governor.quorum(governor.clock());
    _mintAndDelegateZk(proposer, governor.proposalThreshold());
    _mintAndDelegateZk(voter, quorumVotes);
    vm.warp(governor.clock() + 1);
  }

  function _assertProposalFallsShortOfQuorum(uint256 _forVotes) internal {
    Proposal memory _proposal = _targetProposal();
    uint256 _id = _propose(governor, proposer, _proposal);
    vm.prank(voter);
    system.token.burn(quorumVotes - _forVotes);
    _warpToVoting(governor, _id);
    assertEq(_castVote(governor, voter, _id, FOR), _forVotes);
    _assertDefeatedProposalCannotExecute(_proposal, _id);
  }

  function _voteAtQuorumWithOpposition(Proposal memory _proposal, uint256 _againstVotes)
    internal
    returns (uint256 _id)
  {
    address _opponent = makeAddr("opponent");
    _mintAndDelegateZk(_opponent, _againstVotes);
    _id = _propose(governor, proposer, _proposal);
    _warpToVoting(governor, _id);
    assertEq(_castVote(governor, voter, _id, FOR), quorumVotes);
    assertEq(_castVote(governor, _opponent, _id, AGAINST), _againstVotes);
  }

  function _assertDefeatedProposalCannotExecute(Proposal memory _proposal, uint256 _id) internal {
    vm.warp(governor.proposalDeadline(_id) + 1);
    _assertState(governor, _id, IGovernor.ProposalState.Defeated);
    _assertProposalCannotReachTimelock(_proposal);
  }

  function _assertProposalCannotReachTimelock(Proposal memory _proposal) internal {
    vm.expectRevert("Governor: proposal not successful");
    _queue(governor, _proposal);
    vm.expectRevert("Governor: proposal not successful");
    _execute(governor, _proposal);
    assertFalse(timelock.isOperation(_operationId(timelock, _proposal)));
    assertEq(target.calls(), 0);
  }

  function _expectProposalCreated(Proposal memory _proposal, uint256 _id, uint256 _snapshot, uint256 _deadline)
    internal
  {
    vm.expectEmit(address(governor));
    emit IGovernor.ProposalCreated(
      _id,
      proposer,
      _proposal.targets,
      _proposal.values,
      new string[](_proposal.targets.length),
      _proposal.calldatas,
      _snapshot,
      _deadline,
      _proposal.description
    );
  }

  function _expectProposalQueued(Proposal memory _proposal, uint256 _id, bytes32 _operation, uint256 _eta) internal {
    uint256 _delay = timelock.getMinDelay();
    vm.expectEmit(address(timelock));
    emit TimelockController.CallScheduled(
      _operation, 0, _proposal.targets[0], _proposal.values[0], _proposal.calldatas[0], bytes32(0), _delay
    );
    vm.expectEmit(address(timelock));
    emit TimelockController.CallSalt(_operation, _descriptionHash(_proposal));
    vm.expectEmit(address(governor));
    emit IGovernorTimelock.ProposalQueued(_id, _eta);
  }

  function _expectCallExecuted(Proposal memory _proposal, bytes32 _operation) internal {
    vm.expectEmit(address(timelock));
    emit TimelockController.CallExecuted(
      _operation, 0, _proposal.targets[0], _proposal.values[0], _proposal.calldatas[0]
    );
  }
}

/// @notice Token and GovOps share a guardian veto and restrict direct Timelock execution to the Governor.
abstract contract L1GovernorsLifecycleWithGuardianTest is L1GovernorsLifecycleTest {
  function test_OnlyTheVetoGuardianCanCancelAtTheProposalSnapshot() external {
    Proposal memory _proposal = _targetProposal();
    uint256 _id = _propose(governor, proposer, _proposal);
    vm.warp(governor.proposalSnapshot(_id));
    vm.expectRevert(GovernorGuardianVeto.GovernorGuardianVeto_Unauthorized.selector);
    _cancel(governor, proposer, _proposal);
    _assertState(governor, _id, IGovernor.ProposalState.Pending);
    _cancelAsGuardianAndCheckOutcome(_proposal, _id);
  }

  function testFuzz_OnlyTheVetoGuardianCanCancelDuringTheDelayOrVote(address _caller, uint256 _timestamp) external {
    _assumeExternalCaller(_caller);
    vm.assume(_caller != _vetoGuardian());
    Proposal memory _proposal = _targetProposal();
    uint256 _id = _propose(governor, proposer, _proposal);
    _timestamp = _bound(_timestamp, governor.clock(), governor.proposalDeadline(_id));
    vm.warp(_timestamp);
    vm.expectRevert(GovernorGuardianVeto.GovernorGuardianVeto_Unauthorized.selector);
    _cancel(governor, _caller, _proposal);
    _cancelAsGuardianAndCheckOutcome(_proposal, _id);
  }

  function test_VetoGuardianCanStopAProposalWithQuorumAtTheVotingDeadline() external {
    Proposal memory _proposal = _targetProposal();
    uint256 _id = _propose(governor, proposer, _proposal);
    _warpToVoting(governor, _id);
    assertEq(_castVote(governor, voter, _id, FOR), quorumVotes);
    vm.warp(governor.proposalDeadline(_id));
    _assertState(governor, _id, IGovernor.ProposalState.Active);
    _cancelAsGuardianAndCheckOutcome(_proposal, _id);
  }

  function test_VetoGuardianCannotCancelASuccessfulOrQueuedProposal() external {
    Proposal memory _proposal = _targetProposal();
    uint256 _id = _passProposal(governor, voter, _proposal);
    address _guardian = _vetoGuardian();
    vm.expectRevert(GovernorGuardianVeto.GovernorGuardianVeto_UncancelableProposalState.selector);
    _cancel(governor, _guardian, _proposal);
    _assertState(governor, _id, IGovernor.ProposalState.Succeeded);

    _queue(governor, _proposal);
    vm.expectRevert(GovernorGuardianVeto.GovernorGuardianVeto_UncancelableProposalState.selector);
    _cancel(governor, _guardian, _proposal);
    _assertState(governor, _id, IGovernor.ProposalState.Queued);
    assertTrue(timelock.isOperationPending(_operationId(timelock, _proposal)));
    vm.warp(governor.proposalEta(_id));
    _execute(governor, _proposal);
    _assertExecutedOnce(_id, _operationId(timelock, _proposal));
  }

  function testFuzz_ReadyBatchMustBeExecutedThroughTheGovernor(address _caller) external {
    _assumeExternalCaller(_caller);
    vm.assume(_caller != address(governor));
    Proposal memory _proposal = _targetProposal();
    uint256 _id = _passAndQueue(governor, timelock, voter, _proposal);
    bytes32 _operation = _operationId(timelock, _proposal);
    vm.warp(governor.proposalEta(_id));
    assertTrue(timelock.isOperationReady(_operation));

    _expectMissingTimelockRole(_caller, timelock.EXECUTOR_ROLE());
    _executeOnTimelock(timelock, _caller, _proposal);
    assertEq(target.calls(), 0);
    _assertState(governor, _id, IGovernor.ProposalState.Queued);

    vm.prank(_caller);
    _execute(governor, _proposal);
    _assertExecutedOnce(_id, _operation);
  }

  function _vetoGuardian() internal view returns (address) {
    return GovernorGuardianVeto(payable(address(governor))).VETO_GUARDIAN();
  }

  function _cancelAsGuardianAndCheckOutcome(Proposal memory _proposal, uint256 _id) internal {
    address _guardian = _vetoGuardian();
    vm.expectEmit(address(governor));
    emit IGovernor.ProposalCanceled(_id);
    _cancel(governor, _guardian, _proposal);
    _assertState(governor, _id, IGovernor.ProposalState.Canceled);
    _assertProposalCannotReachTimelock(_proposal);
  }
}

abstract contract L1GovernorsLifecycleTokenTest is L1GovernorsLifecycleWithGuardianTest {
  function test_OnlyTheProposalGuardianCanProposeAfterGovernanceEnablesTheGuard() external {
    Proposal memory _guard = _singleCallProposal(
      address(governor), abi.encodeCall(ZkTokenGovernor.setIsProposeGuarded, (true)), "Guard proposals"
    );
    uint256 _guardId = _passAndQueue(governor, timelock, voter, _guard);
    vm.warp(governor.proposalEta(_guardId));
    vm.expectEmit(address(governor));
    emit ZkTokenGovernor.IsProposeGuardedToggled(false, true);
    _execute(governor, _guard);
    assertTrue(system.tokenGovernor.isProposeGuarded());
    _assertExecuted(governor, timelock, _guardId, _operationId(timelock, _guard));

    // The original proposer still has its votes. Only the proposal guardian can submit the next proposal.
    Proposal memory _proposal = _targetProposal();
    vm.expectRevert("Governor: proposer votes below proposal threshold");
    _propose(governor, proposer, _proposal);
    address _guardian = system.tokenGovernor.PROPOSE_GUARDIAN();
    assertEq(system.token.getVotes(_guardian), 0);
    uint256 _id = _propose(governor, _guardian, _proposal);
    assertEq(governor.proposalProposer(_id), _guardian);
    _assertState(governor, _id, IGovernor.ProposalState.Pending);
  }

  function _governorAndTimelock() internal view override returns (GovernorTimelockControl, TimelockController) {
    return (system.tokenGovernor, system.tokenTimelock);
  }
}

abstract contract L1GovernorsLifecycleGovOpsTest is L1GovernorsLifecycleWithGuardianTest {
  function _governorAndTimelock() internal view override returns (GovernorTimelockControl, TimelockController) {
    return (system.govOpsGovernor, system.govOpsTimelock);
  }
}

abstract contract L1GovernorsLifecycleSupermajorityTest is L1GovernorsLifecycleTest {
  function test_ApprovedQuorumChangeStillRequiresExecutionThroughTheSupermajorityGovernor() external {
    uint224 _newQuorum = SafeCast.toUint224(quorumVotes + 1);
    Proposal memory _proposal = _singleCallProposal(
      address(governor), abi.encodeCall(GovernorSettableFixedQuorum.setQuorum, (_newQuorum)), "Raise quorum by one"
    );
    uint256 _id = _passAndQueue(governor, timelock, voter, _proposal);
    bytes32 _operation = _operationId(timelock, _proposal);
    vm.warp(governor.proposalEta(_id));

    // Only Governor.execute authorizes the call to its own setter, even when the Timelock is open.
    assertTrue(timelock.isOperationReady(_operation));
    vm.expectRevert("TimelockController: underlying transaction reverted");
    _executeOnTimelock(timelock, outsider, _proposal);
    assertTrue(timelock.isOperationReady(_operation));
    _assertState(governor, _id, IGovernor.ProposalState.Queued);
    assertEq(governor.quorum(governor.clock()), quorumVotes);

    vm.expectEmit(address(governor));
    emit GovernorSettableFixedQuorum.QuorumUpdated(quorumVotes, _newQuorum);
    _execute(governor, _proposal);
    _assertExecuted(governor, timelock, _id, _operation);
    assertEq(governor.quorum(governor.proposalSnapshot(_id)), quorumVotes);

    // The same FOR votes now fall one unit short.
    Proposal memory _next = _targetProposal();
    uint256 _nextId = _propose(governor, proposer, _next);
    _warpToVoting(governor, _nextId);
    assertEq(governor.quorum(governor.proposalSnapshot(_nextId)), _newQuorum);
    assertEq(_castVote(governor, voter, _nextId, FOR), quorumVotes);
    _assertDefeatedProposalCannotExecute(_next, _nextId);
  }

  function testFuzz_AnyoneCanExecuteAReadyOverrideTimelockBatchExactlyOnce(address _caller) external {
    _assumeExternalCaller(_caller);
    Proposal memory _proposal = _targetProposal();
    uint256 _id = _passAndQueue(governor, timelock, voter, _proposal);
    bytes32 _operation = _operationId(timelock, _proposal);
    uint256 _eta = governor.proposalEta(_id);
    vm.warp(_eta - 1);
    vm.expectRevert("TimelockController: operation is not ready");
    _executeOnTimelock(timelock, _caller, _proposal);
    assertEq(target.calls(), 0);
    _assertState(governor, _id, IGovernor.ProposalState.Queued);

    // The override Timelock grants the executor role to address(0).
    vm.warp(_eta);
    _expectCallExecuted(_proposal, _operation);
    _executeOnTimelock(timelock, _caller, _proposal);
    _assertExecutedOnce(_id, _operation);
    vm.expectRevert("TimelockController: operation is not ready");
    _executeOnTimelock(timelock, _caller, _proposal);
    vm.expectRevert("Governor: proposal not successful");
    _execute(governor, _proposal);
    _assertExecutedOnce(_id, _operation);
  }

  function test_ProposerCanWithdrawASupermajorityProposalAtTheSnapshot() external {
    Proposal memory _proposal = _targetProposal();
    uint256 _id = _propose(governor, proposer, _proposal);
    vm.warp(governor.proposalSnapshot(_id));
    _withdrawPendingProposal(_proposal, _id, outsider);
  }

  function testFuzz_OnlyTheProposerCanWithdrawDuringTheVotingDelay(address _caller, uint256 _timestamp) external {
    _assumeExternalCaller(_caller);
    vm.assume(_caller != proposer);
    Proposal memory _proposal = _targetProposal();
    uint256 _id = _propose(governor, proposer, _proposal);
    vm.warp(_bound(_timestamp, governor.clock(), governor.proposalSnapshot(_id)));
    _withdrawPendingProposal(_proposal, _id, _caller);
  }

  function test_ProposerCannotWithdrawOnceSupermajorityVotingOpens() external {
    Proposal memory _proposal = _targetProposal();
    uint256 _id = _propose(governor, proposer, _proposal);
    _warpToVoting(governor, _id);
    vm.expectRevert("Governor: too late to cancel");
    _cancel(governor, proposer, _proposal);
    _assertState(governor, _id, IGovernor.ProposalState.Active);
    assertEq(_castVote(governor, voter, _id, FOR), quorumVotes);
    vm.warp(governor.proposalDeadline(_id) + 1);
    _queue(governor, _proposal);
    assertTrue(timelock.isOperationPending(_operationId(timelock, _proposal)));
  }

  function _governorAndTimelock() internal view override returns (GovernorTimelockControl, TimelockController) {
    return (system.supermajorityGovernor, system.overrideTimelock);
  }

  function _withdrawPendingProposal(Proposal memory _proposal, uint256 _id, address _caller) internal {
    _assertState(governor, _id, IGovernor.ProposalState.Pending);
    vm.expectRevert("Governor: only proposer can cancel");
    _cancel(governor, _caller, _proposal);
    vm.expectEmit(address(governor));
    emit IGovernor.ProposalCanceled(_id);
    _cancel(governor, proposer, _proposal);
    _assertState(governor, _id, IGovernor.ProposalState.Canceled);
    _assertProposalCannotReachTimelock(_proposal);
  }
}

// Bound RPC lookups for fuzzed callers on the forks. Local suites keep the full governance fuzz run count.
contract L1GovernorsLifecycleTokenLocal is L1GovernorsLifecycleTokenTest, L1GovernorsLocal {}

/// forge-config: governance.fuzz.runs = 50
contract L1GovernorsLifecycleTokenMainnetScript is L1GovernorsLifecycleTokenTest, L1GovernorsMainnetScript {}

/// forge-config: governance.fuzz.runs = 50
contract L1GovernorsLifecycleTokenSepoliaScript is L1GovernorsLifecycleTokenTest, L1GovernorsSepoliaScript {}

contract L1GovernorsLifecycleGovOpsLocal is L1GovernorsLifecycleGovOpsTest, L1GovernorsLocal {}

/// forge-config: governance.fuzz.runs = 50
contract L1GovernorsLifecycleGovOpsMainnetScript is L1GovernorsLifecycleGovOpsTest, L1GovernorsMainnetScript {}

/// forge-config: governance.fuzz.runs = 50
contract L1GovernorsLifecycleGovOpsSepoliaScript is L1GovernorsLifecycleGovOpsTest, L1GovernorsSepoliaScript {}

contract L1GovernorsLifecycleSupermajorityLocal is L1GovernorsLifecycleSupermajorityTest, L1GovernorsLocal {}

/// forge-config: governance.fuzz.runs = 50
contract L1GovernorsLifecycleSupermajorityMainnetScript is
  L1GovernorsLifecycleSupermajorityTest,
  L1GovernorsMainnetScript
{}

/// forge-config: governance.fuzz.runs = 50
contract L1GovernorsLifecycleSupermajoritySepoliaScript is
  L1GovernorsLifecycleSupermajorityTest,
  L1GovernorsSepoliaScript
{}
