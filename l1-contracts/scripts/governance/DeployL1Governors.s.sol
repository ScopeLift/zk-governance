// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Script} from "forge-std/Script.sol";
import {console2} from "forge-std/console2.sol";
import {ERC1967Utils} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Utils.sol";
import {IVotes} from "openzeppelin-contracts-v4/governance/utils/IVotes.sol";
import {TimelockController} from "openzeppelin-contracts-v4/governance/TimelockController.sol";
import {L1ZkToken} from "../../src/governance/L1ZkToken.sol";
import {ZkTokenGovernor} from "../../src/governance/ZkTokenGovernor.sol";
import {ZkGovOpsGovernor} from "../../src/governance/ZkGovOpsGovernor.sol";
import {ZkProtocolGovernor} from "../../src/governance/ZkProtocolGovernor.sol";

abstract contract DeployL1Governors is Script {
  struct GovernorParams {
    string name;
    uint48 votingDelay;
    uint32 votingPeriod;
    uint256 proposalThreshold;
    uint224 quorum;
    uint64 voteExtension;
    uint256 timelockDelay;
  }

  struct DeploymentParams {
    uint256 chainId;
    L1ZkToken token;
    GovernorParams tokenGovernor;
    GovernorParams govOpsGovernor;
    GovernorParams supermajorityGovernor;
    address tokenVetoGuardian;
    address tokenProposeGuardian;
    bool isTokenProposeGuarded;
    address govOpsVetoGuardian;
  }

  ZkTokenGovernor public tokenGovernor;
  ZkGovOpsGovernor public govOpsGovernor;
  ZkProtocolGovernor public supermajorityGovernor;
  TimelockController public tokenTimelock;
  TimelockController public govOpsTimelock;
  TimelockController public overrideTimelock;
  address public deployer;

  // Preserves the timelock role sequence in the L2 Token, GovOps and Supermajority deployment scripts.
  function run() public virtual {
    DeploymentParams memory _params = _getDeploymentParams();
    _validateDeploymentParams(_params);

    vm.startBroadcast();
    (, address _deployer,) = vm.readCallers();
    _log("Deploying the Token Governor and timelock");
    _deployTokenGovernor(_params, _deployer);
    _log("Deploying the GovOps Governor and timelock");
    _deployGovOpsGovernor(_params, _deployer);
    _log("Deploying the Supermajority Governor and override timelock");
    _deploySupermajorityGovernor(_params, _deployer);
    vm.stopBroadcast();

    deployer = _deployer;
    _validateTokenGovernor(_params);
    _validateGovOpsGovernor(_params);
    _validateSupermajorityGovernor(_params);
    _validateTokenTimelock(_params);
    _validateGovOpsTimelock(_params);
    _validateOverrideTimelock(_params);

    _log(string.concat("Token Governor: ", vm.toString(address(tokenGovernor))));
    _log(string.concat("Token timelock: ", vm.toString(address(tokenTimelock))));
    _log(string.concat("GovOps Governor: ", vm.toString(address(govOpsGovernor))));
    _log(string.concat("GovOps timelock: ", vm.toString(address(govOpsTimelock))));
    _log(string.concat("Supermajority Governor: ", vm.toString(address(supermajorityGovernor))));
    _log(string.concat("Override timelock: ", vm.toString(address(overrideTimelock))));
  }

  function _getDeploymentParams() internal view virtual returns (DeploymentParams memory);

  function _log(string memory _message) internal view virtual {
    console2.log(_message);
  }

  function _validateDeploymentParams(DeploymentParams memory _params) internal view {
    if (_params.chainId != block.chainid) {
      revert("DeployL1Governors: wrong chain for the selected configuration");
    }
    address _token = address(_params.token);
    address _implementation = address(uint160(uint256(vm.load(_token, ERC1967Utils.IMPLEMENTATION_SLOT))));
    if (
      _token.code.length == 0 || _implementation.code.length == 0
        || keccak256(bytes(_params.token.name())) != keccak256("ZKsync")
        || keccak256(bytes(_params.token.CLOCK_MODE())) != keccak256("mode=timestamp")
        || _params.token.clock() != block.timestamp
    ) {
      revert("DeployL1Governors: expected an initialized timestamp-based L1ZkToken proxy");
    }
    if (
      _params.tokenVetoGuardian == address(0) || _params.tokenProposeGuardian == address(0)
        || _params.govOpsVetoGuardian == address(0)
    ) {
      revert("DeployL1Governors: a guardian address is missing");
    }
    _validateGovernorParams(_params.tokenGovernor);
    _validateGovernorParams(_params.govOpsGovernor);
    _validateGovernorParams(_params.supermajorityGovernor);
  }

  function _validateGovernorParams(GovernorParams memory _settings) internal pure {
    if (_settings.votingPeriod == 0) {
      revert("DeployL1Governors: a governor has a zero voting period");
    }
    if (_settings.quorum == 0) {
      revert("DeployL1Governors: a governor has a zero quorum");
    }
    if (_settings.proposalThreshold == 0) {
      revert("DeployL1Governors: a governor has a zero proposal threshold");
    }
    if (_settings.timelockDelay == 0) {
      revert("DeployL1Governors: a governor has a zero timelock delay");
    }
  }

  function _deployTokenGovernor(DeploymentParams memory _params, address _deployer) internal {
    GovernorParams memory _settings = _params.tokenGovernor;
    tokenTimelock = _deployTimelock(_settings.timelockDelay, _deployer, false);

    _log("Deploy Token Governor");
    // BROADCAST: deploy the Token Governor with its timelock.
    tokenGovernor = new ZkTokenGovernor(
      ZkTokenGovernor.ConstructorParams({
        name: _settings.name,
        token: IVotes(address(_params.token)),
        timelock: tokenTimelock,
        initialVotingDelay: _settings.votingDelay,
        initialVotingPeriod: _settings.votingPeriod,
        initialProposalThreshold: _settings.proposalThreshold,
        initialQuorum: _settings.quorum,
        initialVoteExtension: _settings.voteExtension,
        vetoGuardian: _params.tokenVetoGuardian,
        proposeGuardian: _params.tokenProposeGuardian,
        isProposeGuarded: _params.isTokenProposeGuarded
      })
    );
    _configureTimelock(tokenTimelock, address(tokenGovernor), address(tokenGovernor), _deployer);
  }

  function _deployGovOpsGovernor(DeploymentParams memory _params, address _deployer) internal {
    GovernorParams memory _settings = _params.govOpsGovernor;
    govOpsTimelock = _deployTimelock(_settings.timelockDelay, _deployer, false);

    _log("Deploy GovOps Governor");
    // BROADCAST: deploy the GovOps Governor with its timelock.
    govOpsGovernor = new ZkGovOpsGovernor(
      ZkGovOpsGovernor.ConstructorParams({
        name: _settings.name,
        token: IVotes(address(_params.token)),
        timelock: govOpsTimelock,
        initialVotingDelay: _settings.votingDelay,
        initialVotingPeriod: _settings.votingPeriod,
        initialProposalThreshold: _settings.proposalThreshold,
        initialQuorum: _settings.quorum,
        initialVoteExtension: _settings.voteExtension,
        vetoGuardian: _params.govOpsVetoGuardian
      })
    );
    _configureTimelock(govOpsTimelock, address(govOpsGovernor), address(govOpsGovernor), _deployer);
  }

  function _deploySupermajorityGovernor(DeploymentParams memory _params, address _deployer) internal {
    GovernorParams memory _settings = _params.supermajorityGovernor;
    overrideTimelock = _deployTimelock(_settings.timelockDelay, _deployer, true);

    _log("Deploy Supermajority Governor");
    // BROADCAST: deploy the Supermajority Governor with the override timelock.
    supermajorityGovernor = new ZkProtocolGovernor(
      _settings.name,
      IVotes(address(_params.token)),
      overrideTimelock,
      _settings.votingDelay,
      _settings.votingPeriod,
      _settings.proposalThreshold,
      _settings.quorum,
      _settings.voteExtension
    );
    _configureTimelock(overrideTimelock, address(supermajorityGovernor), address(0), _deployer);
  }

  function _deployTimelock(uint256 _delay, address _deployer, bool _openExecution)
    internal
    returns (TimelockController)
  {
    address[] memory _executors = new address[](0);
    if (_openExecution) {
      _executors = new address[](1);
      _executors[0] = address(0);
    }
    _log("Deploy timelock with temporary deployer administration");
    // BROADCAST: deploy the timelock.
    return new TimelockController(_delay, new address[](0), _executors, _deployer);
  }

  function _configureTimelock(TimelockController _timelock, address _governor, address _executor, address _deployer)
    internal
  {
    _log("Grant proposer role to the governor");
    // BROADCAST: grant the governor the proposer role.
    _timelock.grantRole(_timelock.PROPOSER_ROLE(), _governor);
    _log("Grant canceller role to the governor");
    // BROADCAST: grant the governor the canceller role.
    _timelock.grantRole(_timelock.CANCELLER_ROLE(), _governor);
    if (_executor != address(0)) {
      _log("Grant executor role to the governor");
      // BROADCAST: grant the governor the executor role on a closed timelock.
      _timelock.grantRole(_timelock.EXECUTOR_ROLE(), _executor);
    }
    _log("Renounce temporary deployer administration");
    // BROADCAST: renounce the deployer's temporary admin role.
    _timelock.renounceRole(_timelock.TIMELOCK_ADMIN_ROLE(), _deployer);
  }

  function _validateTokenGovernor(DeploymentParams memory _params) internal view {
    GovernorParams memory _settings = _params.tokenGovernor;
    if (keccak256(bytes(tokenGovernor.name())) != keccak256(bytes(_settings.name))) {
      revert("DeployL1Governors: Token Governor name does not match the configuration");
    }
    if (address(tokenGovernor.token()) != address(_params.token)) {
      revert("DeployL1Governors: Token Governor token is not the L1 ZK token");
    }
    if (tokenGovernor.timelock() != address(tokenTimelock)) {
      revert("DeployL1Governors: the Token Governor's timelock is not the Token timelock");
    }
    if (tokenGovernor.votingDelay() != _settings.votingDelay) {
      revert("DeployL1Governors: Token Governor voting delay does not match the configuration");
    }
    if (tokenGovernor.votingPeriod() != _settings.votingPeriod) {
      revert("DeployL1Governors: Token Governor voting period does not match the configuration");
    }
    if (tokenGovernor.proposalThreshold() != _settings.proposalThreshold) {
      revert("DeployL1Governors: Token Governor proposal threshold does not match the configuration");
    }
    if (tokenGovernor.quorum(tokenGovernor.clock()) != _settings.quorum) {
      revert("DeployL1Governors: Token Governor quorum does not match the configuration");
    }
    if (tokenGovernor.lateQuorumVoteExtension() != _settings.voteExtension) {
      revert("DeployL1Governors: Token Governor late-quorum extension does not match the configuration");
    }
    if (tokenGovernor.VETO_GUARDIAN() != _params.tokenVetoGuardian) {
      revert("DeployL1Governors: Token Governor veto guardian does not match the configuration");
    }
    if (tokenGovernor.PROPOSE_GUARDIAN() != _params.tokenProposeGuardian) {
      revert("DeployL1Governors: Token Governor proposal guardian does not match the configuration");
    }
    if (tokenGovernor.isProposeGuarded() != _params.isTokenProposeGuarded) {
      revert("DeployL1Governors: Token Governor proposal guard does not match the configuration");
    }
  }

  function _validateGovOpsGovernor(DeploymentParams memory _params) internal view {
    GovernorParams memory _settings = _params.govOpsGovernor;
    if (keccak256(bytes(govOpsGovernor.name())) != keccak256(bytes(_settings.name))) {
      revert("DeployL1Governors: GovOps Governor name does not match the configuration");
    }
    if (address(govOpsGovernor.token()) != address(_params.token)) {
      revert("DeployL1Governors: GovOps Governor token is not the L1 ZK token");
    }
    if (govOpsGovernor.timelock() != address(govOpsTimelock)) {
      revert("DeployL1Governors: the GovOps Governor's timelock is not the GovOps timelock");
    }
    if (govOpsGovernor.votingDelay() != _settings.votingDelay) {
      revert("DeployL1Governors: GovOps Governor voting delay does not match the configuration");
    }
    if (govOpsGovernor.votingPeriod() != _settings.votingPeriod) {
      revert("DeployL1Governors: GovOps Governor voting period does not match the configuration");
    }
    if (govOpsGovernor.proposalThreshold() != _settings.proposalThreshold) {
      revert("DeployL1Governors: GovOps Governor proposal threshold does not match the configuration");
    }
    if (govOpsGovernor.quorum(govOpsGovernor.clock()) != _settings.quorum) {
      revert("DeployL1Governors: GovOps Governor quorum does not match the configuration");
    }
    if (govOpsGovernor.lateQuorumVoteExtension() != _settings.voteExtension) {
      revert("DeployL1Governors: GovOps Governor late-quorum extension does not match the configuration");
    }
    if (govOpsGovernor.VETO_GUARDIAN() != _params.govOpsVetoGuardian) {
      revert("DeployL1Governors: GovOps Governor veto guardian does not match the configuration");
    }
  }

  function _validateSupermajorityGovernor(DeploymentParams memory _params) internal view {
    GovernorParams memory _settings = _params.supermajorityGovernor;
    if (keccak256(bytes(supermajorityGovernor.name())) != keccak256(bytes(_settings.name))) {
      revert("DeployL1Governors: Supermajority Governor name does not match the configuration");
    }
    if (address(supermajorityGovernor.token()) != address(_params.token)) {
      revert("DeployL1Governors: Supermajority Governor token is not the L1 ZK token");
    }
    if (supermajorityGovernor.timelock() != address(overrideTimelock)) {
      revert("DeployL1Governors: the Supermajority Governor's timelock is not the override timelock");
    }
    if (supermajorityGovernor.votingDelay() != _settings.votingDelay) {
      revert("DeployL1Governors: Supermajority Governor voting delay does not match the configuration");
    }
    if (supermajorityGovernor.votingPeriod() != _settings.votingPeriod) {
      revert("DeployL1Governors: Supermajority Governor voting period does not match the configuration");
    }
    if (supermajorityGovernor.proposalThreshold() != _settings.proposalThreshold) {
      revert("DeployL1Governors: Supermajority Governor proposal threshold does not match the configuration");
    }
    if (supermajorityGovernor.quorum(supermajorityGovernor.clock()) != _settings.quorum) {
      revert("DeployL1Governors: Supermajority Governor quorum does not match the configuration");
    }
    if (supermajorityGovernor.lateQuorumVoteExtension() != _settings.voteExtension) {
      revert("DeployL1Governors: Supermajority Governor late-quorum extension does not match the configuration");
    }
  }

  function _validateTokenTimelock(DeploymentParams memory _params) internal view {
    if (tokenTimelock.getMinDelay() != _params.tokenGovernor.timelockDelay) {
      revert("DeployL1Governors: Token timelock delay does not match the configuration");
    }
    if (!tokenTimelock.hasRole(tokenTimelock.PROPOSER_ROLE(), address(tokenGovernor))) {
      revert("DeployL1Governors: the Token Governor is not the Token timelock's proposer");
    }
    if (!tokenTimelock.hasRole(tokenTimelock.CANCELLER_ROLE(), address(tokenGovernor))) {
      revert("DeployL1Governors: the Token Governor is not the Token timelock's canceller");
    }
    if (!tokenTimelock.hasRole(tokenTimelock.EXECUTOR_ROLE(), address(tokenGovernor))) {
      revert("DeployL1Governors: the Token Governor is not the Token timelock's executor");
    }
    if (tokenTimelock.hasRole(tokenTimelock.EXECUTOR_ROLE(), address(0))) {
      revert("DeployL1Governors: Token timelock execution is open to everyone");
    }
    if (!tokenTimelock.hasRole(tokenTimelock.TIMELOCK_ADMIN_ROLE(), address(tokenTimelock))) {
      revert("DeployL1Governors: the Token timelock does not administer itself");
    }
    if (
      tokenTimelock.hasRole(tokenTimelock.TIMELOCK_ADMIN_ROLE(), deployer)
        || tokenTimelock.hasRole(tokenTimelock.PROPOSER_ROLE(), deployer)
        || tokenTimelock.hasRole(tokenTimelock.CANCELLER_ROLE(), deployer)
        || tokenTimelock.hasRole(tokenTimelock.EXECUTOR_ROLE(), deployer)
    ) {
      revert("DeployL1Governors: the deployer holds a role on the Token timelock");
    }
  }

  function _validateGovOpsTimelock(DeploymentParams memory _params) internal view {
    if (govOpsTimelock.getMinDelay() != _params.govOpsGovernor.timelockDelay) {
      revert("DeployL1Governors: GovOps timelock delay does not match the configuration");
    }
    if (!govOpsTimelock.hasRole(govOpsTimelock.PROPOSER_ROLE(), address(govOpsGovernor))) {
      revert("DeployL1Governors: the GovOps Governor is not the GovOps timelock's proposer");
    }
    if (!govOpsTimelock.hasRole(govOpsTimelock.CANCELLER_ROLE(), address(govOpsGovernor))) {
      revert("DeployL1Governors: the GovOps Governor is not the GovOps timelock's canceller");
    }
    if (!govOpsTimelock.hasRole(govOpsTimelock.EXECUTOR_ROLE(), address(govOpsGovernor))) {
      revert("DeployL1Governors: the GovOps Governor is not the GovOps timelock's executor");
    }
    if (govOpsTimelock.hasRole(govOpsTimelock.EXECUTOR_ROLE(), address(0))) {
      revert("DeployL1Governors: GovOps timelock execution is open to everyone");
    }
    if (!govOpsTimelock.hasRole(govOpsTimelock.TIMELOCK_ADMIN_ROLE(), address(govOpsTimelock))) {
      revert("DeployL1Governors: the GovOps timelock does not administer itself");
    }
    if (
      govOpsTimelock.hasRole(govOpsTimelock.TIMELOCK_ADMIN_ROLE(), deployer)
        || govOpsTimelock.hasRole(govOpsTimelock.PROPOSER_ROLE(), deployer)
        || govOpsTimelock.hasRole(govOpsTimelock.CANCELLER_ROLE(), deployer)
        || govOpsTimelock.hasRole(govOpsTimelock.EXECUTOR_ROLE(), deployer)
    ) {
      revert("DeployL1Governors: the deployer holds a role on the GovOps timelock");
    }
  }

  function _validateOverrideTimelock(DeploymentParams memory _params) internal view {
    if (overrideTimelock.getMinDelay() != _params.supermajorityGovernor.timelockDelay) {
      revert("DeployL1Governors: override timelock delay does not match the configuration");
    }
    if (!overrideTimelock.hasRole(overrideTimelock.PROPOSER_ROLE(), address(supermajorityGovernor))) {
      revert("DeployL1Governors: the Supermajority Governor is not the override timelock's proposer");
    }
    if (!overrideTimelock.hasRole(overrideTimelock.CANCELLER_ROLE(), address(supermajorityGovernor))) {
      revert("DeployL1Governors: the Supermajority Governor is not the override timelock's canceller");
    }
    if (!overrideTimelock.hasRole(overrideTimelock.EXECUTOR_ROLE(), address(0))) {
      revert("DeployL1Governors: override timelock execution is not open to everyone");
    }
    if (!overrideTimelock.hasRole(overrideTimelock.TIMELOCK_ADMIN_ROLE(), address(overrideTimelock))) {
      revert("DeployL1Governors: the override timelock does not administer itself");
    }
    if (
      overrideTimelock.hasRole(overrideTimelock.TIMELOCK_ADMIN_ROLE(), deployer)
        || overrideTimelock.hasRole(overrideTimelock.PROPOSER_ROLE(), deployer)
        || overrideTimelock.hasRole(overrideTimelock.CANCELLER_ROLE(), deployer)
        || overrideTimelock.hasRole(overrideTimelock.EXECUTOR_ROLE(), deployer)
    ) {
      revert("DeployL1Governors: the deployer holds a role on the override timelock");
    }
  }
}
