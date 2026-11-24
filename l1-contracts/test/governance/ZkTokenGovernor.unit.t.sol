// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {IGovernor} from "openzeppelin-contracts-v4/governance/IGovernor.sol";
import {IGovernorTimelock} from "openzeppelin-contracts-v4/governance/extensions/IGovernorTimelock.sol";
import {TimelockController} from "openzeppelin-contracts-v4/governance/TimelockController.sol";
import {IVotes} from "openzeppelin-contracts-v4/governance/utils/IVotes.sol";
import {DoubleEndedQueue} from "openzeppelin-contracts-v4/utils/structs/DoubleEndedQueue.sol";
import {GovernorGuardianVeto} from "../../src/governance/extensions/GovernorGuardianVeto.sol";
import {ZkTokenGovernor} from "../../src/governance/ZkTokenGovernor.sol";
import {FakeTokenTimelock} from "./fakes/FakeTokenTimelock.sol";
import {MockVotesToken} from "./mocks/MockVotesToken.sol";
import {EIP712Util} from "@l1-test-utils/EIP712Util.t.sol";

abstract contract ZkTokenGovernorTest is Test {
  string internal constant NAME = "ZkTokenGovernor";
  uint128 internal constant QUORUM = 630_000_000e18;
  uint256 internal constant PROPOSAL_THRESHOLD = 21_000_000e18;
  string internal constant DESCRIPTION = "Change the Token Governor proposal guard";

  ZkTokenGovernor internal governor;
  MockVotesToken internal token;
  FakeTokenTimelock internal timelock;
  address internal proposalGuardian = makeAddr("proposal guardian");
  address internal vetoGuardian = makeAddr("veto guardian");
  address[] internal targets;
  uint256[] internal values;
  bytes[] internal calldatas;

  function setUp() public virtual {
    vm.warp(block.timestamp + 1);
    token = new MockVotesToken();
    timelock = new FakeTokenTimelock();
    targets = new address[](1);
    values = new uint256[](1);
    calldatas = new bytes[](1);
    _deployGovernor(false);
  }

  function _deployGovernor(bool _guarded) internal {
    governor = new ZkTokenGovernor(
      ZkTokenGovernor.ConstructorParams({
        name: NAME,
        token: IVotes(address(token)),
        timelock: TimelockController(payable(address(timelock))),
        initialVotingDelay: 3 days,
        initialVotingPeriod: 7 days,
        initialProposalThreshold: PROPOSAL_THRESHOLD,
        initialQuorum: QUORUM,
        initialVoteExtension: 2 days,
        vetoGuardian: vetoGuardian,
        proposeGuardian: proposalGuardian,
        isProposeGuarded: _guarded
      })
    );
    targets[0] = address(governor);
    calldatas[0] = abi.encodeCall(governor.setIsProposeGuarded, (!_guarded));
  }

  function _proposeAs(address _proposer) internal returns (uint256) {
    vm.prank(_proposer);
    return governor.propose(targets, values, calldatas, DESCRIPTION);
  }

  function _passGuardChange() internal returns (uint256 _proposalId) {
    _proposalId = _proposeAs(proposalGuardian);
    uint256 _snapshot = governor.proposalSnapshot(_proposalId);
    token.__set_getPastVotes_votes(address(this), _snapshot, QUORUM);
    vm.warp(_snapshot + 1);
    governor.castVote(_proposalId, 1);
    vm.warp(governor.proposalDeadline(_proposalId) + 1);
  }

  function _queueGuardChange() internal {
    governor.queue(targets, values, calldatas, keccak256(bytes(DESCRIPTION)));
  }

  function _executeGuardChange() internal {
    vm.warp(block.timestamp + timelock.getMinDelay());
    governor.execute(targets, values, calldatas, keccak256(bytes(DESCRIPTION)));
  }
}

contract Constructor is ZkTokenGovernorTest {
  function test_SetsTheTokenGovernorName() public view {
    assertEq(governor.name(), NAME);
  }

  function test_SetsTheVotingToken() public view {
    assertEq(address(governor.token()), address(token));
  }

  function test_SetsTheTokenTimelock() public view {
    assertEq(governor.timelock(), address(timelock));
  }

  function test_SetsTheProposalGuardian() public view {
    assertEq(governor.PROPOSE_GUARDIAN(), proposalGuardian);
  }

  function test_SetsTheVetoGuardian() public view {
    assertEq(governor.VETO_GUARDIAN(), vetoGuardian);
  }

  function test_StartsWithOpenProposalsUnderTheEraConfiguration() public view {
    assertFalse(governor.isProposeGuarded());
  }

  function test_SetsTheThreeDayVotingDelay() public view {
    assertEq(governor.votingDelay(), 3 days);
  }

  function test_SetsTheSevenDayVotingPeriod() public view {
    assertEq(governor.votingPeriod(), 7 days);
  }

  function test_SetsTheForVoteQuorumToSixHundredThirtyMillionTokens() public view {
    assertEq(governor.quorum(governor.clock()), 630_000_000e18);
  }

  function test_SetsTheTwoDayLateQuorumExtension() public view {
    assertEq(governor.lateQuorumVoteExtension(), 2 days);
  }

  function test_UsesTheVotingTokensTimestampClock() public view {
    assertEq(governor.CLOCK_MODE(), "mode=timestamp");
  }
}

contract ProposalThreshold is ZkTokenGovernorTest {
  function testFuzz_ReturnsZeroForTheProposalGuardianInEitherGuardMode(bool _guarded) public {
    _deployGovernor(_guarded);
    vm.prank(proposalGuardian);
    assertEq(governor.proposalThreshold(), 0);
  }

  function test_ReturnsTheConfiguredThresholdForAnOrdinaryDelegateWhenProposalsAreOpen() public view {
    assertEq(governor.proposalThreshold(), 21_000_000e18);
  }

  function test_ReturnsTheMaximumThresholdForAnOrdinaryDelegateWhenProposalsAreGuarded() public {
    _deployGovernor(true);
    assertEq(governor.proposalThreshold(), type(uint224).max);
  }
}

contract Propose is ZkTokenGovernorTest {
  function testFuzz_AcceptsTheProposalGuardianWithoutVotingPowerInEitherGuardMode(bool _guarded) public {
    _deployGovernor(_guarded);
    assertEq(governor.proposalProposer(_proposeAs(proposalGuardian)), proposalGuardian);
  }

  function test_AcceptsAnOrdinaryDelegateAtTheExactOpenProposalThreshold() public {
    token.__set_getPastVotes_votes(address(this), block.timestamp - 1, PROPOSAL_THRESHOLD);
    assertEq(governor.proposalProposer(_proposeAs(address(this))), address(this));
  }

  function test_RevertIf_AnOrdinaryDelegateIsOneVoteUnitBelowTheOpenProposalThreshold() public {
    token.__set_getPastVotes_votes(address(this), block.timestamp - 1, PROPOSAL_THRESHOLD - 1);
    vm.expectRevert("Governor: proposer votes below proposal threshold");
    _proposeAs(address(this));
  }

  function testFuzz_RevertIf_TheVetoGuardianProposesWithoutVotesInEitherGuardMode(bool _guarded) public {
    _deployGovernor(_guarded);
    vm.expectRevert("Governor: proposer votes below proposal threshold");
    _proposeAs(vetoGuardian);
  }

  function testFuzz_RevertIf_AFundedDelegateProposesWhileGuarded(uint256 _votes) public {
    _deployGovernor(true);
    token.__set_getPastVotes_votes(
      address(this), block.timestamp - 1, _bound(_votes, PROPOSAL_THRESHOLD, 21_000_000_000e18)
    );
    vm.expectRevert("Governor: proposer votes below proposal threshold");
    _proposeAs(address(this));
  }
}

contract SetIsProposeGuarded is ZkTokenGovernorTest {
  function testFuzz_ChangesGuardingInEitherDirectionThroughAnApprovedProposal(bool _initialGuard) public {
    _deployGovernor(_initialGuard);
    _passGuardChange();
    _queueGuardChange();
    _executeGuardChange();
    assertEq(governor.isProposeGuarded(), !_initialGuard);
  }

  function testFuzz_EmitsTheOldAndNewGuardSettings(bool _initialGuard) public {
    _deployGovernor(_initialGuard);
    _passGuardChange();
    _queueGuardChange();
    vm.expectEmit(address(governor));
    emit ZkTokenGovernor.IsProposeGuardedToggled(_initialGuard, !_initialGuard);
    _executeGuardChange();
  }

  function testFuzz_RevertIf_AnAccountOtherThanTheTimelockChangesGuardingDirectly(address _caller) public {
    vm.assume(_caller != address(timelock));
    vm.expectRevert("Governor: onlyGovernance");
    vm.prank(_caller);
    governor.setIsProposeGuarded(true);
  }

  function test_RevertIf_TheTimelockChangesGuardingWithoutAnApprovedGovernorCall() public {
    vm.expectRevert(DoubleEndedQueue.Empty.selector);
    vm.prank(address(timelock));
    governor.setIsProposeGuarded(true);
  }
}

contract Execute is ZkTokenGovernorTest {
  function test_RevertIf_TheProposalWasNeverQueued() public {
    _passGuardChange();

    vm.expectRevert(FakeTokenTimelock.FakeTokenTimelock__OperationNotReady.selector);
    governor.execute(targets, values, calldatas, keccak256(bytes(DESCRIPTION)));
  }

  function test_RevertIf_TheTimelockDelayHasNotElapsed() public {
    _passGuardChange();
    _queueGuardChange();
    vm.warp(vm.getBlockTimestamp() + timelock.getMinDelay() - 1);

    vm.expectRevert(FakeTokenTimelock.FakeTokenTimelock__OperationNotReady.selector);
    governor.execute(targets, values, calldatas, keccak256(bytes(DESCRIPTION)));
  }
}

contract Cancel is ZkTokenGovernorTest {
  error Cancel__UnexpectedProposalState();

  function test_AllowsTheVetoGuardianToCancelAPendingProposal() public {
    uint256 _proposalId = _proposeAs(proposalGuardian);
    _cancelAs(vetoGuardian);
    assertEq(uint8(governor.state(_proposalId)), uint8(IGovernor.ProposalState.Canceled));
  }

  function testFuzz_AllowsTheVetoGuardianToCancelDuringActiveVoting(uint32 _elapsed) public {
    uint256 _proposalId = _proposeAs(proposalGuardian);
    vm.warp(governor.proposalSnapshot(_proposalId) + _bound(_elapsed, 1, 7 days));
    _cancelAs(vetoGuardian);
    assertEq(uint8(governor.state(_proposalId)), uint8(IGovernor.ProposalState.Canceled));
  }

  function test_RevertIf_TheProposalGuardianCancelsItsOwnPendingProposal() public {
    _proposeAs(proposalGuardian);
    vm.expectRevert(GovernorGuardianVeto.GovernorGuardianVeto_Unauthorized.selector);
    _cancelAs(proposalGuardian);
  }

  function testFuzz_RevertIf_AnotherAccountCancelsAnActiveProposal(address _caller) public {
    vm.assume(_caller != vetoGuardian);
    uint256 _proposalId = _proposeAs(proposalGuardian);
    vm.warp(governor.proposalSnapshot(_proposalId) + 1);
    vm.expectRevert(GovernorGuardianVeto.GovernorGuardianVeto_Unauthorized.selector);
    _cancelAs(_caller);
  }

  function test_RevertIf_TheVetoGuardianCancelsADefeatedProposal() public {
    uint256 _proposalId = _proposeAs(proposalGuardian);
    vm.warp(governor.proposalDeadline(_proposalId) + 1);
    _expectVetoRejected(_proposalId, IGovernor.ProposalState.Defeated);
  }

  function test_RevertIf_TheVetoGuardianCancelsASucceededProposal() public {
    uint256 _proposalId = _passGuardChange();
    _expectVetoRejected(_proposalId, IGovernor.ProposalState.Succeeded);
  }

  function test_RevertIf_TheVetoGuardianCancelsAQueuedProposal() public {
    uint256 _proposalId = _passGuardChange();
    _queueGuardChange();
    _expectVetoRejected(_proposalId, IGovernor.ProposalState.Queued);
  }

  function test_RevertIf_TheVetoGuardianCancelsAnExecutedProposal() public {
    uint256 _proposalId = _passGuardChange();
    _queueGuardChange();
    _executeGuardChange();
    _expectVetoRejected(_proposalId, IGovernor.ProposalState.Executed);
  }

  function test_RevertIf_TheVetoGuardianCancelsAnAlreadyCanceledProposal() public {
    uint256 _proposalId = _proposeAs(proposalGuardian);
    _cancelAs(vetoGuardian);
    _expectVetoRejected(_proposalId, IGovernor.ProposalState.Canceled);
  }

  function _cancelAs(address _caller) internal {
    vm.prank(_caller);
    governor.cancel(targets, values, calldatas, keccak256(bytes(DESCRIPTION)));
  }

  function _expectVetoRejected(uint256 _proposalId, IGovernor.ProposalState _expectedState) internal {
    if (governor.state(_proposalId) != _expectedState) {
      revert Cancel__UnexpectedProposalState();
    }
    vm.expectRevert(GovernorGuardianVeto.GovernorGuardianVeto_UncancelableProposalState.selector);
    _cancelAs(vetoGuardian);
  }
}

contract State is ZkTokenGovernorTest {
  function test_SucceedsAtExactForVoteQuorumWithOneMoreForThanAgainst() public {
    assertEq(uint8(_stateAfterFractionalVote(QUORUM - 1, QUORUM, 1)), uint8(IGovernor.ProposalState.Succeeded));
  }

  function test_DefeatsAFractionalBallotTiedAtQuorum() public {
    assertEq(uint8(_stateAfterFractionalVote(QUORUM, QUORUM, 0)), uint8(IGovernor.ProposalState.Defeated));
  }

  function testFuzz_DefeatsAProposalOneVoteUnitBelowQuorumRegardlessOfAbstentions(uint128 _abstain) public {
    _abstain = uint128(_bound(_abstain, 1, QUORUM));
    assertEq(uint8(_stateAfterFractionalVote(0, QUORUM - 1, _abstain)), uint8(IGovernor.ProposalState.Defeated));
  }

  function _stateAfterFractionalVote(uint128 _against, uint128 _for, uint128 _abstain)
    internal
    returns (IGovernor.ProposalState)
  {
    uint256 _proposalId = _proposeAs(proposalGuardian);
    uint256 _snapshot = governor.proposalSnapshot(_proposalId);
    token.__set_getPastVotes_votes(address(this), _snapshot, uint256(_against) + _for + _abstain);
    vm.warp(_snapshot + 1);
    governor.castVoteWithReasonAndParams(_proposalId, 1, "", abi.encodePacked(_against, _for, _abstain));
    vm.warp(governor.proposalDeadline(_proposalId) + 1);
    return governor.state(_proposalId);
  }
}

contract ProposalDeadline is ZkTokenGovernorTest {
  function testFuzz_ExtendsLateQuorumByTwoDaysFromTheDecidingVote(uint32 _secondsRemaining) public {
    uint256 _proposalId = _proposeAs(proposalGuardian);
    token.__set_getPastVotes_votes(address(this), governor.proposalSnapshot(_proposalId), QUORUM);
    uint256 _voteTime = governor.proposalDeadline(_proposalId) - _bound(_secondsRemaining, 0, 2 days - 1);
    vm.warp(_voteTime);
    governor.castVote(_proposalId, 1);
    assertEq(governor.proposalDeadline(_proposalId), _voteTime + 2 days);
  }
}

contract CastVoteWithReasonAndParamsBySig is ZkTokenGovernorTest, EIP712Util {
  function testFuzz_CreditsTheDelegatesSignedFractionalVote(uint88 _for) public {
    _for = uint88(_bound(_for, 1, type(uint88).max));
    (address _voter, uint256 _signer) = makeAddrAndKey("token delegate");
    uint256 _proposalId = _proposeAs(proposalGuardian);
    uint256 _snapshot = governor.proposalSnapshot(_proposalId);
    token.__set_getPastVotes_votes(_voter, _snapshot, uint256(_for) + 3);
    vm.warp(_snapshot + 1);
    bytes memory _params = abi.encodePacked(uint128(1), uint128(_for), uint128(2), uint128(0));
    bytes32 _ballot = keccak256(
      abi.encode(governor.EXTENDED_BALLOT_TYPEHASH(), _proposalId, uint8(1), keccak256(""), keccak256(_params))
    );
    (uint8 _v, bytes32 _r, bytes32 _s) =
      vm.sign(_signer, _buildDigest(_buildDomainHash(address(governor), NAME, "1"), _ballot));
    governor.castVoteWithReasonAndParamsBySig(_proposalId, 1, "", _params, _v, _r, _s);
    (uint256 _againstVotes, uint256 _forVotes, uint256 _abstainVotes) = governor.proposalVotes(_proposalId);
    assertEq(_againstVotes, 1);
    assertEq(_forVotes, _for);
    assertEq(_abstainVotes, 2);
  }
}

contract SupportsInterface is ZkTokenGovernorTest {
  function test_AdvertisesTheTimelockInterface() public view {
    assertTrue(governor.supportsInterface(type(IGovernorTimelock).interfaceId));
  }
}
