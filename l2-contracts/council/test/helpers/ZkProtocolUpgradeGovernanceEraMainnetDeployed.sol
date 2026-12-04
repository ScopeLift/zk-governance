// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IGovernor} from "@openzeppelin/contracts/governance/IGovernor.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";
import {IVotes} from "@openzeppelin/contracts/governance/utils/IVotes.sol";
import {CouncilERC20} from "council-governance/CouncilERC20.sol";
import {ZkProtocolUpgradeCouncilGovernor} from "src/ZkProtocolUpgradeCouncilGovernor.sol";
import {ZkProtocolUpgradeVetoGovernor} from "src/ZkProtocolUpgradeVetoGovernor.sol";
import {ZkProtocolUpgradeDeploymentConfig} from "script/configs/ZkProtocolUpgradeDeploymentConfig.sol";
import {ZkProtocolUpgradeEraMainnetConfig} from "script/configs/ZkProtocolUpgradeEraMainnetConfig.sol";
import {ZkProtocolUpgradeGovernanceChecks} from "script/ZkProtocolUpgradeGovernanceChecks.sol";
import {ZkProtocolUpgradeGovernanceTest} from "test/helpers/ZkProtocolUpgradeGovernanceTest.sol";

/// @notice The live protocol upgrade governance contracts deployed on ZKsync Era mainnet, validated with the Era
/// mainnet deployment checks and handed the Protocol Timelock roles by a role migration proposal that passes through
/// the live `ZkProtocolGovernor` (or verified post-migration if the forked block is already past the migration).
/// @dev Addresses come from `l2-contracts/broadcast/DeploySupermajorityGovernorEraMainnet.s.sol/324/run-latest.json`
/// and `l2-contracts/council/broadcast/DeployZkProtocolUpgradeGovernanceEraMainnet.s.sol/324/run-latest.json`.
abstract contract ZkProtocolUpgradeGovernanceEraMainnetDeployed is
  ZkProtocolUpgradeGovernanceTest,
  ZkProtocolUpgradeEraMainnetConfig
{
  /// @notice The account that broadcast both Era mainnet deployment scripts.
  address internal constant ERA_MAINNET_DEPLOYER = 0xec170F443645dd9b42C3F13B133B7e46f9309eC4;

  /// @notice Live Era mainnet contracts deployed by `DeploySupermajorityGovernorEraMainnet`.
  address internal constant DEPLOYED_OVERRIDE_TIMELOCK = 0x6094EE26c7c3f1b6B8DBf5B575aFf136D4C9970B;
  address internal constant DEPLOYED_SUPERMAJORITY_GOVERNOR = 0xfE93c81F5D761cFf1587565E25b25692f1C08718;

  /// @notice Live Era mainnet contracts deployed by `DeployZkProtocolUpgradeGovernanceEraMainnet`.
  address internal constant DEPLOYED_COUNCIL_TOKEN = 0x397558336796b6BD704946C4da1A7885e00a28f7;
  address internal constant DEPLOYED_COUNCIL_GOVERNOR = 0x5850cb2858e9c6CAE0EB9bD940531F6108b320fc;
  address internal constant DEPLOYED_VETO_GOVERNOR = 0x1A5386b85B18D431d7C1aa1BD51322B93b4f1cB4;

  function _deployer() internal pure override returns (address) {
    return ERA_MAINNET_DEPLOYER;
  }

  function _setUpNetwork() internal override {
    vm.createSelectFork(
      vm.envOr("ZKSYNC_RPC_URL", string("https://mainnet.era.zksync.io")), ERA_MAINNET_DEPLOYED_FORK_BLOCK
    );
    // The main project's scripts read the same variable for whichever network they target.
    require(block.chainid == ERA_MAINNET_CHAIN_ID, "setUp: ZKSYNC_RPC_URL is not an Era mainnet RPC");
    // `DEFAULT_SENDER` pays the fees of the EraVM transaction when proposing the role migration.
    vm.deal(DEFAULT_SENDER, 1 ether);
  }

  function _fetchOrDeploySystem() internal override returns (SystemUnderTest memory _system) {
    DeploymentParams memory _params = _deploymentParams();

    ZkProtocolUpgradeGovernanceChecks.Deployment memory _deployment = ZkProtocolUpgradeGovernanceChecks.Deployment({
      councilToken: CouncilERC20(DEPLOYED_COUNCIL_TOKEN),
      councilGovernor: ZkProtocolUpgradeCouncilGovernor(payable(DEPLOYED_COUNCIL_GOVERNOR)),
      vetoGovernor: ZkProtocolUpgradeVetoGovernor(payable(DEPLOYED_VETO_GOVERNOR)),
      supermajorityGovernor: DEPLOYED_SUPERMAJORITY_GOVERNOR,
      overrideTimelock: TimelockController(payable(DEPLOYED_OVERRIDE_TIMELOCK))
    });

    // Validates the live deployment against `_params` and `ERA_MAINNET_DEPLOYER`, and migrates the Protocol Timelock
    // roles through the live `ZkProtocolGovernor` if they have not migrated on the forked block yet.
    IGovernor _protocolGovernor = _migrateDeployedProtocolTimelockRoles(_params, _deployment);

    _system = SystemUnderTest({
      councilToken: _deployment.councilToken,
      councilGovernor: _deployment.councilGovernor,
      vetoGovernor: _deployment.vetoGovernor,
      supermajorityGovernor: IGovernor(_deployment.supermajorityGovernor),
      overrideTimelock: _deployment.overrideTimelock,
      protocolTimelock: TimelockController(payable(_params.protocolTimelock)),
      protocolGovernor: _protocolGovernor,
      zkToken: IVotes(_params.zkToken)
    });
  }

  /// @notice Hands the live deployment the Protocol Timelock roles with the migration script, and returns
  /// `ZkProtocolGovernor`. A provenance that migrates another way overrides it.
  function _migrateDeployedProtocolTimelockRoles(
    DeploymentParams memory _params,
    ZkProtocolUpgradeGovernanceChecks.Deployment memory _deployment
  ) internal virtual returns (IGovernor) {
    return _migrateProtocolTimelockRoles(_params, _deployment, _deployer());
  }

  /// @notice Both configurations define the deployment params; the Era mainnet one supplies them.
  function _deploymentParams()
    internal
    view
    virtual
    override(ZkProtocolUpgradeDeploymentConfig, ZkProtocolUpgradeEraMainnetConfig)
    returns (DeploymentParams memory)
  {
    return ZkProtocolUpgradeEraMainnetConfig._deploymentParams();
  }
}
