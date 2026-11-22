// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {IGovernor} from "openzeppelin-contracts-v4/governance/IGovernor.sol";
import {IGovernorTimelock} from "openzeppelin-contracts-v4/governance/extensions/IGovernorTimelock.sol";
import {TimelockController} from "openzeppelin-contracts-v4/governance/TimelockController.sol";
import {IVotes} from "openzeppelin-contracts-v4/governance/utils/IVotes.sol";
import {DoubleEndedQueue} from "openzeppelin-contracts-v4/utils/structs/DoubleEndedQueue.sol";
import {GovernorGuardianVeto} from "../../src/governance/extensions/GovernorGuardianVeto.sol";
import {GovernorSettableFixedQuorum} from "../../src/governance/extensions/GovernorSettableFixedQuorum.sol";
import {ZkGovOpsGovernor} from "../../src/governance/ZkGovOpsGovernor.sol";
import {FakeTokenTimelock} from "./fakes/FakeTokenTimelock.sol";
import {MockVotesToken} from "./mocks/MockVotesToken.sol";
import {EIP712Util} from "@l1-test-utils/EIP712Util.t.sol";

abstract contract ZkGovOpsGovernorTest is Test {
  string internal constant NAME = "ZkGovOpsGovernor";
  uint128 internal constant QUORUM = 630_000_000e18;
  uint256 internal constant PROPOSAL_THRESHOLD = 21_000_000e18;
  string internal constant DESCRIPTION = "Update the GovOps quorum";

  ZkGovOpsGovernor internal governor;
  MockVotesToken internal token;
  FakeTokenTimelock internal timelock;
  address internal vetoGuardian = makeAddr("veto guardian");
  address[] internal targets;
  uint256[] internal values;
  bytes[] internal calldatas;

  function setUp() public virtual {
    vm.warp(block.timestamp + 1);
    token = new MockVotesToken();
    timelock = new FakeTokenTimelock();
    governor = new ZkGovOpsGovernor(
      ZkGovOpsGovernor.ConstructorParams({
        name: NAME,
        token: IVotes(address(token)),
        timelock: TimelockController(payable(address(timelock))),
        initialVotingDelay: 3 days,
        initialVotingPeriod: 7 days,
        initialProposalThreshold: PROPOSAL_THRESHOLD,
        initialQuorum: QUORUM,
        initialVoteExtension: 2 days,
        vetoGuardian: vetoGuardian
      })
    );
    targets.push(address(governor));
    values.push(0);
    calldatas.push(abi.encodeCall(governor.setQuorum, (QUORUM + 1)));
    token.__set_getPastVotes_votes(address(this), block.timestamp - 1, PROPOSAL_THRESHOLD);
  }

  function _propose() internal returns (uint256) {
    return governor.propose(targets, values, calldatas, DESCRIPTION);
  }

  function _passProposal() internal returns (uint256 _proposalId) {
    _proposalId = _propose();
    uint256 _snapshot = governor.proposalSnapshot(_proposalId);
    token.__set_getPastVotes_votes(address(this), _snapshot, QUORUM);
    vm.warp(_snapshot + 1);
    governor.castVote(_proposalId, 1);
    vm.warp(governor.proposalDeadline(_proposalId) + 1);
  }

  function _queueProposal() internal {
    governor.queue(targets, values, calldatas, keccak256(bytes(DESCRIPTION)));
  }

  function _executeProposal() internal {
    vm.warp(block.timestamp + timelock.getMinDelay());
    governor.execute(targets, values, calldatas, keccak256(bytes(DESCRIPTION)));
  }
}

contract Constructor is ZkGovOpsGovernorTest {
  function test_SetsTheGovOpsGovernorName() public view {
    assertEq(governor.name(), NAME);
  }

  function test_SetsTheVotingToken() public view {
    assertEq(address(governor.token()), address(token));
  }

  function test_SetsTheGovOpsTimelock() public view {
    assertEq(governor.timelock(), address(timelock));
  }

  function test_SetsTheVetoGuardian() public view {
    assertEq(governor.VETO_GUARDIAN(), vetoGuardian);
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

contract ProposalThreshold is ZkGovOpsGovernorTest {
  function test_RequiresTwentyOneMillionDelegatedTokensToPropose() public view {
    assertEq(governor.proposalThreshold(), 21_000_000e18);
  }
}

contract Propose is ZkGovOpsGovernorTest {
  function test_AcceptsADelegateAtTheExactThreshold() public {
    assertEq(governor.proposalProposer(_propose()), address(this));
  }

  function test_RevertIf_ADelegateIsOneVoteUnitBelowTheThreshold() public {
    token.__set_getPastVotes_votes(address(this), block.timestamp - 1, PROPOSAL_THRESHOLD - 1);
    vm.expectRevert("Governor: proposer votes below proposal threshold");
    _propose();
  }

  function test_RevertIf_TheVetoGuardianProposesWithoutDelegatedVotes() public {
    vm.expectRevert("Governor: proposer votes below proposal threshold");
    vm.prank(vetoGuardian);
    _propose();
  }
}

contract SetQuorum is ZkGovOpsGovernorTest {
  function testFuzz_UpdatesTheFixedQuorumThroughAnApprovedProposal(uint224 _newQuorum) public {
    calldatas[0] = abi.encodeCall(governor.setQuorum, (_newQuorum));
    _passProposal();
    _queueProposal();
    _executeProposal();
    assertEq(governor.quorum(governor.clock()), _newQuorum);
  }

  function test_PreservesTheQuorumAtAnEarlierProposalSnapshot() public {
    uint256 _proposalId = _passProposal();
    _queueProposal();
    _executeProposal();
    assertEq(governor.quorum(governor.proposalSnapshot(_proposalId)), QUORUM);
  }

  function test_EmitsTheOldAndNewQuorumWhenGovernanceChangesIt() public {
    _passProposal();
    _queueProposal();
    vm.expectEmit(address(governor));
    emit GovernorSettableFixedQuorum.QuorumUpdated(QUORUM, QUORUM + 1);
    _executeProposal();
  }

  function testFuzz_RevertIf_AnAccountChangesQuorumDirectly(address _caller, uint224 _newQuorum) public {
    vm.assume(_caller != address(timelock));
    vm.expectRevert("Governor: onlyGovernance");
    vm.prank(_caller);
    governor.setQuorum(_newQuorum);
  }

  function test_RevertIf_TheTimelockChangesQuorumWithoutAnApprovedCall() public {
    vm.expectRevert(DoubleEndedQueue.Empty.selector);
    vm.prank(address(timelock));
    governor.setQuorum(QUORUM + 1);
  }
}

contract SetLateQuorumVoteExtension is ZkGovOpsGovernorTest {
  function testFuzz_ChangesTheExtensionThroughAnApprovedProposal(uint32 _newExtension) public {
    calldatas[0] = abi.encodeCall(governor.setLateQuorumVoteExtension, (_newExtension));
    _passProposal();
    _queueProposal();
    _executeProposal();
    assertEq(governor.lateQuorumVoteExtension(), _newExtension);
  }

  function test_RevertIf_TheVetoGuardianChangesTheExtensionDirectly() public {
    vm.expectRevert("Governor: onlyGovernance");
    vm.prank(vetoGuardian);
    governor.setLateQuorumVoteExtension(1 days);
  }
}

contract Cancel is ZkGovOpsGovernorTest {
  error Cancel__UnexpectedProposalState();

  function test_AllowsTheVetoGuardianToCancelAPendingProposal() public {
    uint256 _proposalId = _propose();
    _cancelAs(vetoGuardian);
    assertEq(uint8(governor.state(_proposalId)), uint8(IGovernor.ProposalState.Canceled));
  }

  function testFuzz_AllowsTheVetoGuardianToCancelDuringActiveVoting(uint32 _elapsed) public {
    uint256 _proposalId = _propose();
    vm.warp(governor.proposalSnapshot(_proposalId) + _bound(_elapsed, 1, 7 days));
    _cancelAs(vetoGuardian);
    assertEq(uint8(governor.state(_proposalId)), uint8(IGovernor.ProposalState.Canceled));
  }

  function test_RevertIf_TheProposerCancelsItsOwnPendingProposal() public {
    _propose();
    vm.expectRevert(GovernorGuardianVeto.GovernorGuardianVeto_Unauthorized.selector);
    _cancelAs(address(this));
  }

  function testFuzz_RevertIf_AnotherAccountCancelsAnActiveProposal(address _caller) public {
    vm.assume(_caller != vetoGuardian);
    uint256 _proposalId = _propose();
    vm.warp(governor.proposalSnapshot(_proposalId) + 1);
    vm.expectRevert(GovernorGuardianVeto.GovernorGuardianVeto_Unauthorized.selector);
    _cancelAs(_caller);
  }

  function test_RevertIf_TheVetoGuardianCancelsADefeatedProposal() public {
    uint256 _proposalId = _propose();
    vm.warp(governor.proposalDeadline(_proposalId) + 1);
    _expectVetoRejected(_proposalId, IGovernor.ProposalState.Defeated);
  }

  function test_RevertIf_TheVetoGuardianCancelsASucceededProposal() public {
    uint256 _proposalId = _passProposal();
    _expectVetoRejected(_proposalId, IGovernor.ProposalState.Succeeded);
  }

  function test_RevertIf_TheVetoGuardianCancelsAQueuedProposal() public {
    uint256 _proposalId = _passProposal();
    _queueProposal();
    _expectVetoRejected(_proposalId, IGovernor.ProposalState.Queued);
  }

  function test_RevertIf_TheVetoGuardianCancelsAnExecutedProposal() public {
    uint256 _proposalId = _passProposal();
    _queueProposal();
    _executeProposal();
    _expectVetoRejected(_proposalId, IGovernor.ProposalState.Executed);
  }

  function test_RevertIf_TheVetoGuardianCancelsAnAlreadyCanceledProposal() public {
    uint256 _proposalId = _propose();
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

contract State is ZkGovOpsGovernorTest {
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
    uint256 _proposalId = _propose();
    uint256 _snapshot = governor.proposalSnapshot(_proposalId);
    token.__set_getPastVotes_votes(address(this), _snapshot, uint256(_against) + _for + _abstain);
    vm.warp(_snapshot + 1);
    governor.castVoteWithReasonAndParams(_proposalId, 1, "", abi.encodePacked(_against, _for, _abstain));
    vm.warp(governor.proposalDeadline(_proposalId) + 1);
    return governor.state(_proposalId);
  }
}

contract ProposalDeadline is ZkGovOpsGovernorTest {
  function testFuzz_ExtendsLateQuorumByTwoDaysFromTheDecidingVote(uint32 _secondsRemaining) public {
    uint256 _proposalId = _propose();
    token.__set_getPastVotes_votes(address(this), governor.proposalSnapshot(_proposalId), QUORUM);
    uint256 _voteTime = governor.proposalDeadline(_proposalId) - _bound(_secondsRemaining, 0, 2 days - 1);
    vm.warp(_voteTime);
    governor.castVote(_proposalId, 1);
    assertEq(governor.proposalDeadline(_proposalId), _voteTime + 2 days);
  }

  function test_KeepsTheOriginalDeadlineWhenQuorumIsReachedEarly() public {
    uint256 _proposalId = _propose();
    uint256 _snapshot = governor.proposalSnapshot(_proposalId);
    uint256 _deadline = governor.proposalDeadline(_proposalId);
    token.__set_getPastVotes_votes(address(this), _snapshot, QUORUM);
    vm.warp(_snapshot + 1);
    governor.castVote(_proposalId, 1);
    assertEq(governor.proposalDeadline(_proposalId), _deadline);
  }

  function test_KeepsTheOriginalDeadlineWhenALateVoteFallsShortOfQuorum() public {
    uint256 _proposalId = _propose();
    uint256 _deadline = governor.proposalDeadline(_proposalId);
    token.__set_getPastVotes_votes(address(this), governor.proposalSnapshot(_proposalId), QUORUM - 1);
    vm.warp(_deadline);
    governor.castVote(_proposalId, 1);
    assertEq(governor.proposalDeadline(_proposalId), _deadline);
  }
}

contract CastVoteWithReasonAndParamsBySig is ZkGovOpsGovernorTest, EIP712Util {
  function testFuzz_CreditsTheDelegatesSignedFractionalVote(uint88 _for) public {
    _for = uint88(_bound(_for, 1, type(uint88).max));
    (address _voter, uint256 _signer) = makeAddrAndKey("GovOps delegate");
    uint256 _proposalId = _propose();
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

contract SupportsInterface is ZkGovOpsGovernorTest {
  function test_AdvertisesTheTimelockInterface() public view {
    assertTrue(governor.supportsInterface(type(IGovernorTimelock).interfaceId));
  }
}
