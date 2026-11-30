// SPDX-License-Identifier: MIT

// L1 unit suite carried forward from l1-contracts/council/test/ZkProtocolUpgradeCouncilGovernor.unit.t.sol at commit
// 65187babc2838596ae05486fa673856f59724c2f.

pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {IGovernor} from "@openzeppelin/contracts/governance/IGovernor.sol";
import {GovernorCountingSimple} from "@openzeppelin/contracts/governance/extensions/GovernorCountingSimple.sol";
import {BasicCouncilGovernor} from "council-governance/BasicCouncilGovernor.sol";
import {CouncilERC20} from "council-governance/CouncilERC20.sol";
import {FakeCouncilVetoGovernor} from "./fakes/FakeCouncilVetoGovernor.sol";
import {ZkProtocolUpgradeCouncilGovernor} from "../src/ZkProtocolUpgradeCouncilGovernor.sol";

abstract contract ZkProtocolUpgradeCouncilGovernorTest is Test {
  uint256 internal constant SEAT = 1e18;
  uint256 internal constant QUORUM_SEATS = 2;
  string internal constant NAME = "ZKsync Protocol Upgrade Council";
  string internal constant DESCRIPTION = "Sponsor a protocol upgrade";

  CouncilERC20 internal seats;
  FakeCouncilVetoGovernor internal veto;
  ZkProtocolUpgradeCouncilGovernor internal governor;
  address internal member = makeAddr("council member");
  address internal secondMember = makeAddr("second council member");
  address internal admin = makeAddr("governor admin");
  address[] internal targets;
  uint256[] internal values;
  bytes[] internal calldatas;

  function setUp() public virtual {
    seats = new CouncilERC20("ZKsync Protocol Upgrade Council Seat", "ZKPUC", address(this), SEAT);
    veto = new FakeCouncilVetoGovernor();
    governor = _deployGovernor(0, 0, QUORUM_SEATS);
    seats.mint(member, SEAT);
    seats.mint(secondMember, SEAT);
    vm.warp(block.timestamp + 1);
    targets.push(makeAddr("upgrade target"));
    values.push(1 ether);
    calldatas.push(abi.encodeWithSignature("upgrade(uint256)", 42));
  }

  function _deployGovernor(uint256 _quorumFraction, uint256 _superQuorumFraction, uint256 _quorumSeats)
    internal
    returns (ZkProtocolUpgradeCouncilGovernor)
  {
    return new ZkProtocolUpgradeCouncilGovernor(
      NAME,
      seats,
      IGovernor(address(veto)),
      admin,
      BasicCouncilGovernor.InitialCouncilParams({
        initialVotingDelay: 1 days,
        initialVotingPeriod: 3 days,
        initialProposalThreshold: SEAT,
        initialQuorumFraction: _quorumFraction,
        initialSuperQuorumFraction: _superQuorumFraction
      }),
      _quorumSeats
    );
  }

  function _addSeats(uint8 _extraSeats) internal {
    uint256 _count = _bound(_extraSeats, 1, 10);
    for (uint256 _i = 0; _i < _count; _i += 1) {
      seats.mint(makeAddr(vm.toString(_i)), SEAT);
    }
    vm.warp(block.timestamp + 1);
  }

  function _propose(address _proposer, string memory _description) internal returns (uint256) {
    vm.prank(_proposer);
    return governor.propose(targets, values, calldatas, _description);
  }

  function _openVoting(string memory _description) internal returns (uint256 _id) {
    _id = _propose(member, _description);
    vm.warp(governor.proposalSnapshot(_id) + 1);
  }

  function _vote(uint256 _id, address _voter, GovernorCountingSimple.VoteType _support) internal {
    vm.prank(_voter);
    governor.castVote(_id, uint8(_support));
  }

  function _sponsorAndQueue(string memory _description) internal returns (uint256 _id) {
    _id = _openVoting(_description);
    _vote(_id, member, GovernorCountingSimple.VoteType.For);
    _vote(_id, secondMember, GovernorCountingSimple.VoteType.For);
    governor.queue(targets, values, calldatas, keccak256(bytes(_description)));
  }
}

contract Constructor is ZkProtocolUpgradeCouncilGovernorTest {
  function test_SetsTheCouncilGovernorName() public view {
    assertEq(governor.name(), NAME);
  }

  function test_UsesTheCouncilSeatTokenForVotes() public view {
    assertEq(address(governor.token()), address(seats));
  }

  function test_UsesTheSeatTokensTimestampClock() public view {
    assertEq(governor.CLOCK_MODE(), "mode=timestamp");
  }

  function test_SetsTheVetoGovernor() public view {
    assertEq(address(governor.councilVetoGovernor()), address(veto));
  }

  function test_SetsTheGovernorAdmin() public view {
    assertEq(governor.owner(), admin);
  }

  function test_SetsTheOneDayVotingDelay() public view {
    assertEq(governor.votingDelay(), 1 days);
  }

  function test_SetsTheThreeDayVotingPeriod() public view {
    assertEq(governor.votingPeriod(), 3 days);
  }

  function test_SetsTheProposalThresholdToOneSeat() public view {
    assertEq(governor.proposalThreshold(), SEAT);
  }

  function testFuzz_SetsQuorumInUnitsOfTheSeatToken(uint256 _seatSize, uint256 _quorumSeats) public {
    _seatSize = _bound(_seatSize, 1, type(uint256).max);
    _quorumSeats = _bound(_quorumSeats, 1, type(uint256).max / _seatSize);
    seats = new CouncilERC20("Council Seat", "SEAT", address(this), _seatSize);
    assertEq(_deployGovernor(0, 0, _quorumSeats).QUORUM(), _seatSize * _quorumSeats);
  }

  function test_RevertIf_TheQuorumIsZeroSeats() public {
    vm.expectRevert(ZkProtocolUpgradeCouncilGovernor.ZkProtocolUpgradeCouncilGovernor__InvalidQuorumSeats.selector);
    _deployGovernor(0, 0, 0);
  }

  function testFuzz_RevertIf_TheQuorumFractionIsNonzero(uint32 _fraction) public {
    _fraction = uint32(_bound(_fraction, 1, 100));
    vm.expectRevert(ZkProtocolUpgradeCouncilGovernor.ZkProtocolUpgradeCouncilGovernor__QuorumFractionDisabled.selector);
    _deployGovernor(_fraction, 0, QUORUM_SEATS);
  }

  function testFuzz_RevertIf_TheSuperQuorumFractionIsNonzero(uint32 _fraction) public {
    _fraction = uint32(_bound(_fraction, 1, 100));
    vm.expectRevert(ZkProtocolUpgradeCouncilGovernor.ZkProtocolUpgradeCouncilGovernor__QuorumFractionDisabled.selector);
    _deployGovernor(0, _fraction, QUORUM_SEATS);
  }
}

contract Propose is ZkProtocolUpgradeCouncilGovernorTest {
  function test_AcceptsAMemberWithOneFullSeat() public {
    assertEq(governor.proposalProposer(_propose(member, DESCRIPTION)), member);
  }

  function test_RevertIf_AnAccountWithoutASeatProposes() public {
    address _outsider = makeAddr("nonmember");
    vm.expectRevert(abi.encodeWithSelector(IGovernor.GovernorInsufficientProposerVotes.selector, _outsider, 0, SEAT));
    _propose(_outsider, DESCRIPTION);
  }

  function testFuzz_RevertIf_AMemberWithAPartialSeatProposes(uint64 _votes) public {
    uint256 _partialSeat = _bound(_votes, 1, SEAT - 1);
    address _proposer = makeAddr("partial seat");
    seats.mint(_proposer, _partialSeat);
    vm.warp(block.timestamp + 1);
    vm.expectRevert(
      abi.encodeWithSelector(IGovernor.GovernorInsufficientProposerVotes.selector, _proposer, _partialSeat, SEAT)
    );
    _propose(_proposer, DESCRIPTION);
  }
}

contract CountingMode is ZkProtocolUpgradeCouncilGovernorTest {
  function test_AdvertisesForOnlyQuorum() public view {
    assertEq(governor.COUNTING_MODE(), "support=bravo&quorum=bravo");
  }
}

contract Quorum is ZkProtocolUpgradeCouncilGovernorTest {
  function testFuzz_StaysAtTwoSeatsAsMembershipGrows(uint8 _extraSeats) public {
    _addSeats(_extraSeats);
    assertEq(governor.quorum(governor.clock() - 1), 2 * SEAT);
  }
}

contract SuperQuorum is ZkProtocolUpgradeCouncilGovernorTest {
  function testFuzz_StaysAtTwoSeatsAsMembershipGrows(uint8 _extraSeats) public {
    _addSeats(_extraSeats);
    assertEq(governor.superQuorum(governor.clock() - 1), 2 * SEAT);
  }
}

contract State is ZkProtocolUpgradeCouncilGovernorTest {
  function test_TheSecondForSeatImmediatelySucceedsAfterAgainstAndAbstainVotes() public {
    address _against = makeAddr("first against");
    address _alsoAgainst = makeAddr("second against");
    address _abstain = makeAddr("abstain");
    seats.mint(_against, SEAT);
    seats.mint(_alsoAgainst, SEAT);
    seats.mint(_abstain, SEAT);
    uint256 _id = _openVoting(DESCRIPTION);
    _vote(_id, _against, GovernorCountingSimple.VoteType.Against);
    _vote(_id, _alsoAgainst, GovernorCountingSimple.VoteType.Against);
    _vote(_id, _abstain, GovernorCountingSimple.VoteType.Abstain);
    _vote(_id, member, GovernorCountingSimple.VoteType.For);
    assertEq(uint8(governor.state(_id)), uint8(IGovernor.ProposalState.Active));
    _vote(_id, secondMember, GovernorCountingSimple.VoteType.For);
    assertEq(uint8(governor.state(_id)), uint8(IGovernor.ProposalState.Succeeded));
  }

  function test_ExpiresDefeatedWithOnlyOneForSeat() public {
    uint256 _id = _openVoting(DESCRIPTION);
    _vote(_id, member, GovernorCountingSimple.VoteType.For);
    vm.warp(governor.proposalDeadline(_id) + 1);
    assertEq(uint8(governor.state(_id)), uint8(IGovernor.ProposalState.Defeated));
  }

  function testFuzz_PassesWhenPartialForVotesAddUpToTheSecondSeat(uint64 _votes) public {
    uint256 _share = _bound(_votes, 1, SEAT - 1);
    address _first = makeAddr("first partial seat");
    address _second = makeAddr("second partial seat");
    seats.mint(_first, _share);
    seats.mint(_second, SEAT - _share);
    uint256 _id = _openVoting(DESCRIPTION);
    _vote(_id, member, GovernorCountingSimple.VoteType.For);
    _vote(_id, _first, GovernorCountingSimple.VoteType.For);
    assertEq(uint8(governor.state(_id)), uint8(IGovernor.ProposalState.Active));
    _vote(_id, _second, GovernorCountingSimple.VoteType.For);
    assertEq(uint8(governor.state(_id)), uint8(IGovernor.ProposalState.Succeeded));
  }

  function test_ExpiresDefeatedWithAbstainAndAgainstSeatsButNoForSeat() public {
    address _abstainer = makeAddr("abstain");
    seats.mint(_abstainer, SEAT);
    uint256 _id = _openVoting(DESCRIPTION);
    _vote(_id, member, GovernorCountingSimple.VoteType.Against);
    _vote(_id, _abstainer, GovernorCountingSimple.VoteType.Abstain);
    vm.warp(governor.proposalDeadline(_id) + 1);
    assertEq(uint8(governor.state(_id)), uint8(IGovernor.ProposalState.Defeated));
  }

  function testFuzz_ExpiresDefeatedWhenForVotesFallShortOfTwoSeats(uint64 _votes) public {
    address _partialMember = makeAddr("partial seat");
    seats.mint(_partialMember, _bound(_votes, 1, SEAT - 1));
    uint256 _id = _openVoting(DESCRIPTION);
    _vote(_id, member, GovernorCountingSimple.VoteType.For);
    _vote(_id, _partialMember, GovernorCountingSimple.VoteType.For);
    vm.warp(governor.proposalDeadline(_id) + 1);
    assertEq(uint8(governor.state(_id)), uint8(IGovernor.ProposalState.Defeated));
  }

  function test_RemainsQueuedDuringAnExtendedVetoVote() public {
    uint256 _id = _sponsorAndQueue(DESCRIPTION);
    veto.setState(_id, IGovernor.ProposalState.Active);
    veto.setDeadline(_id, veto.PROPOSAL_DEADLINE() + 1 days);
    vm.warp(veto.PROPOSAL_DEADLINE() + 1);
    assertEq(uint8(governor.state(_id)), uint8(IGovernor.ProposalState.Queued));
  }

  function test_ReportsDefeatedAfterAVeto() public {
    uint256 _id = _sponsorAndQueue(DESCRIPTION);
    veto.setState(_id, IGovernor.ProposalState.Defeated);
    assertEq(uint8(governor.state(_id)), uint8(IGovernor.ProposalState.Defeated));
  }

  function test_ReturnsToQueuedAfterASuccessfulVetoOverride() public {
    uint256 _id = _sponsorAndQueue(DESCRIPTION);
    veto.setState(_id, IGovernor.ProposalState.Defeated);
    assertEq(uint8(governor.state(_id)), uint8(IGovernor.ProposalState.Defeated));
    veto.setState(_id, IGovernor.ProposalState.Succeeded);
    assertEq(uint8(governor.state(_id)), uint8(IGovernor.ProposalState.Queued));
  }
}

contract Queue is ZkProtocolUpgradeCouncilGovernorTest {
  function testFuzz_ForwardsTheOriginalActionsAndDescriptionUnderTheSameProposalId(
    address _target,
    uint96 _value,
    bytes memory _calldata,
    uint256 _salt
  ) public {
    targets.push(_target);
    values.push(_value);
    calldatas.push(_calldata);
    string memory _description = string.concat(DESCRIPTION, " ", vm.toString(_salt));
    uint256 _id = _sponsorAndQueue(_description);
    // The fake derives its ID independently from the entire batch and the full description it received.
    assertTrue(veto.isSubmitted(_id));
  }
}

contract ProposalEta is ZkProtocolUpgradeCouncilGovernorTest {
  function test_ReportsZeroBeforeForwarding() public {
    uint256 _id = _openVoting(DESCRIPTION);
    assertEq(governor.proposalEta(_id), 0);
  }

  function testFuzz_TracksAnExtendedVetoDeadline(uint32 _extension) public {
    uint256 _id = _sponsorAndQueue(DESCRIPTION);
    uint256 _extended = veto.PROPOSAL_DEADLINE() + _bound(_extension, 1, 30 days);
    veto.setState(_id, IGovernor.ProposalState.Active);
    veto.setDeadline(_id, _extended);
    assertEq(governor.proposalEta(_id), _extended);
  }

  function test_UsesTheVetoTimelockEtaOnceSet() public {
    uint256 _id = _sponsorAndQueue(DESCRIPTION);
    veto.setDeadline(_id, veto.PROPOSAL_DEADLINE() + 1 days);
    veto.setState(_id, IGovernor.ProposalState.Queued);
    uint256 _eta = veto.PROPOSAL_DEADLINE() + 3 days;
    veto.setEta(_id, _eta);
    assertEq(governor.proposalEta(_id), _eta);
  }
}
