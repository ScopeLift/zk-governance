// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {GovernorSettings} from "openzeppelin-contracts-v4/governance/extensions/GovernorSettings.sol";
import {TransparentUpgradeableProxy} from "openzeppelin-contracts-v4/proxy/transparent/TransparentUpgradeableProxy.sol";
import {ZkTokenV1} from "../../src/governance/ZkTokenV1.sol";
import {ZkTokenV3} from "../../src/governance/ZkTokenV3.sol";
import {GovernorCountingFractional} from "../../src/governance/lib/GovernorCountingFractional.sol";
import {L1GovernorsTest} from "./helpers/L1GovernorsTest.sol";
import {L1GovernorsLocal} from "./helpers/L1GovernorsLocal.sol";
import {L1GovernorsMainnetScript} from "./helpers/L1GovernorsMainnetScript.sol";
import {L1GovernorsSepoliaScript} from "./helpers/L1GovernorsSepoliaScript.sol";

/// @notice Each Governor counts only the votes delegated on Ethereum at its own proposal snapshot.
abstract contract L1GovernorsVotingTest is L1GovernorsTest {
  uint128 private constant HOLDER_BALANCE = 1000e18;

  GovernorCountingFractional private governor;
  address private holder = makeAddr("holder");
  address private recipient = makeAddr("recipient");

  function test_MigratedHoldersNeedFreshL1DelegationEvenWithAnEraVotingHistory() external {
    address _eraDelegate = makeAddr("Era delegate");
    ZkTokenV3 _eraToken = _createEraVotingHistory(_eraDelegate);
    uint256 _eraTimestamp = _eraToken.clock();
    vm.warp(_eraTimestamp + 1);

    _mintMigratedBalance(holder, _eraToken.balanceOf(holder));
    assertEq(_eraToken.delegates(holder), _eraDelegate);
    assertEq(_eraToken.getPastVotes(_eraDelegate, _eraTimestamp), HOLDER_BALANCE);
    assertEq(system.token.balanceOf(holder), HOLDER_BALANCE);
    assertEq(system.token.delegates(holder), address(0));
    assertEq(system.token.numCheckpoints(holder), 0);
    assertEq(system.token.numCheckpoints(_eraDelegate), 0);
    assertEq(system.token.getPastVotes(_eraDelegate, _eraTimestamp), 0);

    // The holder delegates after voting opens. Neither account can vote on this proposal.
    uint256 _first = _proposeVotingDelayChange("Before L1 delegation");
    _warpToVoting(governor, _first);
    _delegate(holder, holder);
    _assertCannotVoteWithoutWeight(_first, holder);
    _assertCannotVoteWithoutWeight(_first, _eraDelegate);
    _assertTally(_first, 0, 0, 0);

    uint256 _next = _proposeVotingDelayChange("After L1 delegation");
    _warpToVoting(governor, _next);
    _castNominalVote(_next, holder, FOR, HOLDER_BALANCE);
    _assertCannotVoteWithoutWeight(_next, _eraDelegate);
    _assertTally(_next, 0, HOLDER_BALANCE, 0);
  }

  function test_RedelegationMovesVotingPowerWithoutChangingEarlierProposalSnapshots() external {
    _mintAndDelegateZk(holder, HOLDER_BALANCE);
    uint256 _initialTimestamp = system.token.clock();
    uint256 _first = _proposeVotingDelayChange("Delegated to recipient");

    // The recipient holds the votes at the snapshot, even though the holder takes them back as voting opens.
    vm.warp(_initialTimestamp + 1);
    _delegate(holder, recipient);
    uint256 _delegationTimestamp = system.token.clock();
    _warpToVoting(governor, _first);
    _delegate(holder, holder);

    assertEq(system.token.delegates(holder), holder);
    assertEq(system.token.getPastVotes(holder, _initialTimestamp), HOLDER_BALANCE);
    assertEq(system.token.checkpoints(recipient, 0).fromBlock, _delegationTimestamp);
    assertEq(system.token.checkpoints(recipient, 1).fromBlock, system.token.clock());
    assertEq(system.token.getVotes(recipient), 0);
    _assertCannotVoteWithoutWeight(_first, holder);
    _castNominalVote(_first, recipient, AGAINST, HOLDER_BALANCE);
    _assertTally(_first, HOLDER_BALANCE, 0, 0);

    uint256 _next = _proposeVotingDelayChange("Delegated back to holder");
    _warpToVoting(governor, _next);
    _castNominalVote(_next, holder, FOR, HOLDER_BALANCE);
    _assertCannotVoteWithoutWeight(_next, recipient);
    _assertTally(_next, 0, HOLDER_BALANCE, 0);
  }

  function test_TransferredTokensCountOnceAcrossBothDelegatesAtEachProposalSnapshot() external {
    _mintAndDelegateZk(holder, HOLDER_BALANCE);
    _delegate(recipient, recipient);
    uint256 _first = _proposeVotingDelayChange("First transfer");

    vm.warp(governor.clock() + 1);
    vm.prank(holder);
    system.token.transfer(recipient, 250e18);
    _warpToVoting(governor, _first);
    vm.prank(holder);
    system.token.transfer(recipient, 400e18);

    // Only the first transfer counts on the open proposal. Both count on the next one.
    _castOpposingVotesAndCheckTally(_first, 750e18, 250e18);
    uint256 _next = _proposeVotingDelayChange("Second transfer");
    _warpToVoting(governor, _next);
    _castOpposingVotesAndCheckTally(_next, 350e18, 650e18);
  }

  function test_GovernorsCountOnlyMintsAndBurnsRecordedByEachSnapshot() external {
    _mintAndDelegateZk(holder, HOLDER_BALANCE);
    _delegate(recipient, recipient);
    uint256 _first = _proposeVotingDelayChange("Before additional migration");

    vm.warp(governor.clock() + 1);
    _mintMigratedBalance(recipient, 300e18);
    vm.prank(holder);
    system.token.burn(100e18);
    _warpToVoting(governor, _first);

    _mintMigratedBalance(recipient, 200e18);
    vm.prank(holder);
    system.token.burn(400e18);
    _castOpposingVotesAndCheckTally(_first, 900e18, 300e18);

    uint256 _next = _proposeVotingDelayChange("After additional migration");
    _warpToVoting(governor, _next);
    _castOpposingVotesAndCheckTally(_next, 500e18, 500e18);
  }

  function test_NominalVotesSpendTheBalanceAtTheExactSnapshotTimestampOnlyOnce() external {
    _mintAndDelegateZk(holder, HOLDER_BALANCE);
    uint256 _proposalId = _proposeVotingDelayChange("Snapshot boundary");
    uint256 _snapshot = governor.proposalSnapshot(_proposalId);
    assertEq(_snapshot, governor.clock() + governor.votingDelay());

    // The extra token exists for just the snapshot timestamp.
    vm.warp(_snapshot);
    _mintMigratedBalance(holder, 1e18);
    _warpToVoting(governor, _proposalId);
    vm.prank(holder);
    system.token.burn(1e18);
    assertEq(system.token.getVotes(holder), HOLDER_BALANCE);
    _castNominalVote(_proposalId, holder, FOR, HOLDER_BALANCE + 1e18);

    vm.expectRevert("GovernorCountingFractional: all weight cast");
    _castVote(governor, holder, _proposalId, AGAINST);
    vm.expectRevert("GovernorCountingFractional: all weight cast");
    _castFractionalVote(holder, _proposalId, 0, 0, 1);
    _assertTally(_proposalId, 0, HOLDER_BALANCE + 1e18, 0);
  }

  function testFuzz_FractionalBallotsCannotSpendMoreThanTheDelegatesSnapshotWeight(
    uint128 _againstVotes,
    uint128 _forVotes
  ) external {
    _againstVotes = uint128(_bound(_againstVotes, 1, HOLDER_BALANCE - 2));
    _forVotes = uint128(_bound(_forVotes, 1, HOLDER_BALANCE - _againstVotes - 1));
    uint128 _abstainVotes = HOLDER_BALANCE - _againstVotes - _forVotes;

    _mintMigratedBalance(holder, HOLDER_BALANCE);
    _delegate(holder, recipient);
    uint256 _proposalId = _proposeVotingDelayChange("Split votes");
    _warpToVoting(governor, _proposalId);
    _mintMigratedBalance(holder, 100e18);
    assertEq(system.token.getVotes(recipient), HOLDER_BALANCE + 100e18);
    assertEq(governor.getVotes(recipient, governor.proposalSnapshot(_proposalId)), HOLDER_BALANCE);

    _castFractionalVote(recipient, _proposalId, _againstVotes, _forVotes, 0);
    _assertTally(_proposalId, _againstVotes, _forVotes, 0);
    assertEq(governor.voteWeightCast(_proposalId, recipient), _againstVotes + _forVotes);

    // Neither a nominal vote nor a single extra wei can draw on the later mint.
    vm.expectRevert("GovernorCountingFractional: vote would exceed weight");
    _castVote(governor, recipient, _proposalId, FOR);
    vm.expectRevert("GovernorCountingFractional: vote would exceed weight");
    _castFractionalVote(recipient, _proposalId, 0, 0, _abstainVotes + 1);
    _castFractionalVote(recipient, _proposalId, 0, 0, _abstainVotes);
    vm.expectRevert("GovernorCountingFractional: all weight cast");
    _castFractionalVote(recipient, _proposalId, 1, 0, 0);

    assertEq(governor.voteWeightCast(_proposalId, recipient), HOLDER_BALANCE);
    assertTrue(governor.hasVoted(_proposalId, recipient));
    _assertTally(_proposalId, _againstVotes, _forVotes, _abstainVotes);
  }

  function _votingGovernor() internal view virtual returns (GovernorCountingFractional);

  function _assertTally(uint256 _proposalId, uint256 _against, uint256 _for, uint256 _abstain) internal view {
    (uint256 _againstVotes, uint256 _forVotes, uint256 _abstainVotes) = governor.proposalVotes(_proposalId);
    assertEq(_againstVotes, _against);
    assertEq(_forVotes, _for);
    assertEq(_abstainVotes, _abstain);
  }

  function _setUpSuite() internal override {
    governor = _votingGovernor();
    _authorizeBridgeMinting();

    // The Governor reads the proposer's votes one second before the proposal.
    _mintAndDelegateZk(proposer, governor.proposalThreshold());
    vm.warp(governor.clock() + 1);
  }

  function _createEraVotingHistory(address _eraDelegate) internal returns (ZkTokenV3 _eraToken) {
    bytes memory _initializer = abi.encodeCall(ZkTokenV1.initialize, (address(this), holder, HOLDER_BALANCE));
    TransparentUpgradeableProxy _proxy =
      new TransparentUpgradeableProxy(address(new ZkTokenV3()), makeAddr("Era proxy admin"), _initializer);
    _eraToken = ZkTokenV3(address(_proxy));
    _eraToken.initializeV2();
    vm.prank(holder);
    _eraToken.delegate(_eraDelegate);
  }

  function _proposeVotingDelayChange(string memory _description) internal returns (uint256) {
    Proposal memory _proposal =
      _singleCallProposal(address(governor), abi.encodeCall(GovernorSettings.setVotingDelay, (2 days)), _description);
    return _propose(governor, proposer, _proposal);
  }

  function _assertCannotVoteWithoutWeight(uint256 _proposalId, address _voter) internal {
    uint256 _snapshot = governor.proposalSnapshot(_proposalId);
    assertEq(system.token.getPastVotes(_voter, _snapshot), 0);
    assertEq(governor.getVotes(_voter, _snapshot), 0);
    vm.expectRevert("GovernorCountingFractional: no weight");
    _castVote(governor, _voter, _proposalId, FOR);
    assertFalse(governor.hasVoted(_proposalId, _voter));
    assertEq(governor.voteWeightCast(_proposalId, _voter), 0);
  }

  function _castNominalVote(uint256 _proposalId, address _voter, uint8 _support, uint256 _weight) internal {
    uint256 _snapshot = governor.proposalSnapshot(_proposalId);
    assertEq(system.token.getPastVotes(_voter, _snapshot), _weight);
    assertEq(governor.getVotes(_voter, _snapshot), _weight);
    assertEq(_castVote(governor, _voter, _proposalId, _support), _weight);
    assertTrue(governor.hasVoted(_proposalId, _voter));
    assertEq(governor.voteWeightCast(_proposalId, _voter), _weight);
  }

  function _castOpposingVotesAndCheckTally(uint256 _proposalId, uint256 _forWeight, uint256 _againstWeight) internal {
    _castNominalVote(_proposalId, holder, FOR, _forWeight);
    _castNominalVote(_proposalId, recipient, AGAINST, _againstWeight);
    _assertTally(_proposalId, _againstWeight, _forWeight, 0);
  }

  function _castFractionalVote(address _voter, uint256 _proposalId, uint128 _against, uint128 _for, uint128 _abstain)
    internal
  {
    vm.prank(_voter);
    governor.castVoteWithReasonAndParams(_proposalId, FOR, "", abi.encodePacked(_against, _for, _abstain));
  }
}

abstract contract L1GovernorsVotingTokenTest is L1GovernorsVotingTest {
  function _votingGovernor() internal view override returns (GovernorCountingFractional) {
    return system.tokenGovernor;
  }
}

contract L1GovernorsVotingTokenLocal is L1GovernorsVotingTokenTest, L1GovernorsLocal {}

contract L1GovernorsVotingTokenMainnetScript is L1GovernorsVotingTokenTest, L1GovernorsMainnetScript {}

contract L1GovernorsVotingTokenSepoliaScript is L1GovernorsVotingTokenTest, L1GovernorsSepoliaScript {}

abstract contract L1GovernorsVotingGovOpsTest is L1GovernorsVotingTest {
  function _votingGovernor() internal view override returns (GovernorCountingFractional) {
    return system.govOpsGovernor;
  }
}

contract L1GovernorsVotingGovOpsLocal is L1GovernorsVotingGovOpsTest, L1GovernorsLocal {}

contract L1GovernorsVotingGovOpsMainnetScript is L1GovernorsVotingGovOpsTest, L1GovernorsMainnetScript {}

contract L1GovernorsVotingGovOpsSepoliaScript is L1GovernorsVotingGovOpsTest, L1GovernorsSepoliaScript {}

abstract contract L1GovernorsVotingSupermajorityTest is L1GovernorsVotingTest {
  function _votingGovernor() internal view override returns (GovernorCountingFractional) {
    return system.supermajorityGovernor;
  }
}

contract L1GovernorsVotingSupermajorityLocal is L1GovernorsVotingSupermajorityTest, L1GovernorsLocal {}

contract L1GovernorsVotingSupermajorityMainnetScript is L1GovernorsVotingSupermajorityTest, L1GovernorsMainnetScript {}

contract L1GovernorsVotingSupermajoritySepoliaScript is L1GovernorsVotingSupermajorityTest, L1GovernorsSepoliaScript {}
