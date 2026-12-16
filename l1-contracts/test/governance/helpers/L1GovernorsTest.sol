// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {IGovernor} from "openzeppelin-contracts-v4/governance/IGovernor.sol";
import {TimelockController} from "openzeppelin-contracts-v4/governance/TimelockController.sol";
import {IGovernorTimelock} from "openzeppelin-contracts-v4/governance/extensions/IGovernorTimelock.sol";
import {Strings} from "openzeppelin-contracts-v4/utils/Strings.sol";
import {
  GovernorCompatibilityBravo
} from "openzeppelin-contracts-v4/governance/compatibility/GovernorCompatibilityBravo.sol";
import {L1ZkToken} from "../../../src/governance/L1ZkToken.sol";
import {ZkTokenGovernor} from "../../../src/governance/ZkTokenGovernor.sol";
import {ZkGovOpsGovernor} from "../../../src/governance/ZkGovOpsGovernor.sol";
import {ZkProtocolGovernor} from "../../../src/governance/ZkProtocolGovernor.sol";
import {DeployL1Governors} from "../../../scripts/governance/DeployL1Governors.s.sol";
import {DeployL1ZkToken} from "../../../scripts/governance/DeployL1ZkToken.s.sol";

/// @notice Shared setup and proposal steps for the three Ethereum Governors.
abstract contract L1GovernorsTest is Test {
  error L1GovernorsTest__UnexpectedProposalState(
    uint256 proposalId, IGovernor.ProposalState expected, IGovernor.ProposalState actual
  );
  error L1GovernorsTest__UnexpectedTimelockOperation(
    bytes32 operationId, uint256 expectedEta, uint256 governorEta, uint256 timelockEta
  );

  struct SystemUnderTest {
    L1ZkToken token;
    L1ZkToken tokenImplementation;
    address tokenAdmin;
    ZkTokenGovernor tokenGovernor;
    ZkGovOpsGovernor govOpsGovernor;
    ZkProtocolGovernor supermajorityGovernor;
    TimelockController tokenTimelock;
    TimelockController govOpsTimelock;
    TimelockController overrideTimelock;
    address deployer;
  }

  struct Proposal {
    address[] targets;
    uint256[] values;
    bytes[] calldatas;
    string description;
  }

  uint8 internal constant FOR = uint8(GovernorCompatibilityBravo.VoteType.For);
  uint8 internal constant AGAINST = uint8(GovernorCompatibilityBravo.VoteType.Against);

  SystemUnderTest internal system;
  address internal bridgedZk = makeAddr("bridged ZK proxy");
  address internal proposer = makeAddr("proposer");

  function setUp() public {
    _setUpNetwork();
    system = _fetchOrDeploySystem();
    _setUpSuite();
  }

  function _descriptionHash(Proposal memory _proposal) internal pure returns (bytes32) {
    return keccak256(bytes(_proposal.description));
  }

  function _governorProposalId(IGovernor _governor, Proposal memory _proposal) internal pure returns (uint256) {
    return _governor.hashProposal(_proposal.targets, _proposal.values, _proposal.calldatas, _descriptionHash(_proposal));
  }

  function _operationId(TimelockController _timelock, Proposal memory _proposal) internal pure returns (bytes32) {
    return _timelock.hashOperationBatch(
      _proposal.targets, _proposal.values, _proposal.calldatas, bytes32(0), _descriptionHash(_proposal)
    );
  }

  function _assertState(IGovernor _governor, uint256 _id, IGovernor.ProposalState _expected) internal view {
    assertEq(uint8(_governor.state(_id)), uint8(_expected), "Governor state");
  }

  function _assertExecuted(IGovernorTimelock _governor, TimelockController _timelock, uint256 _id, bytes32 _operation)
    internal
    view
  {
    _assertState(_governor, _id, IGovernor.ProposalState.Executed);
    assertEq(_governor.proposalEta(_id), 0, "Governor ETA");
    assertTrue(_timelock.isOperationDone(_operation), "Timelock operation done");
    assertFalse(_timelock.isOperationPending(_operation), "Timelock operation pending");
  }

  function _setUpNetwork() internal virtual;

  function _fetchOrDeploySystem() internal virtual returns (SystemUnderTest memory);

  function _setUpSuite() internal virtual;

  function _deployGovernors(DeployL1ZkToken _token, address _tokenAdmin, DeployL1Governors _governors)
    internal
    returns (SystemUnderTest memory)
  {
    _governors.run();
    return SystemUnderTest({
      token: _token.token(),
      tokenImplementation: _token.implementation(),
      tokenAdmin: _tokenAdmin,
      tokenGovernor: _governors.tokenGovernor(),
      govOpsGovernor: _governors.govOpsGovernor(),
      supermajorityGovernor: _governors.supermajorityGovernor(),
      tokenTimelock: _governors.tokenTimelock(),
      govOpsTimelock: _governors.govOpsTimelock(),
      overrideTimelock: _governors.overrideTimelock(),
      deployer: _governors.deployer()
    });
  }

  function _authorizeBridgeMinting() internal {
    bytes32 _minterRole = system.token.MINTER_ROLE();
    vm.prank(system.tokenAdmin);
    system.token.grantRole(_minterRole, bridgedZk);
  }

  // The bridged ZK proxy mints one L1 ZK for each legacy token burned during migration.
  function _mintMigratedBalance(address _holder, uint256 _amount) internal {
    vm.prank(bridgedZk);
    system.token.mint(_holder, _amount);
  }

  function _delegate(address _holder, address _delegatee) internal {
    vm.prank(_holder);
    system.token.delegate(_delegatee);
  }

  function _mintAndDelegateZk(address _holder, uint256 _amount) internal {
    _mintMigratedBalance(_holder, _amount);
    _delegate(_holder, _holder);
  }

  function _singleCallProposal(address _target, bytes memory _calldata, string memory _description)
    internal
    pure
    returns (Proposal memory _proposal)
  {
    _proposal.targets = new address[](1);
    _proposal.targets[0] = _target;
    _proposal.values = new uint256[](1);
    _proposal.calldatas = new bytes[](1);
    _proposal.calldatas[0] = _calldata;
    _proposal.description = _description;
  }

  function _propose(IGovernor _governor, address _proposer, Proposal memory _proposal) internal returns (uint256) {
    vm.prank(_proposer);
    return _governor.propose(_proposal.targets, _proposal.values, _proposal.calldatas, _proposal.description);
  }

  function _warpToVoting(IGovernor _governor, uint256 _proposalId) internal {
    vm.warp(_governor.proposalSnapshot(_proposalId) + 1);
  }

  function _castVote(IGovernor _governor, address _voter, uint256 _proposalId, uint8 _support)
    internal
    returns (uint256)
  {
    vm.prank(_voter);
    return _governor.castVote(_proposalId, _support);
  }

  /// @notice Passes a proposal with a single FOR vote and advances past its final voting deadline.
  function _passProposal(IGovernor _governor, address _voter, Proposal memory _proposal)
    internal
    returns (uint256 _id)
  {
    _id = _propose(_governor, proposer, _proposal);
    _revertIfUnexpectedProposalState(_governor, _id, IGovernor.ProposalState.Pending);
    _warpToVoting(_governor, _id);
    _revertIfUnexpectedProposalState(_governor, _id, IGovernor.ProposalState.Active);
    _castVote(_governor, _voter, _id, FOR);
    vm.warp(_governor.proposalDeadline(_id) + 1);
    _revertIfUnexpectedProposalState(_governor, _id, IGovernor.ProposalState.Succeeded);
  }

  function _queue(IGovernorTimelock _governor, Proposal memory _proposal) internal returns (uint256) {
    return _governor.queue(_proposal.targets, _proposal.values, _proposal.calldatas, _descriptionHash(_proposal));
  }

  /// @notice Leaves the approved batch pending on the expected Timelock with a matching Governor ETA.
  function _passAndQueue(
    IGovernorTimelock _governor,
    TimelockController _timelock,
    address _voter,
    Proposal memory _proposal
  ) internal returns (uint256 _id) {
    _id = _passProposal(_governor, _voter, _proposal);
    uint256 _expectedEta = _governor.clock() + _timelock.getMinDelay();
    _queue(_governor, _proposal);
    _revertIfUnexpectedProposalState(_governor, _id, IGovernor.ProposalState.Queued);
    _revertIfUnexpectedTimelockOperation(
      _timelock, _operationId(_timelock, _proposal), _expectedEta, _governor.proposalEta(_id)
    );
  }

  function _execute(IGovernor _governor, Proposal memory _proposal) internal returns (uint256) {
    return _governor.execute(_proposal.targets, _proposal.values, _proposal.calldatas, _descriptionHash(_proposal));
  }

  function _executeOnTimelock(TimelockController _timelock, address _caller, Proposal memory _proposal) internal {
    vm.prank(_caller);
    _timelock.executeBatch(
      _proposal.targets, _proposal.values, _proposal.calldatas, bytes32(0), _descriptionHash(_proposal)
    );
  }

  function _cancel(IGovernor _governor, address _caller, Proposal memory _proposal) internal {
    vm.prank(_caller);
    _governor.cancel(_proposal.targets, _proposal.values, _proposal.calldatas, _descriptionHash(_proposal));
  }

  function _expectMissingTimelockRole(address _caller, bytes32 _role) internal {
    vm.expectRevert(
      bytes(
        string.concat(
          "AccessControl: account ",
          Strings.toHexString(_caller),
          " is missing role ",
          Strings.toHexString(uint256(_role), 32)
        )
      )
    );
  }

  function _revertIfUnexpectedProposalState(IGovernor _governor, uint256 _id, IGovernor.ProposalState _expected)
    internal
    view
  {
    IGovernor.ProposalState _actual = _governor.state(_id);
    if (_actual != _expected) {
      revert L1GovernorsTest__UnexpectedProposalState(_id, _expected, _actual);
    }
  }

  function _revertIfUnexpectedTimelockOperation(
    TimelockController _timelock,
    bytes32 _operation,
    uint256 _expectedEta,
    uint256 _governorEta
  ) internal view {
    uint256 _timelockEta = _timelock.getTimestamp(_operation);
    if (!_timelock.isOperationPending(_operation) || _timelockEta != _expectedEta || _governorEta != _expectedEta) {
      revert L1GovernorsTest__UnexpectedTimelockOperation(_operation, _expectedEta, _governorEta, _timelockEta);
    }
  }
}
