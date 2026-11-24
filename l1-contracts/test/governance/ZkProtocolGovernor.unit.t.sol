// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {IGovernor} from "openzeppelin-contracts-v4/governance/IGovernor.sol";
import {IGovernorTimelock} from "openzeppelin-contracts-v4/governance/extensions/IGovernorTimelock.sol";
import {TimelockController} from "openzeppelin-contracts-v4/governance/TimelockController.sol";
import {IVotes} from "openzeppelin-contracts-v4/governance/utils/IVotes.sol";
import {EIP712Util} from "@l1-test-utils/EIP712Util.t.sol";
import {ZkProtocolGovernor} from "../../src/governance/ZkProtocolGovernor.sol";
import {MockVotesToken} from "./mocks/MockVotesToken.sol";

abstract contract ZkProtocolGovernorTest is Test {
  string internal constant NAME = "ZKsync Supermajority Governor";
  uint128 internal constant QUORUM = 1_260_000_000e18;
  uint256 internal constant PROPOSAL_THRESHOLD = 21_000_000e18;
  uint64 internal constant VOTE_EXTENSION = 3 days;
  string internal constant DESCRIPTION = "Update the supermajority quorum";

  ZkProtocolGovernor internal governor;
  address[] internal targets;
  uint256[] internal values;
  bytes[] internal calldatas;

  MockVotesToken internal token;

  function setUp() public virtual {
    token = new MockVotesToken();
    governor = new ZkProtocolGovernor(
      NAME,
      IVotes(address(token)),
      TimelockController(payable(makeAddr("override timelock"))),
      1 days,
      7 days,
      PROPOSAL_THRESHOLD,
      QUORUM,
      VOTE_EXTENSION
    );
    vm.warp(block.timestamp + 1);
    token.__set_getPastVotes_votes(address(this), block.timestamp - 1, PROPOSAL_THRESHOLD);
    token.__set_getPastVotes_votes(address(this), block.timestamp + governor.votingDelay(), 3 * QUORUM);
  }

  function _proposeQuorumChange() internal returns (uint256) {
    targets.push(address(governor));
    values.push(0);
    calldatas.push(abi.encodeCall(governor.setQuorum, (QUORUM + 1)));
    return governor.propose(targets, values, calldatas, DESCRIPTION);
  }

  function _castFractionalVote(uint256 _proposalId, uint128 _against, uint128 _for, uint128 _abstain) internal {
    governor.castVoteWithReasonAndParams(_proposalId, 1, "", abi.encodePacked(_against, _for, _abstain));
  }
}

// Copied from l2-contracts/test/ZkProtocolGovernor.t.sol at commit
// 5c666cfff9df834c351d49c48026b10632bc11e2.
contract Constructor is ZkProtocolGovernorTest {
  function testFuzz_StoresTheConstructorParameters(
    string memory _name,
    address _token,
    address payable _timelock,
    uint48 _votingDelay,
    uint32 _votingPeriod,
    uint256 _proposalThreshold,
    uint224 _initialQuorum,
    uint64 _voteExtension
  ) public {
    _votingPeriod = uint32(_bound(_votingPeriod, 1, type(uint32).max));
    ZkProtocolGovernor _governor = new ZkProtocolGovernor(
      _name,
      IVotes(_token),
      TimelockController(_timelock),
      _votingDelay,
      _votingPeriod,
      _proposalThreshold,
      _initialQuorum,
      _voteExtension
    );

    assertEq(_governor.name(), _name);
    assertEq(address(_governor.token()), _token);
    assertEq(address(_governor.timelock()), _timelock);
    assertEq(_governor.votingDelay(), _votingDelay);
    assertEq(_governor.votingPeriod(), _votingPeriod);
    assertEq(_governor.proposalThreshold(), _proposalThreshold);
    assertEq(_governor.quorum(block.timestamp), _initialQuorum);
    assertEq(_governor.lateQuorumVoteExtension(), _voteExtension);
  }
}

contract Clock is ZkProtocolGovernorTest {
  function testFuzz_UsesTheVotingTokensTimestamp(uint48 _timestamp) public {
    _timestamp = uint48(_bound(_timestamp, block.timestamp, type(uint48).max));
    vm.warp(_timestamp);
    assertEq(governor.clock(), _timestamp);
  }
}

contract Propose is ZkProtocolGovernorTest {
  function test_AcceptsAProposerAtTheExactThreshold() public {
    uint256 _proposalId = _proposeQuorumChange();
    assertEq(governor.proposalProposer(_proposalId), address(this));
  }

  function test_RevertIf_TheProposerIsOneVoteUnitBelowTheThreshold() public {
    token.__set_getPastVotes_votes(address(this), block.timestamp - 1, PROPOSAL_THRESHOLD - 1);
    vm.expectRevert("Governor: proposer votes below proposal threshold");
    _proposeQuorumChange();
  }
}

contract State is ZkProtocolGovernorTest {
  function test_RemainsPendingAtTheSnapshotTimestamp() public {
    uint256 _proposalId = _proposeQuorumChange();
    vm.warp(block.timestamp + 1 days);
    assertEq(uint8(governor.state(_proposalId)), uint8(IGovernor.ProposalState.Pending));
  }

  function test_OpensVotingOneSecondAfterTheSnapshot() public {
    uint256 _proposalId = _proposeQuorumChange();
    vm.warp(block.timestamp + 1 days + 1);
    assertEq(uint8(governor.state(_proposalId)), uint8(IGovernor.ProposalState.Active));
  }
}

contract SupportsInterface is ZkProtocolGovernorTest {
  function test_AdvertisesTheTimelockInterfaceToGovernanceClients() public view {
    assertTrue(governor.supportsInterface(type(IGovernorTimelock).interfaceId));
  }
}

contract Cancel is ZkProtocolGovernorTest {
  function test_AllowsTheProposerToWithdrawAPendingProposal() public {
    uint256 _proposalId = _proposeQuorumChange();
    governor.cancel(targets, values, calldatas, keccak256(bytes(DESCRIPTION)));
    assertEq(uint8(governor.state(_proposalId)), uint8(IGovernor.ProposalState.Canceled));
  }
}

contract CastVoteWithReasonAndParamsBySig is ZkProtocolGovernorTest, EIP712Util {
  function testFuzz_CreditsEachPartOfTheDelegatesSignedBallot(uint88 _against, uint88 _for, uint88 _abstain) public {
    _for = uint88(_bound(_for, 1, type(uint88).max));
    (address _voter, uint256 _signer) = makeAddrAndKey("fractional voter");
    uint256 _proposalId = _proposeQuorumChange();
    uint256 _snapshot = governor.proposalSnapshot(_proposalId);
    token.__set_getPastVotes_votes(_voter, _snapshot, uint256(_against) + _for + _abstain);
    vm.warp(_snapshot + 1);
    bytes memory _params = abi.encodePacked(uint128(_against), uint128(_for), uint128(_abstain), uint128(0));
    (uint8 _v, bytes32 _r, bytes32 _s) = _signFractionalVote(_proposalId, _params, _signer);
    governor.castVoteWithReasonAndParamsBySig(_proposalId, 1, "", _params, _v, _r, _s);

    (uint256 _againstVotes, uint256 _forVotes, uint256 _abstainVotes) = governor.proposalVotes(_proposalId);
    assertEq(_againstVotes, _against);
    assertEq(_forVotes, _for);
    assertEq(_abstainVotes, _abstain);
    assertEq(governor.fractionalVoteNonce(_voter), 1);
  }

  function testFuzz_RevertIf_TheSameFractionalBallotSignatureIsSubmittedTwice(uint88 _for) public {
    _for = uint88(_bound(_for, 1, type(uint88).max));
    (address _voter, uint256 _signer) = makeAddrAndKey("fractional voter");
    uint256 _proposalId = _proposeQuorumChange();
    uint256 _snapshot = governor.proposalSnapshot(_proposalId);
    // Leave enough unused voting weight for another ballot of the same size.
    token.__set_getPastVotes_votes(_voter, _snapshot, 2 * uint256(_for));
    vm.warp(_snapshot + 1);
    bytes memory _params = abi.encodePacked(uint128(0), uint128(_for), uint128(0), uint128(0));
    (uint8 _v, bytes32 _r, bytes32 _s) = _signFractionalVote(_proposalId, _params, _signer);
    governor.castVoteWithReasonAndParamsBySig(_proposalId, 1, "", _params, _v, _r, _s);

    vm.expectRevert("GovernorCountingFractional: signature has already been used");
    governor.castVoteWithReasonAndParamsBySig(_proposalId, 1, "", _params, _v, _r, _s);
  }

  function _signFractionalVote(uint256 _proposalId, bytes memory _params, uint256 _signer)
    internal
    returns (uint8, bytes32, bytes32)
  {
    bytes32 _ballot = keccak256(
      abi.encode(governor.EXTENDED_BALLOT_TYPEHASH(), _proposalId, uint8(1), keccak256(""), keccak256(_params))
    );
    bytes32 _digest = _buildDigest(_buildDomainHash(address(governor), NAME, "1"), _ballot);
    return vm.sign(_signer, _digest);
  }
}

contract ProposalDeadline is ZkProtocolGovernorTest {
  function test_KeepsTheSevenDayDeadlineWhenQuorumIsReachedEarly() public {
    uint256 _proposalId = _proposeQuorumChange();
    uint256 _snapshot = governor.proposalSnapshot(_proposalId);
    vm.warp(_snapshot + 1);
    governor.castVote(_proposalId, 1);
    assertEq(governor.proposalDeadline(_proposalId), _snapshot + 7 days);
  }

  function test_KeepsTheOriginalDeadlineOneVoteUnitBelowQuorum() public {
    uint256 _proposalId = _proposeQuorumChange();
    uint256 _deadline = governor.proposalDeadline(_proposalId);
    vm.warp(_deadline);
    _castFractionalVote(_proposalId, 0, QUORUM - 1, 1);
    assertEq(governor.proposalDeadline(_proposalId), _deadline);
  }

  function testFuzz_ExtendsTheDeadlineFromTheVoteThatFirstMeetsQuorum(uint32 _secondsRemaining) public {
    _secondsRemaining = uint32(_bound(_secondsRemaining, 0, VOTE_EXTENSION - 1));
    uint256 _proposalId = _proposeQuorumChange();
    uint256 _timeOfVote = governor.proposalDeadline(_proposalId) - _secondsRemaining;
    vm.warp(_timeOfVote);
    _castFractionalVote(_proposalId, 0, QUORUM, 0);
    assertEq(governor.proposalDeadline(_proposalId), _timeOfVote + VOTE_EXTENSION);
  }

  function testFuzz_KeepsTheExtendedDeadlineWhenAnotherVoteArrives(uint32 _secondsLater) public {
    _secondsLater = uint32(_bound(_secondsLater, 1, VOTE_EXTENSION));
    uint256 _proposalId = _proposeQuorumChange();
    uint256 _originalDeadline = governor.proposalDeadline(_proposalId);
    vm.warp(_originalDeadline);
    _castFractionalVote(_proposalId, 0, QUORUM, 0);
    vm.warp(_originalDeadline + _secondsLater);
    _castFractionalVote(_proposalId, 0, 1, 0);
    assertEq(governor.proposalDeadline(_proposalId), _originalDeadline + VOTE_EXTENSION);
  }
}

contract SetQuorum is ZkProtocolGovernorTest {
  function testFuzz_RevertIf_ADelegateChangesQuorumDirectly(uint224 _newQuorum) public {
    vm.expectRevert("Governor: onlyGovernance");
    governor.setQuorum(_newQuorum);
  }
}
