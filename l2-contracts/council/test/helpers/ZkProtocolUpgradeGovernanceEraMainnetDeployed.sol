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
  address internal constant ERA_MAINNET_DEPLOYER = 0x9A490193dE0121C1afB85f8b68e4f93Ac72566e4;

  /// @notice Live Era mainnet contracts deployed by `DeploySupermajorityGovernorEraMainnet`.
  address internal constant DEPLOYED_OVERRIDE_TIMELOCK = 0x6cAc340734e64eEC8dDD94834cf5Ac2e939795e9;
  address internal constant DEPLOYED_SUPERMAJORITY_GOVERNOR = 0x63bB1679b55c9EDdC897869347b81E043328d3a0;

  /// @notice Live Era mainnet contracts deployed by `DeployZkProtocolUpgradeGovernanceEraMainnet`.
  address internal constant DEPLOYED_COUNCIL_TOKEN = 0x601DDb3303Ee8957E68193bdaE723d10178C56DC;
  address internal constant DEPLOYED_COUNCIL_GOVERNOR = 0x9CCDdF2e65ec312b82d7590c847bB08267676382;
  address internal constant DEPLOYED_VETO_GOVERNOR = 0x72Ae9823e36977781b9B2Ec02A8D278E4A64da4d;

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
    IGovernor _protocolGovernor = _migrateProtocolTimelockRoles(_params, _deployment, _deployer());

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
