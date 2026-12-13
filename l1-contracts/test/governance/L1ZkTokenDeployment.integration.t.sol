// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {
    TransparentUpgradeableProxy,
    ITransparentUpgradeableProxy
} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import {ProxyAdmin} from "@openzeppelin/contracts/proxy/transparent/ProxyAdmin.sol";
import {ERC1967Utils} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Utils.sol";
import {L1ZkToken} from "../../src/governance/L1ZkToken.sol";
import {DeployL1ZkToken} from "../../scripts/governance/DeployL1ZkToken.s.sol";
import {DeployL1ZkTokenMainnet} from "../../scripts/governance/DeployL1ZkTokenMainnet.s.sol";
import {DeployL1ZkTokenSepolia} from "../../scripts/governance/DeployL1ZkTokenSepolia.s.sol";
import {DeployL1ZkTokenLocalTestConfig} from "./helpers/DeployL1ZkTokenLocalTestConfig.sol";
import {DeployL1ZkTokenMainnetSimulationConfig} from "./helpers/DeployL1ZkTokenMainnetSimulationConfig.sol";
import {DeployL1ZkTokenSepoliaSimulationConfig} from "./helpers/DeployL1ZkTokenSepoliaSimulationConfig.sol";
import {MAINNET_FORK_BLOCK, SEPOLIA_FORK_BLOCK} from "../../council/test/utils/L1ForkBlocks.sol";
import {SIMULATION_TOKEN_ADMIN, SIMULATION_PROXY_UPGRADE_OWNER} from "./helpers/L1ZkTokenSimulationAddresses.sol";

abstract contract L1ZkTokenDeploymentTest is Test {
    struct SystemUnderTest {
        L1ZkToken implementation;
        L1ZkToken token;
        TransparentUpgradeableProxy proxy;
        ProxyAdmin proxyAdmin;
        address tokenAdmin;
        address proxyUpgradeOwner;
        address deployScript;
    }

    SystemUnderTest internal system;
    address internal minter = makeAddr("minter");
    address internal burner = makeAddr("burner");
    address internal holder = makeAddr("holder");
    address internal recipient = makeAddr("recipient");
    address internal outsider = makeAddr("outsider");

    function setUp() public virtual {
        _setUpNetwork();
        system = _fetchOrDeploySystem();
    }

    function test_DeploysAnAtomicallyInitializedProxyControlledByTheConfiguredAdministrators() public view {
        assertEq(address(system.token), address(system.proxy));
        assertEq(_readProxyAddressSlot(ERC1967Utils.IMPLEMENTATION_SLOT), address(system.implementation));
        assertEq(_readProxyAddressSlot(ERC1967Utils.ADMIN_SLOT), address(system.proxyAdmin));
        assertEq(system.proxyAdmin.owner(), system.proxyUpgradeOwner);

        assertTrue(system.token.hasRole(system.token.DEFAULT_ADMIN_ROLE(), system.tokenAdmin));
        assertTrue(system.token.hasRole(system.token.MINTER_ADMIN_ROLE(), system.tokenAdmin));
        assertTrue(system.token.hasRole(system.token.BURNER_ADMIN_ROLE(), system.tokenAdmin));
        assertEq(system.token.getRoleAdmin(system.token.MINTER_ROLE()), system.token.MINTER_ADMIN_ROLE());
        assertEq(system.token.getRoleAdmin(system.token.BURNER_ROLE()), system.token.BURNER_ADMIN_ROLE());

        _assertNoOperationalRoles(system.tokenAdmin);
        _assertNoOperationalRoles(system.proxyUpgradeOwner);
        _assertNoOperationalRoles(address(system.proxyAdmin));
        _assertNoOperationalRoles(address(system.implementation));
        _assertNoOperationalRoles(address(system.proxy));
        _assertNoOperationalRoles(system.deployScript);
        _assertNoOperationalRoles(address(this));
        _assertNoOperationalRoles(msg.sender);
        _assertNoOperationalRoles(minter);
        _assertNoOperationalRoles(burner);
    }

    function test_ExposesTheL1TokenConfigurationThroughTheTransparentProxy() public view {
        assertEq(system.token.name(), "ZKsync");
        assertEq(system.token.symbol(), "ZK");
        assertEq(system.token.decimals(), 18);
        assertEq(system.token.totalSupply(), 0);
        assertEq(system.token.maxSupply(), 21_000_000_000e18);
        assertEq(system.token.clock(), uint48(block.timestamp));
        assertEq(system.token.CLOCK_MODE(), "mode=timestamp");

        bytes32 _expectedDomainSeparator = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256("ZKsync"),
                keccak256("1"),
                block.chainid,
                address(system.proxy)
            )
        );
        assertEq(system.token.DOMAIN_SEPARATOR(), _expectedDomainSeparator);
        assertTrue(system.token.DOMAIN_SEPARATOR() != system.implementation.DOMAIN_SEPARATOR());
    }

    function test_RejectsEveryInitializationPathAfterTheProxyConstructorCompletes() public {
        _assertEveryInitializerIsLocked(system.token);
        _assertEveryInitializerIsLocked(system.implementation);

        assertEq(system.token.totalSupply(), 0);
        assertTrue(system.token.hasRole(system.token.DEFAULT_ADMIN_ROLE(), system.tokenAdmin));
        assertFalse(system.token.hasRole(system.token.DEFAULT_ADMIN_ROLE(), outsider));
        assertEq(system.proxyAdmin.owner(), system.proxyUpgradeOwner);
    }

    function test_TracksTimestampVotingCheckpointsAsAuthorizedMintsAreTransferredBetweenDelegates() public {
        uint256 _mintAmount = 1_000e18;
        uint256 _transferAmount = 250e18;
        bytes32 _minterRole = system.token.MINTER_ROLE();

        // Only the token administrator can authorize the minter through the proxy.
        _expectMissingRole(outsider, system.token.MINTER_ADMIN_ROLE());
        vm.prank(outsider);
        system.token.grantRole(_minterRole, minter);
        _grantRoleAsTokenAdministrator(_minterRole, minter);

        _expectMissingRole(outsider, _minterRole);
        vm.prank(outsider);
        system.token.mint(holder, _mintAmount);
        vm.prank(minter);
        system.token.mint(holder, _mintAmount);

        // Holders activate votes, then move part of the balance to another delegate.
        assertEq(system.token.getVotes(holder), 0);
        vm.prank(holder);
        system.token.delegate(holder);
        vm.prank(recipient);
        system.token.delegate(recipient);
        uint256 _mintTimestamp = vm.getBlockTimestamp();
        vm.warp(_mintTimestamp + 1);
        vm.prank(holder);
        system.token.transfer(recipient, _transferAmount);
        uint256 _transferTimestamp = vm.getBlockTimestamp();
        vm.warp(_transferTimestamp + 1);

        assertEq(system.token.balanceOf(holder), _mintAmount - _transferAmount);
        assertEq(system.token.balanceOf(recipient), _transferAmount);
        assertEq(system.token.totalSupply(), _mintAmount);
        assertEq(system.token.getVotes(holder), _mintAmount - _transferAmount);
        assertEq(system.token.getVotes(recipient), _transferAmount);
        assertEq(system.token.getPastVotes(holder, _mintTimestamp), _mintAmount);
        assertEq(system.token.getPastVotes(recipient, _mintTimestamp), 0);
        assertEq(system.token.getPastVotes(holder, _transferTimestamp), _mintAmount - _transferAmount);
        assertEq(system.token.getPastVotes(recipient, _transferTimestamp), _transferAmount);
        assertEq(system.token.getPastTotalSupply(_mintTimestamp), _mintAmount);
        assertEq(system.token.checkpoints(holder, 0).fromBlock, _mintTimestamp);
        assertEq(system.token.checkpoints(holder, 1).fromBlock, _transferTimestamp);
        assertEq(_readProxyAddressSlot(ERC1967Utils.IMPLEMENTATION_SLOT), address(system.implementation));

        // Revoking the operational role immediately stops further issuance.
        vm.prank(system.tokenAdmin);
        system.token.revokeRole(_minterRole, minter);
        _expectMissingRole(minter, _minterRole);
        vm.prank(minter);
        system.token.mint(holder, 1);
    }

    function test_RestrictsBurningAnotherHoldersBalanceToTheConfiguredBurner() public {
        uint256 _mintAmount = 1_000e18;
        uint256 _burnAmount = 200e18;
        bytes32 _burnerRole = system.token.BURNER_ROLE();
        _grantRoleAsTokenAdministrator(system.token.MINTER_ROLE(), minter);
        vm.prank(minter);
        system.token.mint(holder, _mintAmount);
        vm.prank(holder);
        system.token.delegate(holder);

        _expectMissingRole(outsider, system.token.BURNER_ADMIN_ROLE());
        vm.prank(outsider);
        system.token.grantRole(_burnerRole, burner);
        _grantRoleAsTokenAdministrator(_burnerRole, burner);

        _expectMissingRole(outsider, _burnerRole);
        vm.prank(outsider);
        system.token.burnFrom(holder, _burnAmount);
        vm.prank(burner);
        system.token.burnFrom(holder, _burnAmount);

        assertEq(system.token.balanceOf(holder), _mintAmount - _burnAmount);
        assertEq(system.token.totalSupply(), _mintAmount - _burnAmount);
        assertEq(system.token.getVotes(holder), _mintAmount - _burnAmount);
        assertEq(system.proxyAdmin.owner(), system.proxyUpgradeOwner);
    }

    function test_EnforcesTheSupplyCapForAnAuthorizedMinterThroughTheProxy() public {
        _grantRoleAsTokenAdministrator(system.token.MINTER_ROLE(), minter);
        uint256 _supplyCap = system.token.maxSupply();
        vm.prank(minter);
        system.token.mint(holder, _supplyCap);

        vm.expectRevert("ERC20Votes: total supply risks overflowing votes");
        vm.prank(minter);
        system.token.mint(holder, 1);
        assertEq(system.token.totalSupply(), _supplyCap);
        assertEq(system.token.balanceOf(holder), _supplyCap);
        assertEq(_readProxyAddressSlot(ERC1967Utils.IMPLEMENTATION_SLOT), address(system.implementation));
    }

    function test_OnlyTheProxyUpgradeOwnerCanReplaceTheImplementationWithoutLosingTokenState() public {
        _grantRoleAsTokenAdministrator(system.token.MINTER_ROLE(), minter);
        vm.prank(minter);
        system.token.mint(holder, 1_000e18);
        vm.prank(holder);
        system.token.delegate(holder);
        bytes32 _domainSeparator = system.token.DOMAIN_SEPARATOR();
        L1ZkToken _replacementImplementation = new L1ZkToken();
        ITransparentUpgradeableProxy _proxy = ITransparentUpgradeableProxy(address(system.proxy));

        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, outsider));
        vm.prank(outsider);
        system.proxyAdmin.upgradeAndCall(_proxy, address(_replacementImplementation), "");

        // The owner must go through ProxyAdmin; a direct proxy call is delegated to the token.
        vm.expectRevert();
        vm.prank(system.proxyUpgradeOwner);
        _proxy.upgradeToAndCall(address(_replacementImplementation), "");

        vm.prank(system.proxyUpgradeOwner);
        system.proxyAdmin.upgradeAndCall(_proxy, address(_replacementImplementation), "");

        assertEq(_readProxyAddressSlot(ERC1967Utils.IMPLEMENTATION_SLOT), address(_replacementImplementation));
        assertEq(_readProxyAddressSlot(ERC1967Utils.ADMIN_SLOT), address(system.proxyAdmin));
        assertEq(system.proxyAdmin.owner(), system.proxyUpgradeOwner);
        assertEq(system.token.balanceOf(holder), 1_000e18);
        assertEq(system.token.totalSupply(), 1_000e18);
        assertEq(system.token.getVotes(holder), 1_000e18);
        assertTrue(system.token.hasRole(system.token.MINTER_ROLE(), minter));
        assertEq(system.token.DOMAIN_SEPARATOR(), _domainSeparator);
        _assertEveryInitializerIsLocked(system.token);
        _assertEveryInitializerIsLocked(_replacementImplementation);
    }

    function _readProxyAddressSlot(bytes32 _slot) internal view returns (address) {
        return address(uint160(uint256(vm.load(address(system.proxy), _slot))));
    }

    function _assertNoOperationalRoles(address _account) internal view {
        assertFalse(system.token.hasRole(system.token.MINTER_ROLE(), _account));
        assertFalse(system.token.hasRole(system.token.BURNER_ROLE(), _account));
    }

    function _setUpNetwork() internal virtual;

    function _fetchOrDeploySystem() internal virtual returns (SystemUnderTest memory);

    function _deployAndReadSystem(DeployL1ZkToken _deploy, address _tokenAdmin, address _proxyUpgradeOwner)
        internal
        returns (SystemUnderTest memory)
    {
        _deploy.run();
        return SystemUnderTest({
            implementation: _deploy.implementation(),
            token: _deploy.token(),
            proxy: _deploy.proxy(),
            proxyAdmin: _deploy.proxyAdmin(),
            tokenAdmin: _tokenAdmin,
            proxyUpgradeOwner: _proxyUpgradeOwner,
            deployScript: address(_deploy)
        });
    }

    function _assertEveryInitializerIsLocked(L1ZkToken _token) internal {
        vm.expectRevert(L1ZkToken.L1ZkToken__AlreadyInitialized.selector);
        vm.prank(outsider);
        _token.initializeL1(outsider);
        vm.expectRevert("Initializable: contract is already initialized");
        vm.prank(outsider);
        _token.initialize(outsider, outsider, 1e18);
        vm.expectRevert("Initializable: contract is already initialized");
        vm.prank(outsider);
        _token.initializeV2();
    }

    function _grantRoleAsTokenAdministrator(bytes32 _role, address _account) internal {
        vm.prank(system.tokenAdmin);
        system.token.grantRole(_role, _account);
    }

    function _expectMissingRole(address _account, bytes32 _role) internal {
        vm.expectRevert(
            bytes(
                string.concat(
                    "AccessControl: account ",
                    Strings.toHexString(uint160(_account), 20),
                    " is missing role ",
                    Strings.toHexString(uint256(_role), 32)
                )
            )
        );
    }
}

contract L1ZkTokenDeploymentLocal is L1ZkTokenDeploymentTest {
    function test_RevertIf_MainnetAdministratorsHaveNotBeenConfigured() public {
        vm.chainId(1);
        DeployL1ZkTokenMainnet _deploy = new DeployL1ZkTokenMainnet();
        vm.expectRevert("DeployL1ZkToken: tokenAdmin is zero; replace the placeholder with the approved administrator");
        _deploy.run();
    }

    function test_RevertIf_SepoliaAdministratorsHaveNotBeenConfigured() public {
        vm.chainId(11_155_111);
        DeployL1ZkTokenSepolia _deploy = new DeployL1ZkTokenSepolia();
        vm.expectRevert("DeployL1ZkToken: tokenAdmin is zero; replace the placeholder with the approved administrator");
        _deploy.run();
    }

    function test_RevertIf_TheScriptIsRunOnTheWrongChain() public {
        DeployL1ZkTokenLocalTestConfig _deploy = new DeployL1ZkTokenLocalTestConfig(
            block.chainid + 1, SIMULATION_TOKEN_ADMIN, SIMULATION_PROXY_UPGRADE_OWNER
        );
        vm.expectRevert("DeployL1ZkToken: wrong chain; select the RPC for the configured network");
        _deploy.run();
    }

    function test_RevertIf_TheTokenAdministratorIsZero() public {
        DeployL1ZkTokenLocalTestConfig _deploy =
            new DeployL1ZkTokenLocalTestConfig(block.chainid, address(0), SIMULATION_PROXY_UPGRADE_OWNER);
        vm.expectRevert("DeployL1ZkToken: tokenAdmin is zero; replace the placeholder with the approved administrator");
        _deploy.run();
    }

    function test_RevertIf_TheProxyUpgradeOwnerIsZero() public {
        DeployL1ZkTokenLocalTestConfig _deploy =
            new DeployL1ZkTokenLocalTestConfig(block.chainid, SIMULATION_TOKEN_ADMIN, address(0));
        vm.expectRevert("DeployL1ZkToken: proxyUpgradeOwner is zero; replace the placeholder with the approved owner");
        _deploy.run();
    }

    function _setUpNetwork() internal override {
        // Exercise the same deployment mechanics without a fork.
    }

    function _fetchOrDeploySystem() internal override returns (SystemUnderTest memory) {
        address _tokenAdmin = makeAddr("localTokenAdmin");
        address _proxyUpgradeOwner = makeAddr("localProxyUpgradeOwner");
        DeployL1ZkTokenLocalTestConfig _deploy =
            new DeployL1ZkTokenLocalTestConfig(block.chainid, _tokenAdmin, _proxyUpgradeOwner);
        return _deployAndReadSystem(_deploy, _tokenAdmin, _proxyUpgradeOwner);
    }
}

contract L1ZkTokenDeploymentMainnetSimulation is L1ZkTokenDeploymentTest {
    function _setUpNetwork() internal override {
        vm.createSelectFork("mainnet", MAINNET_FORK_BLOCK);
    }

    function _fetchOrDeploySystem() internal override returns (SystemUnderTest memory) {
        DeployL1ZkTokenMainnetSimulationConfig _deploy = new DeployL1ZkTokenMainnetSimulationConfig();
        return _deployAndReadSystem(_deploy, SIMULATION_TOKEN_ADMIN, SIMULATION_PROXY_UPGRADE_OWNER);
    }
}

contract L1ZkTokenDeploymentSepoliaSimulation is L1ZkTokenDeploymentTest {
    function _setUpNetwork() internal override {
        vm.createSelectFork("sepolia", SEPOLIA_FORK_BLOCK);
    }

    function _fetchOrDeploySystem() internal override returns (SystemUnderTest memory) {
        DeployL1ZkTokenSepoliaSimulationConfig _deploy = new DeployL1ZkTokenSepoliaSimulationConfig();
        return _deployAndReadSystem(_deploy, SIMULATION_TOKEN_ADMIN, SIMULATION_PROXY_UPGRADE_OWNER);
    }
}
