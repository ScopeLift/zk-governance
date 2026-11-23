// SPDX-License-Identifier: MIT

// L1 integration suite reusing cases from
// l2-contracts/council/test/DeployZkProtocolUpgradeGovernance.t.sol at commit
// 5c666cfff9df834c351d49c48026b10632bc11e2. Exercises the L1 token, governor deployments, and fresh Protocol Timelock.

pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";
import {CouncilERC20} from "council-governance/CouncilERC20.sol";
import {ZkProtocolUpgradeCouncilGovernor} from "../src/ZkProtocolUpgradeCouncilGovernor.sol";
import {ZkProtocolUpgradeVetoGovernor} from "../src/ZkProtocolUpgradeVetoGovernor.sol";
import {DeployZkProtocolUpgradeGovernance} from "../script/DeployZkProtocolUpgradeGovernance.s.sol";
import {L1ProtocolUpgradeGovernanceConfig} from "../script/configs/L1ProtocolUpgradeGovernanceConfig.sol";
import {ZkProtocolUpgradeDeploymentConfig} from "../script/configs/ZkProtocolUpgradeDeploymentConfig.sol";

interface IL1TokenDeployment {
  function run() external;
  function token() external view returns (address);
}

interface IL1GovernorDeployment {
  function run() external;
  function deployer() external view returns (address);
  function supermajorityGovernor() external view returns (address);
  function overrideTimelock() external view returns (address);
  function tokenTimelock() external view returns (address);
}

contract DeployL1ProtocolUpgradeGovernanceHarness is
  DeployZkProtocolUpgradeGovernance,
  L1ProtocolUpgradeGovernanceConfig
{
  address internal immutable SUPERMAJORITY_GOVERNOR;
  TimelockController internal immutable OVERRIDE_TIMELOCK;
  address internal immutable SUPERMAJORITY_DEPLOYER;

  constructor(
    address _token,
    uint256 _chainId,
    address _supermajorityGovernor,
    address _overrideTimelock,
    address _supermajorityDeployer
  ) L1ProtocolUpgradeGovernanceConfig(_token, _chainId) {
    SUPERMAJORITY_GOVERNOR = _supermajorityGovernor;
    OVERRIDE_TIMELOCK = TimelockController(payable(_overrideTimelock));
    SUPERMAJORITY_DEPLOYER = _supermajorityDeployer;
  }

  function run() public override {
    DeployZkProtocolUpgradeGovernance.run();
  }

  function deploymentParams() external view returns (DeploymentParams memory) {
    return _deploymentParams();
  }

  function validateDeploymentParams(DeploymentParams memory _params) external view {
    _validateDeploymentParams(_params);
  }

  function _supermajorityGovernorContracts() internal view override returns (address, TimelockController) {
    return (SUPERMAJORITY_GOVERNOR, OVERRIDE_TIMELOCK);
  }

  function _supermajorityGovernorDeployer(address) internal view override returns (address) {
    return SUPERMAJORITY_DEPLOYER;
  }
}

// The v4 token and governor scripts are loaded from their real build artifacts so each project uses its own compiler.
abstract contract L1ProtocolUpgradeDeploymentTest is Test {
  string internal constant TOKEN_SCRIPT_ARTIFACT =
    "../governance/out/DeployL1ZkTokenLocalTestConfig.sol/DeployL1ZkTokenLocalTestConfig.json";
  string internal constant GOVERNOR_SCRIPT_ARTIFACT =
    "../governance/out/L1GovernorsDeployment.integration.t.sol/DeployL1GovernorsSimulation.json";

  address internal zkToken;
  IL1GovernorDeployment internal governors;

  function setUp() public virtual {
    _selectFork();
    IL1TokenDeployment _tokenScript = IL1TokenDeployment(
      deployCode(TOKEN_SCRIPT_ARTIFACT, abi.encode(block.chainid, makeAddr("token admin"), makeAddr("proxy owner")))
    );
    _tokenScript.run();
    zkToken = _tokenScript.token();
    governors = IL1GovernorDeployment(deployCode(GOVERNOR_SCRIPT_ARTIFACT, abi.encode(zkToken)));
    governors.run();
  }

  function test_MintsOneSeatToEachCouncilMemberAndHandsTheTokenToTheGovernanceAdmin() public {
    DeployL1ProtocolUpgradeGovernanceHarness _script = _runScript();
    ZkProtocolUpgradeDeploymentConfig.DeploymentParams memory _params = _script.deploymentParams();
    CouncilERC20 _councilToken = _script.councilToken();

    assertEq(_councilToken.name(), "ZKsync Protocol Upgrade Council Seat");
    assertEq(_councilToken.symbol(), "ZKPUC");
    assertEq(_councilToken.owner(), _params.governanceAdmin);
    assertEq(_councilToken.totalSupply(), _params.councilMembers.length * 1e18);
    for (uint256 _i = 0; _i < _params.councilMembers.length; _i += 1) {
      assertEq(_councilToken.balanceOf(_params.councilMembers[_i]), 1e18);
      assertEq(_councilToken.getVotes(_params.councilMembers[_i]), 1e18);
    }
    assertEq(_councilToken.balanceOf(governors.deployer()), 0);
  }

  function test_DeploysTheCouncilGovernorWiredToTheVetoGovernor() public {
    DeployL1ProtocolUpgradeGovernanceHarness _script = _runScript();
    ZkProtocolUpgradeCouncilGovernor _councilGovernor = _script.councilGovernor();

    assertEq(_councilGovernor.name(), "ZKsync Protocol Upgrade Council");
    assertEq(address(_councilGovernor.token()), address(_script.councilToken()));
    assertEq(_councilGovernor.QUORUM(), 1e18);
    assertEq(address(_councilGovernor.councilVetoGovernor()), address(_script.vetoGovernor()));
    assertEq(_councilGovernor.owner(), _script.deploymentParams().governanceAdmin);
    assertEq(_councilGovernor.votingDelay(), 1 days);
    assertEq(_councilGovernor.votingPeriod(), 3 days);
    assertEq(_councilGovernor.proposalThreshold(), 1e18);
  }

  function test_DeploysTheVetoGovernorWithTheZipParameters() public {
    DeployL1ProtocolUpgradeGovernanceHarness _script = _runScript();
    ZkProtocolUpgradeVetoGovernor _vetoGovernor = _script.vetoGovernor();
    ZkProtocolUpgradeDeploymentConfig.DeploymentParams memory _params = _script.deploymentParams();

    assertEq(_vetoGovernor.name(), "ZKsync Protocol Upgrade Veto Governor");
    assertEq(address(_vetoGovernor.token()), zkToken);
    assertEq(_vetoGovernor.CLOCK_MODE(), "mode=timestamp");
    assertEq(_vetoGovernor.COUNCIL(), address(_script.councilGovernor()));
    assertEq(_vetoGovernor.timelock(), address(_script.protocolTimelock()));
    assertEq(_vetoGovernor.owner(), _params.governanceAdmin);
    assertEq(_vetoGovernor.votingDelay(), 1 days);
    assertEq(_vetoGovernor.votingPeriod(), 7 days);
    assertEq(_vetoGovernor.proposalThreshold(), 0);
    assertEq(_vetoGovernor.vetoThreshold(_vetoGovernor.clock()), 630_000_000e18);
    assertEq(_vetoGovernor.votingPeriodExtension(), 2 days);
    assertEq(_vetoGovernor.minorVetoExtensionThresholdPct(), 50);
    assertEq(_vetoGovernor.vetoGuardian(), _params.vetoGovernorVetoGuardian);
    assertEq(_vetoGovernor.vetoOverrideRole(), governors.overrideTimelock());
    assertEq(_vetoGovernor.vetoOverrideDuration(), 14 days);
  }

  function test_HandsTheProtocolTimelockToTheVetoGovernorAndRemovesTheDeployersRoles() public {
    DeployL1ProtocolUpgradeGovernanceHarness _script = _runScript();
    TimelockController _timelock = _script.protocolTimelock();
    address _veto = address(_script.vetoGovernor());
    address _deployer = governors.deployer();

    assertNotEq(address(_timelock), governors.overrideTimelock());
    assertNotEq(address(_timelock), governors.tokenTimelock());
    assertEq(_timelock.getMinDelay(), _script.deploymentParams().protocolTimelockMinDelay);
    assertTrue(_timelock.hasRole(_timelock.DEFAULT_ADMIN_ROLE(), address(_timelock)));
    assertTrue(_timelock.hasRole(_timelock.PROPOSER_ROLE(), _veto));
    assertTrue(_timelock.hasRole(_timelock.CANCELLER_ROLE(), _veto));
    assertTrue(_timelock.hasRole(_timelock.EXECUTOR_ROLE(), _veto));
    assertFalse(_timelock.hasRole(_timelock.EXECUTOR_ROLE(), address(0)));
    assertFalse(_timelock.hasRole(_timelock.DEFAULT_ADMIN_ROLE(), _deployer));
    assertFalse(_timelock.hasRole(_timelock.PROPOSER_ROLE(), _deployer));
    assertFalse(_timelock.hasRole(_timelock.CANCELLER_ROLE(), _deployer));
    assertFalse(_timelock.hasRole(_timelock.EXECUTOR_ROLE(), _deployer));
  }

  function _selectFork() internal virtual {}

  function _deployScript(uint256 _chainId, address _overrideTimelock)
    internal
    returns (DeployL1ProtocolUpgradeGovernanceHarness _script)
  {
    _script = new DeployL1ProtocolUpgradeGovernanceHarness(
      zkToken, _chainId, governors.supermajorityGovernor(), _overrideTimelock, governors.deployer()
    );
    _script.disableLogging();
  }

  function _runScript() internal returns (DeployL1ProtocolUpgradeGovernanceHarness _script) {
    _script = _deployScript(block.chainid, governors.overrideTimelock());
    _script.run();
  }
}

contract L1ProtocolUpgradeDeploymentLocal is L1ProtocolUpgradeDeploymentTest {
  function test_RevertIf_TheVetoOverrideWindowCannotFitASupermajorityOverride() public {
    DeployL1ProtocolUpgradeGovernanceHarness _script = _deployScript(block.chainid, governors.overrideTimelock());
    ZkProtocolUpgradeDeploymentConfig.DeploymentParams memory _params = _script.deploymentParams();
    _params.vetoGovernorVetoOverrideDuration = 12 days;

    vm.expectRevert(
      "SupermajorityGovernorChecks: vetoGovernorVetoOverrideDuration is too short for a supermajority override"
    );
    _script.validateDeploymentParams(_params);
  }

  function test_RevertIf_TheOverrideTimelockBelongsToAnotherGovernor() public {
    DeployL1ProtocolUpgradeGovernanceHarness _script = _deployScript(block.chainid, governors.tokenTimelock());

    vm.expectRevert("SupermajorityGovernorChecks: the Supermajority Governor's timelock is not the override timelock");
    _script.run();
  }

  function test_RevertIf_TheConfigurationTargetsAnotherChain() public {
    DeployL1ProtocolUpgradeGovernanceHarness _script = _deployScript(block.chainid + 1, governors.overrideTimelock());

    vm.expectRevert("DeployZkProtocolUpgradeGovernance: wrong chain for the selected configuration");
    _script.run();
  }
}

contract L1ProtocolUpgradeDeploymentMainnetSimulation is L1ProtocolUpgradeDeploymentTest {
  function _selectFork() internal override {
    vm.createSelectFork(vm.envString("MAINNET_RPC_URL"), 26_284_066);
  }
}

contract L1ProtocolUpgradeDeploymentSepoliaSimulation is L1ProtocolUpgradeDeploymentTest {
  function _selectFork() internal override {
    vm.createSelectFork(vm.envString("SEPOLIA_RPC_URL"), 12_005_134);
  }
}
