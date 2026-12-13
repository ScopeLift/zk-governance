// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {TimelockController} from "openzeppelin-contracts-v4/governance/TimelockController.sol";
import {
  GovernorCompatibilityBravo
} from "openzeppelin-contracts-v4/governance/compatibility/GovernorCompatibilityBravo.sol";
import {L1ZkToken} from "../../../src/governance/L1ZkToken.sol";
import {ZkTokenGovernor} from "../../../src/governance/ZkTokenGovernor.sol";
import {ZkGovOpsGovernor} from "../../../src/governance/ZkGovOpsGovernor.sol";
import {ZkProtocolGovernor} from "../../../src/governance/ZkProtocolGovernor.sol";
import {GovernorCountingFractional} from "../../../src/governance/lib/GovernorCountingFractional.sol";
import {DeployL1Governors} from "../../../scripts/governance/DeployL1Governors.s.sol";
import {DeployL1ZkToken} from "../../../scripts/governance/DeployL1ZkToken.s.sol";

/// @notice Shared setup and proposal steps for the three Ethereum Governors.
abstract contract L1GovernorsTest is Test {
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

  function _propose(GovernorCountingFractional _governor, address _proposer, Proposal memory _proposal)
    internal
    returns (uint256)
  {
    vm.prank(_proposer);
    return _governor.propose(_proposal.targets, _proposal.values, _proposal.calldatas, _proposal.description);
  }

  function _warpToVoting(GovernorCountingFractional _governor, uint256 _proposalId) internal {
    vm.warp(_governor.proposalSnapshot(_proposalId) + 1);
  }

  function _castVote(GovernorCountingFractional _governor, address _voter, uint256 _proposalId, uint8 _support)
    internal
    returns (uint256)
  {
    vm.prank(_voter);
    return _governor.castVote(_proposalId, _support);
  }
}
