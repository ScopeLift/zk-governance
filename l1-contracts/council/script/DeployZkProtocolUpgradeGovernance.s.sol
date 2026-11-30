// SPDX-License-Identifier: MIT

// Copied from l2-contracts/council/script/DeployZkProtocolUpgradeGovernance.s.sol at commit
// 7b6129bcc10f9ef24a0852a47d9137325ef0f6a8 and modified for L1.
// L1-specific changes are marked inline.

pragma solidity 0.8.30;

import {IGovernor} from "@openzeppelin/contracts/governance/IGovernor.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";
// L1 uses these imports to validate the token proxy.
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {IERC6372} from "@openzeppelin/contracts/interfaces/IERC6372.sol";
import {ERC1967Utils} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Utils.sol";
import {BasicCouncilGovernor} from "council-governance/BasicCouncilGovernor.sol";
import {BasicCouncilVetoGovernor} from "council-governance/BasicCouncilVetoGovernor.sol";
import {CouncilERC20} from "council-governance/CouncilERC20.sol";
import {ZkProtocolUpgradeCouncilGovernor} from "src/ZkProtocolUpgradeCouncilGovernor.sol";
import {ZkProtocolUpgradeVetoGovernor} from "src/ZkProtocolUpgradeVetoGovernor.sol";
import {ZkProtocolUpgradeGovernanceChecks} from "script/ZkProtocolUpgradeGovernanceChecks.sol";

// Run after `DeployL1Governors`, which deploys the Supermajority Governor and its override timelock and checks their
// parameters. Deploys the Protocol Timelock, `CouncilERC20`, `ZkProtocolUpgradeCouncilGovernor`, and
// `ZkProtocolUpgradeVetoGovernor`. Wires Veto to both timelocks, hands the seat token and governors to the governance
// admin, leaves the Protocol Timelock self-administered, and then checks the whole deployment. The checks confirm both
// deployers gave up their privileges. Set `SUPERMAJORITY_GOVERNOR_DEPLOYER` to check the override timelock roles when
// a different account broadcast that deployment.
//
// `run` reads the Supermajority Governor and override timelock addresses from the `SUPERMAJORITY_GOVERNOR` and
// `OVERRIDE_TIMELOCK` environment variables, and optionally `SUPERMAJORITY_GOVERNOR_DEPLOYER`. `check` runs the same
// checks against an existing deployment, reading `COUNCIL_TOKEN`, `COUNCIL_GOVERNOR`, `VETO_GOVERNOR`,
// `PROTOCOL_TIMELOCK`, `SUPERMAJORITY_GOVERNOR`, `OVERRIDE_TIMELOCK`, `DEPLOYER` and optionally
// `SUPERMAJORITY_GOVERNOR_DEPLOYER`, which defaults to `DEPLOYER`.
//
// The contracts reference each other, so they are deployed first and wired afterwards, rather than by predicting
// addresses, which ZKsync Era derives differently from the EVM:
// - The Council Governor is deployed with no Veto Governor and the deployer as a temporary admin. The Veto Governor
//   stores the Council Governor's address immutably, so it is deployed next; the deployer then points the Council
//   Governor at it and transfers the admin role.
// - `CouncilERC20` is owned by the deployer only while seats are minted.
abstract contract DeployZkProtocolUpgradeGovernance is ZkProtocolUpgradeGovernanceChecks {
  // L1 exposes the Protocol Timelock created by this script.
  TimelockController public protocolTimelock;
  CouncilERC20 public councilToken;
  ZkProtocolUpgradeCouncilGovernor public councilGovernor;
  ZkProtocolUpgradeVetoGovernor public vetoGovernor;

  function run() public virtual {
    DeploymentParams memory _params = _deploymentParams();
    _validateDeploymentParams(_params);
    Deployment memory _deployment;
    (_deployment.supermajorityGovernor, _deployment.overrideTimelock) = _supermajorityGovernorContracts();

    // The broadcasting account, read inside a broadcast so it is the deployer rather than the script contract.
    vm.startBroadcast();
    (, address _deployer,) = vm.readCallers();
    vm.stopBroadcast();
    address _supermajorityGovernorDeployerAccount = _supermajorityGovernorDeployer(_deployer);
    // L1 checks the deployer against the configured governance authorities.
    _validateDeployer(_params, _deployer);
    _logDeploymentParams(_params, _deployment, _deployer, _supermajorityGovernorDeployerAccount);

    // Fail before deploying anything if the Supermajority Governor or override timelock is wrong. Once the Veto
    // Governor is deployed, replacing its override timelock takes a full ZIP, since only the governance admin can call
    // `setVetoOverrideRole`.
    _validateSupermajorityGovernorDeployment(
      _params,
      _deployment.supermajorityGovernor,
      address(_deployment.overrideTimelock),
      _supermajorityGovernorDeployerAccount
    );

    vm.startBroadcast();
    // L1 deploys the timelock and temporarily assigns its admin role to the deployer.
    _log("Deploying the Protocol Timelock with temporary deployer administration");
    // BROADCAST: deploy the fresh Protocol Timelock.
    protocolTimelock =
      new TimelockController(_params.protocolTimelockMinDelay, new address[](0), new address[](0), _deployer);
    _deployment.protocolTimelock = protocolTimelock;
    _deployCouncilToken(_params, _deployer);
    _deployCouncilAndVetoGovernors(_params, _deployment, _deployer);
    // L1 can assign timelock roles once the Veto Governor has an address.
    _configureProtocolTimelock(_deployer);
    vm.stopBroadcast();

    _deployment.councilToken = councilToken;
    _deployment.councilGovernor = councilGovernor;
    _deployment.vetoGovernor = vetoGovernor;
    _validateDeployment(_params, _deployment, _deployer, _supermajorityGovernorDeployerAccount);

    // L1 reports the newly deployed Protocol Timelock address.
    _log(string.concat("Protocol Timelock: ", vm.toString(address(protocolTimelock))));
    _log(string.concat("CouncilERC20 (COUNCIL_TOKEN): ", vm.toString(address(councilToken))));
    _log(string.concat("ZkProtocolUpgradeCouncilGovernor (COUNCIL_GOVERNOR): ", vm.toString(address(councilGovernor))));
    _log(string.concat("ZkProtocolUpgradeVetoGovernor (VETO_GOVERNOR): ", vm.toString(address(vetoGovernor))));
  }

  function check() public view virtual {
    // L1 reruns the configuration and deployer checks when verifying an existing deployment.
    DeploymentParams memory _params = _deploymentParams();
    _validateDeploymentParams(_params);
    address _deployer = vm.envAddress("DEPLOYER");
    _validateDeployer(_params, _deployer);
    _validateDeployment(_params, _deploymentFromEnv(), _deployer, _supermajorityGovernorDeployer(_deployer));
    _log("All deployment checks passed");
  }

  // The Supermajority Governor and override timelock, read from `SUPERMAJORITY_GOVERNOR` and `OVERRIDE_TIMELOCK`.
  function _supermajorityGovernorContracts()
    internal
    view
    virtual
    returns (address _supermajorityGovernor, TimelockController _overrideTimelock)
  {
    _supermajorityGovernor = vm.envAddress("SUPERMAJORITY_GOVERNOR");
    _overrideTimelock = TimelockController(payable(vm.envAddress("OVERRIDE_TIMELOCK")));
  }

  // The account that deployed the Supermajority Governor and override timelock, read from
  // `SUPERMAJORITY_GOVERNOR_DEPLOYER`, or `_default` if it is unset.
  function _supermajorityGovernorDeployer(address _default) internal view virtual returns (address) {
    return vm.envOr("SUPERMAJORITY_GOVERNOR_DEPLOYER", _default);
  }

  // Rejects params that the deployment itself would accept but that leave the governance unusable. Mistakes that make
  // a deployment call revert, such as a duplicate or zero council member, already fail the simulation.
  function _validateDeploymentParams(DeploymentParams memory _params) internal view {
    // L1 rejects execution on a chain other than the configured Ethereum network.
    if (_params.chainId != block.chainid) {
      revert("DeployZkProtocolUpgradeGovernance: wrong chain for the selected configuration");
    }
    _validateSupermajorityGovernorParams(_params);
    // L1 checks the token proxy implementation, token name, and timestamp clock.
    address _implementation = address(uint160(uint256(vm.load(_params.zkToken, ERC1967Utils.IMPLEMENTATION_SLOT))));
    if (
      _implementation.code.length == 0 || !_eq(IERC20Metadata(_params.zkToken).name(), "ZKsync")
        || !_eq(IERC6372(_params.zkToken).CLOCK_MODE(), "mode=timestamp")
        || IERC6372(_params.zkToken).clock() != block.timestamp
    ) {
      revert("DeployZkProtocolUpgradeGovernance: expected an initialized timestamp-based L1ZkToken proxy");
    }
    // TODO: Define how to validate the approved Ethereum governance admin.
    if (_params.governanceAdmin == address(0)) {
      revert("DeployZkProtocolUpgradeGovernance: governanceAdmin is the zero address");
    }
    if (_params.councilMembers.length == 0) {
      revert("DeployZkProtocolUpgradeGovernance: councilMembers is empty");
    }
    if (_params.vetoGovernorVetoGuardian == address(0)) {
      revert("DeployZkProtocolUpgradeGovernance: vetoGovernorVetoGuardian is the zero address; set the veto guardian");
    }
    if (_params.councilGovernorProposalThreshold > _params.votesPerCouncilSeat) {
      revert(
        "DeployZkProtocolUpgradeGovernance: councilGovernorProposalThreshold is above one seat; no member could propose"
      );
    }
    if (_params.councilGovernorQuorumSeats > _params.councilMembers.length) {
      revert(
        "DeployZkProtocolUpgradeGovernance: councilGovernorQuorumSeats is above the member count; no proposal could pass"
      );
    }
  }

  // L1 rejects a deployer who is also the governance admin, veto guardian, or a council member.
  function _validateDeployer(DeploymentParams memory _params, address _deployer) internal pure {
    if (_params.governanceAdmin == _deployer || _params.vetoGovernorVetoGuardian == _deployer) {
      revert("DeployZkProtocolUpgradeGovernance: the deployer cannot be the governance admin or veto guardian");
    }
    for (uint256 _i = 0; _i < _params.councilMembers.length; _i += 1) {
      if (_params.councilMembers[_i] == _deployer) {
        revert("DeployZkProtocolUpgradeGovernance: the deployer cannot hold a council seat");
      }
    }
  }

  function _logDeploymentParams(
    DeploymentParams memory _params,
    Deployment memory _deployment,
    address _deployer,
    address _supermajorityGovernorDeployerAccount
  ) internal view {
    _log("Deploying the protocol upgrade council governance with:");
    _log(string.concat("  deployer:              ", vm.toString(_deployer)));
    _log(string.concat("  zkToken:               ", vm.toString(_params.zkToken)));
    // L1 logs the configured delay before the Protocol Timelock exists.
    _log(string.concat("  protocol timelock delay: ", vm.toString(_params.protocolTimelockMinDelay)));
    _log(string.concat("  governanceAdmin:       ", vm.toString(_params.governanceAdmin)));
    _log(string.concat("  vetoGuardian:          ", vm.toString(_params.vetoGovernorVetoGuardian)));
    _log(string.concat("  supermajorityGovernor: ", vm.toString(_deployment.supermajorityGovernor)));
    _log(string.concat("  overrideTimelock:      ", vm.toString(address(_deployment.overrideTimelock))));
    _log(string.concat("  supermajorityDeployer: ", vm.toString(_supermajorityGovernorDeployerAccount)));
    _log(string.concat("  vetoThreshold:         ", vm.toString(_params.vetoGovernorVetoThreshold)));
    _log(string.concat("  council quorum seats:  ", vm.toString(_params.councilGovernorQuorumSeats)));
    _log(string.concat("  council members:       ", vm.toString(_params.councilMembers.length)));
    for (uint256 _i = 0; _i < _params.councilMembers.length; _i += 1) {
      _log(string.concat("    ", vm.toString(_params.councilMembers[_i])));
    }
  }

  // Deploys `CouncilERC20`, mints one seat to each council member, and hands ownership to the governance admin.
  function _deployCouncilToken(DeploymentParams memory _params, address _deployer) internal {
    // L1 omits the upstream step numbers because they exclude the Protocol Timelock deployment and role handoff.
    // BROADCAST: deploy CouncilERC20 with the deployer as a temporary owner
    _log("Deploying CouncilERC20");
    councilToken =
      new CouncilERC20(_params.councilTokenName, _params.councilTokenSymbol, _deployer, _params.votesPerCouncilSeat);

    for (uint256 _i = 0; _i < _params.councilMembers.length; _i += 1) {
      // BROADCAST: mint one seat to each council member
      _log(string.concat("Minting a seat to ", vm.toString(_params.councilMembers[_i])));
      councilToken.mint(_params.councilMembers[_i], _params.votesPerCouncilSeat);
    }

    // BROADCAST: hand CouncilERC20 ownership to the governance admin
    _log(string.concat("Transferring CouncilERC20 ownership to ", vm.toString(_params.governanceAdmin)));
    councilToken.transferOwnership(_params.governanceAdmin);
  }

  // Deploys the Council and Veto Governors, points the Council Governor at the Veto Governor, and hands the Council
  // Governor's admin role to the governance admin.
  function _deployCouncilAndVetoGovernors(
    DeploymentParams memory _params,
    Deployment memory _deployment,
    address _deployer
  ) internal {
    // BROADCAST: deploy the Council Governor with no Veto Governor and the deployer as a temporary admin
    _log("Deploying ZkProtocolUpgradeCouncilGovernor");
    councilGovernor = new ZkProtocolUpgradeCouncilGovernor(
      _params.councilGovernorName,
      councilToken,
      IGovernor(address(0)),
      _deployer,
      BasicCouncilGovernor.InitialCouncilParams({
        initialVotingDelay: _params.councilGovernorVotingDelay,
        initialVotingPeriod: _params.councilGovernorVotingPeriod,
        initialProposalThreshold: _params.councilGovernorProposalThreshold,
        // Quorum and super-quorum are set in seats; the governor accepts only zero fractions.
        initialQuorumFraction: 0,
        initialSuperQuorumFraction: 0
      }),
      _params.councilGovernorQuorumSeats
    );

    // BROADCAST: deploy the Veto Governor
    _log("Deploying ZkProtocolUpgradeVetoGovernor");
    vetoGovernor = new ZkProtocolUpgradeVetoGovernor(
      BasicCouncilVetoGovernor.ConstructorParams({
        name: _params.vetoGovernorName,
        token: _params.zkToken,
        votingDelay: _params.vetoGovernorVotingDelay,
        votingPeriod: _params.vetoGovernorVotingPeriod,
        proposalThreshold: _params.vetoGovernorProposalThreshold,
        vetoGuardian: _params.vetoGovernorVetoGuardian,
        vetoOverrideRole: address(_deployment.overrideTimelock),
        vetoOverrideDuration: _params.vetoGovernorVetoOverrideDuration,
        votingPeriodExtension: _params.vetoGovernorVotingPeriodExtension,
        votingPeriodExtensionThresholdPct: _params.vetoGovernorVotingPeriodExtensionThresholdPct,
        // The veto threshold is set in votes; the governor accepts only a zero fraction.
        vetoThresholdNumerator: 0,
        // L1 wires the Veto Governor to the timelock created in this run.
        timelock: _deployment.protocolTimelock,
        governorAdmin: _params.governanceAdmin,
        council: address(councilGovernor)
      }),
      _params.vetoGovernorVetoThreshold
    );

    // BROADCAST: point the Council Governor at the Veto Governor
    _log("Setting the Council Governor's Veto Governor");
    councilGovernor.setCouncilVetoGovernor(IGovernor(address(vetoGovernor)));

    // BROADCAST: hand the Council Governor's admin role to the governance admin
    _log(string.concat("Transferring the Council Governor's admin role to ", vm.toString(_params.governanceAdmin)));
    councilGovernor.transferOwnership(_params.governanceAdmin);
  }

  // L1 grants the Veto Governor its roles and renounces the deployer's temporary timelock administration.
  function _configureProtocolTimelock(address _deployer) internal {
    _log("Granting proposer role to the Veto Governor");
    // BROADCAST: grant the Veto Governor the proposer role.
    protocolTimelock.grantRole(protocolTimelock.PROPOSER_ROLE(), address(vetoGovernor));
    _log("Granting canceller role to the Veto Governor");
    // BROADCAST: grant the Veto Governor the canceller role.
    protocolTimelock.grantRole(protocolTimelock.CANCELLER_ROLE(), address(vetoGovernor));
    _log("Granting executor role to the Veto Governor");
    // BROADCAST: grant the Veto Governor the executor role.
    protocolTimelock.grantRole(protocolTimelock.EXECUTOR_ROLE(), address(vetoGovernor));
    _log("Renouncing temporary deployer administration on the Protocol Timelock");
    // BROADCAST: renounce the deployer's temporary admin role.
    protocolTimelock.renounceRole(protocolTimelock.DEFAULT_ADMIN_ROLE(), _deployer);
  }
}
