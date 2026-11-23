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
    _validateTimelock(
      tokenTimelock, _params.tokenGovernor.timelockDelay, address(tokenGovernor), address(tokenGovernor)
    );
    _validateTimelock(
      govOpsTimelock, _params.govOpsGovernor.timelockDelay, address(govOpsGovernor), address(govOpsGovernor)
    );
    _validateTimelock(
      overrideTimelock, _params.supermajorityGovernor.timelockDelay, address(supermajorityGovernor), address(0)
    );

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
    if (
      _params.tokenGovernor.votingPeriod == 0 || _params.govOpsGovernor.votingPeriod == 0
        || _params.supermajorityGovernor.votingPeriod == 0
    ) {
      revert("DeployL1Governors: a governor has a zero voting period");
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

  function _validateTimelock(TimelockController _timelock, uint256 _delay, address _governor, address _executor)
    internal
    view
  {
    bytes32 _adminRole = _timelock.TIMELOCK_ADMIN_ROLE();
    bytes32 _proposerRole = _timelock.PROPOSER_ROLE();
    bytes32 _cancellerRole = _timelock.CANCELLER_ROLE();
    bytes32 _executorRole = _timelock.EXECUTOR_ROLE();
    if (
      _timelock.getMinDelay() != _delay || !_timelock.hasRole(_adminRole, address(_timelock))
        || !_timelock.hasRole(_proposerRole, _governor) || !_timelock.hasRole(_cancellerRole, _governor)
        || !_timelock.hasRole(_executorRole, _executor)
        || _timelock.hasRole(_executorRole, address(0)) != (_executor == address(0))
    ) {
      revert("DeployL1Governors: timelock delay or governor roles do not match the configuration");
    }
    if (
      _timelock.hasRole(_adminRole, deployer) || _timelock.hasRole(_proposerRole, deployer)
        || _timelock.hasRole(_cancellerRole, deployer) || _timelock.hasRole(_executorRole, deployer)
    ) {
      revert("DeployL1Governors: the deployer still has a timelock role");
    }
  }
}
