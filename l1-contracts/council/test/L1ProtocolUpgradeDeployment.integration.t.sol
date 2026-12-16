// SPDX-License-Identifier: MIT

// L1 integration suite reusing cases from
// l2-contracts/council/test/DeployZkProtocolUpgradeGovernance.t.sol at commit
// 5c666cfff9df834c351d49c48026b10632bc11e2. Exercises the L1 token, governor deployments, and fresh Protocol Timelock.

pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";
import {IERC6372} from "@openzeppelin/contracts/interfaces/IERC6372.sol";
import {ERC1967Utils} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Utils.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {CouncilERC20} from "council-governance/CouncilERC20.sol";
import {MAINNET_FORK_BLOCK, SEPOLIA_FORK_BLOCK} from "./utils/L1ForkBlocks.sol";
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
  address internal immutable L1_ZK_TOKEN;
  uint256 internal immutable CHAIN_ID;
  address internal immutable SUPERMAJORITY_GOVERNOR;
  TimelockController internal immutable OVERRIDE_TIMELOCK;
  address internal immutable SUPERMAJORITY_DEPLOYER;

  constructor(
    address _token,
    uint256 _chainId,
    address _supermajorityGovernor,
    address _overrideTimelock,
    address _supermajorityDeployer
  ) {
    L1_ZK_TOKEN = _token;
    CHAIN_ID = _chainId;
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

  function _deploymentParams() internal view override returns (DeploymentParams memory) {
    address[] memory _members = new address[](2);
    _members[0] = vm.addr(uint256(keccak256("council member 1")));
    _members[1] = vm.addr(uint256(keccak256("council member 2")));
    return _governanceParams(
      CHAIN_ID,
      L1_ZK_TOKEN,
      vm.addr(uint256(keccak256("governance admin"))),
      vm.addr(uint256(keccak256("foundation veto guardian"))),
      _members
    );
  }

  function validateDeploymentParams(DeploymentParams memory _params) external view {
    _validateDeploymentParams(_params);
  }

  function validateDeployer(DeploymentParams memory _params, address _deployer) external pure {
    _validateDeployer(_params, _deployer);
  }

  function validateProtocolTimelock(address _deployer) external view {
    Deployment memory _deployment;
    _deployment.protocolTimelock = protocolTimelock;
    _deployment.vetoGovernor = vetoGovernor;
    _validateProtocolTimelock(_deploymentParams(), _deployment, _deployer);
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
    "../governance/out/L1GovernorsLocal.sol/DeployL1GovernorsSimulation.json";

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
    assertEq(_councilGovernor.QUORUM(), 2e18);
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
    assertEq(_vetoGovernor.votingPeriod(), 5 days);
    assertEq(_vetoGovernor.proposalThreshold(), 0);
    assertEq(_vetoGovernor.vetoThreshold(_vetoGovernor.clock()), 630_000_000e18);
    assertEq(_vetoGovernor.votingPeriodExtension(), 4 days);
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
  string internal constant DEPLOYER_IS_ADMIN_OR_GUARDIAN_ERROR =
    "DeployZkProtocolUpgradeGovernance: the deployer cannot be the governance admin or veto guardian";
  string internal constant INVALID_TOKEN_PROXY_ERROR =
    "DeployZkProtocolUpgradeGovernance: expected an initialized timestamp-based L1ZkToken proxy";
  string internal constant INVALID_PROTOCOL_TIMELOCK_ERROR =
    "ZkProtocolUpgradeGovernanceChecks: Protocol Timelock delay or Veto Governor roles are incorrect";

  function testFuzz_RevertIf_TheCouncilQuorumExceedsTheRoster(uint256 _quorumSeats) public {
    DeployL1ProtocolUpgradeGovernanceHarness _script = _deployScript(block.chainid, governors.overrideTimelock());
    ZkProtocolUpgradeDeploymentConfig.DeploymentParams memory _params = _script.deploymentParams();
    _params.councilGovernorQuorumSeats = _bound(_quorumSeats, _params.councilMembers.length + 1, type(uint256).max);
    vm.expectRevert(
      "DeployZkProtocolUpgradeGovernance: councilGovernorQuorumSeats is above the member count; no proposal could pass"
    );
    _script.validateDeploymentParams(_params);
  }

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

  function test_RevertIf_TheDeployerIsTheGovernanceAdmin() public {
    DeployL1ProtocolUpgradeGovernanceHarness _script = _deployScript(block.chainid, governors.overrideTimelock());
    ZkProtocolUpgradeDeploymentConfig.DeploymentParams memory _params = _script.deploymentParams();

    vm.expectRevert(bytes(DEPLOYER_IS_ADMIN_OR_GUARDIAN_ERROR));
    _script.validateDeployer(_params, _params.governanceAdmin);
  }

  function test_RevertIf_TheDeployerIsTheVetoGuardian() public {
    DeployL1ProtocolUpgradeGovernanceHarness _script = _deployScript(block.chainid, governors.overrideTimelock());
    ZkProtocolUpgradeDeploymentConfig.DeploymentParams memory _params = _script.deploymentParams();

    vm.expectRevert(bytes(DEPLOYER_IS_ADMIN_OR_GUARDIAN_ERROR));
    _script.validateDeployer(_params, _params.vetoGovernorVetoGuardian);
  }

  function test_RevertIf_TheDeployerHoldsACouncilSeat() public {
    DeployL1ProtocolUpgradeGovernanceHarness _script = _deployScript(block.chainid, governors.overrideTimelock());
    ZkProtocolUpgradeDeploymentConfig.DeploymentParams memory _params = _script.deploymentParams();

    for (uint256 _i = 0; _i < _params.councilMembers.length; _i += 1) {
      vm.expectRevert("DeployZkProtocolUpgradeGovernance: the deployer cannot hold a council seat");
      _script.validateDeployer(_params, _params.councilMembers[_i]);
    }
  }

  function test_RevertIf_TheL1TokenProxyHasNoImplementationCode() public {
    // Keep the token responses valid so only the implementation check can cause the revert.
    vm.mockCall(zkToken, abi.encodeCall(IERC20Metadata.name, ()), abi.encode(IERC20Metadata(zkToken).name()));
    vm.mockCall(zkToken, abi.encodeCall(IERC6372.CLOCK_MODE, ()), abi.encode(IERC6372(zkToken).CLOCK_MODE()));
    vm.mockCall(zkToken, abi.encodeCall(IERC6372.clock, ()), abi.encode(IERC6372(zkToken).clock()));
    vm.store(zkToken, ERC1967Utils.IMPLEMENTATION_SLOT, bytes32(0));

    _expectInvalidTokenProxyRevert();
  }

  function test_RevertIf_TheL1TokenProxyHasTheWrongName() public {
    vm.mockCall(zkToken, abi.encodeCall(IERC20Metadata.name, ()), abi.encode("Other token"));

    _expectInvalidTokenProxyRevert();
  }

  function test_RevertIf_TheL1TokenProxyUsesABlockNumberClock() public {
    vm.mockCall(zkToken, abi.encodeCall(IERC6372.CLOCK_MODE, ()), abi.encode("mode=blocknumber&from=default"));

    _expectInvalidTokenProxyRevert();
  }

  function test_RevertIf_TheL1TokenProxyClockDisagreesWithTheBlockTimestamp() public {
    vm.mockCall(zkToken, abi.encodeCall(IERC6372.clock, ()), abi.encode(uint48(block.timestamp + 1)));

    _expectInvalidTokenProxyRevert();
  }

  function test_RevertIf_TheProtocolTimelockDelayIsIncorrect() public {
    DeployL1ProtocolUpgradeGovernanceHarness _script = _runScript();
    TimelockController _timelock = _script.protocolTimelock();
    address _deployer = governors.deployer();
    uint256 _newDelay = _timelock.getMinDelay() + 1;

    vm.prank(address(_timelock));
    _timelock.updateDelay(_newDelay);

    vm.expectRevert(bytes(INVALID_PROTOCOL_TIMELOCK_ERROR));
    _script.validateProtocolTimelock(_deployer);
  }

  function test_RevertIf_TheProtocolTimelockIsNotSelfAdministered() public {
    DeployL1ProtocolUpgradeGovernanceHarness _script = _runScript();
    TimelockController _timelock = _script.protocolTimelock();
    address _deployer = governors.deployer();
    bytes32 _adminRole = _timelock.DEFAULT_ADMIN_ROLE();

    vm.prank(address(_timelock));
    _timelock.renounceRole(_adminRole, address(_timelock));

    vm.expectRevert(bytes(INVALID_PROTOCOL_TIMELOCK_ERROR));
    _script.validateProtocolTimelock(_deployer);
  }

  function test_RevertIf_TheVetoGovernorLacksAProtocolTimelockRole() public {
    DeployL1ProtocolUpgradeGovernanceHarness _script = _runScript();
    TimelockController _timelock = _script.protocolTimelock();
    address _vetoGovernor = address(_script.vetoGovernor());
    address _deployer = governors.deployer();
    bytes32[3] memory _roles = [_timelock.PROPOSER_ROLE(), _timelock.CANCELLER_ROLE(), _timelock.EXECUTOR_ROLE()];

    for (uint256 _i = 0; _i < _roles.length; _i += 1) {
      vm.prank(address(_timelock));
      _timelock.revokeRole(_roles[_i], _vetoGovernor);

      vm.expectRevert(bytes(INVALID_PROTOCOL_TIMELOCK_ERROR));
      _script.validateProtocolTimelock(_deployer);

      vm.prank(address(_timelock));
      _timelock.grantRole(_roles[_i], _vetoGovernor);
    }
  }

  function test_RevertIf_TheProtocolTimelockExecutorRoleIsOpen() public {
    DeployL1ProtocolUpgradeGovernanceHarness _script = _runScript();
    TimelockController _timelock = _script.protocolTimelock();
    address _deployer = governors.deployer();
    bytes32 _executorRole = _timelock.EXECUTOR_ROLE();

    vm.prank(address(_timelock));
    _timelock.grantRole(_executorRole, address(0));

    vm.expectRevert(bytes(INVALID_PROTOCOL_TIMELOCK_ERROR));
    _script.validateProtocolTimelock(_deployer);
  }

  function test_RevertIf_TheDeployerRetainsAProtocolTimelockRole() public {
    DeployL1ProtocolUpgradeGovernanceHarness _script = _runScript();
    TimelockController _timelock = _script.protocolTimelock();
    address _deployer = governors.deployer();
    bytes32[4] memory _roles = [
      _timelock.DEFAULT_ADMIN_ROLE(), _timelock.PROPOSER_ROLE(), _timelock.CANCELLER_ROLE(), _timelock.EXECUTOR_ROLE()
    ];

    for (uint256 _i = 0; _i < _roles.length; _i += 1) {
      vm.prank(address(_timelock));
      _timelock.grantRole(_roles[_i], _deployer);

      vm.expectRevert("ZkProtocolUpgradeGovernanceChecks: deployer retained a Protocol Timelock role");
      _script.validateProtocolTimelock(_deployer);

      vm.prank(address(_timelock));
      _timelock.revokeRole(_roles[_i], _deployer);
    }
  }

  function test_CheckVerifiesAFreshDeployment() public {
    DeployL1ProtocolUpgradeGovernanceHarness _deployment = _runScript();
    DeployL1ProtocolUpgradeGovernanceHarness _checker = _deployScript(block.chainid, governors.overrideTimelock());
    address _protocolTimelock = address(_deployment.protocolTimelock());

    vm.setEnv("DEPLOYER", vm.toString(governors.deployer()));
    vm.setEnv("COUNCIL_TOKEN", vm.toString(address(_deployment.councilToken())));
    vm.setEnv("COUNCIL_GOVERNOR", vm.toString(address(_deployment.councilGovernor())));
    vm.setEnv("VETO_GOVERNOR", vm.toString(address(_deployment.vetoGovernor())));
    vm.setEnv("PROTOCOL_TIMELOCK", vm.toString(_protocolTimelock));
    vm.setEnv("SUPERMAJORITY_GOVERNOR", vm.toString(governors.supermajorityGovernor()));
    vm.setEnv("OVERRIDE_TIMELOCK", vm.toString(governors.overrideTimelock()));

    vm.expectCall(_protocolTimelock, abi.encodeCall(TimelockController.getMinDelay, ()));
    _checker.check();
  }

  function _expectInvalidTokenProxyRevert() internal {
    DeployL1ProtocolUpgradeGovernanceHarness _script = _deployScript(block.chainid, governors.overrideTimelock());
    ZkProtocolUpgradeDeploymentConfig.DeploymentParams memory _params = _script.deploymentParams();

    vm.expectRevert(bytes(INVALID_TOKEN_PROXY_ERROR));
    _script.validateDeploymentParams(_params);
  }
}

contract L1ProtocolUpgradeDeploymentMainnetSimulation is L1ProtocolUpgradeDeploymentTest {
  function _selectFork() internal override {
    vm.createSelectFork(vm.envString("MAINNET_RPC_URL"), MAINNET_FORK_BLOCK);
  }
}

contract L1ProtocolUpgradeDeploymentSepoliaSimulation is L1ProtocolUpgradeDeploymentTest {
  function _selectFork() internal override {
    vm.createSelectFork(vm.envString("SEPOLIA_RPC_URL"), SEPOLIA_FORK_BLOCK);
  }
}
