// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {L1ZkToken} from "../../src/governance/L1ZkToken.sol";

contract L1ZkTokenTest is Test {
    L1ZkToken internal implementation;
    L1ZkToken internal token;
    address internal admin = makeAddr("Admin");
    address internal adapter = makeAddr("Adapter");
    address internal holder = makeAddr("Holder");

    function setUp() public virtual {
        implementation = new L1ZkToken();
        token = _deployInitializedToken(admin);
    }

    function _deployInitializedToken(address _admin) internal returns (L1ZkToken) {
        bytes memory _initializer = abi.encodeCall(L1ZkToken.initializeL1, (_admin));
        return L1ZkToken(address(new ERC1967Proxy(address(implementation), _initializer)));
    }

    function _grantAdapterMintingAuthority() internal {
        bytes32 _minterRole = token.MINTER_ROLE();
        vm.prank(admin);
        token.grantRole(_minterRole, adapter);
    }

    function _mintTokensToHolder(uint256 _amount) internal {
        vm.prank(adapter);
        token.mint(holder, _amount);
    }

    function _boundToTokenSupplyCap(uint256 _amount) internal view returns (uint256) {
        return _bound(_amount, 1, token.maxSupply());
    }
}

contract Initialize is L1ZkTokenTest {
    function test_InitializesTheTokenWithTheCorrectConfiguration() public view {
        assertEq(token.name(), "ZKsync");
        assertEq(token.symbol(), "ZK");
        assertEq(token.totalSupply(), 0);
    }

    function testFuzz_AssignsAllAdministratorRolesToTheChosenAdministrator(address _admin) public {
        vm.assume(_admin != address(0));
        L1ZkToken _token = _deployInitializedToken(_admin);
        assertTrue(_token.hasRole(_token.DEFAULT_ADMIN_ROLE(), _admin));
        assertTrue(_token.hasRole(_token.MINTER_ADMIN_ROLE(), _admin));
        assertTrue(_token.hasRole(_token.BURNER_ADMIN_ROLE(), _admin));
    }

    function test_AssignsTheMinterRoleToTheMinterAdministrator() public view {
        assertEq(token.getRoleAdmin(token.MINTER_ROLE()), token.MINTER_ADMIN_ROLE());
    }

    function test_AssignsTheBurnerRoleToTheBurnerAdministrator() public view {
        assertEq(token.getRoleAdmin(token.BURNER_ROLE()), token.BURNER_ADMIN_ROLE());
    }

    function testFuzz_DoesNotGrantTheMinterRoleToTheAdministrator(address _admin) public {
        vm.assume(_admin != address(0));
        L1ZkToken _token = _deployInitializedToken(_admin);
        assertFalse(_token.hasRole(_token.MINTER_ROLE(), _admin));
    }

    function testFuzz_DoesNotGrantTheBurnerRoleToTheAdministrator(address _admin) public {
        vm.assume(_admin != address(0));
        L1ZkToken _token = _deployInitializedToken(_admin);
        assertFalse(_token.hasRole(_token.BURNER_ROLE(), _admin));
    }

    function test_RevertIf_TheAdministratorIsTheZeroAddress() public {
        vm.expectRevert(L1ZkToken.L1ZkToken__InvalidAdmin.selector);
        _deployInitializedToken(address(0));
    }

    function testFuzz_RevertIf_TheImplementationIsInitialized(address _admin) public {
        vm.expectRevert(L1ZkToken.L1ZkToken__AlreadyInitialized.selector);
        implementation.initializeL1(_admin);
    }

    function testFuzz_RevertIf_TheProxyIsInitializedTwice(address _admin) public {
        vm.expectRevert(L1ZkToken.L1ZkToken__AlreadyInitialized.selector);
        token.initializeL1(_admin);
    }

    function testFuzz_RevertIf_TheProxyWasInitializedWithTheInheritedV1Initializer(address _newAdmin) public {
        vm.assume(_newAdmin != address(0));
        L1ZkToken _token = _deployTokenWithInheritedV1Initializer();

        vm.expectRevert(L1ZkToken.L1ZkToken__AlreadyInitialized.selector);
        vm.prank(_newAdmin);
        _token.initializeL1(_newAdmin);
    }

    function testFuzz_RevertIf_TheProxyWasInitializedWithTheInheritedV2Initializer(address _newAdmin) public {
        vm.assume(_newAdmin != address(0));
        L1ZkToken _token = L1ZkToken(address(new ERC1967Proxy(address(implementation), "")));
        _token.initializeV2();

        vm.expectRevert(L1ZkToken.L1ZkToken__AlreadyInitialized.selector);
        vm.prank(_newAdmin);
        _token.initializeL1(_newAdmin);
    }

    function testFuzz_RevertIf_TheProxyWasInitializedWithBothInheritedInitializers(address _newAdmin) public {
        vm.assume(_newAdmin != address(0));
        L1ZkToken _token = _deployTokenWithInheritedV1Initializer();
        _token.initializeV2();

        vm.expectRevert(L1ZkToken.L1ZkToken__AlreadyInitialized.selector);
        vm.prank(_newAdmin);
        _token.initializeL1(_newAdmin);
    }

    function testFuzz_RevertIf_TheImplementationIsInitializedWithTheInheritedV1Initializer(
        address _admin,
        address _mintReceiver,
        uint256 _mintAmount
    ) public {
        vm.expectRevert("Initializable: contract is already initialized");
        implementation.initialize(_admin, _mintReceiver, _mintAmount);
    }

    function testFuzz_RevertIf_TheProxyIsInitializedWithTheInheritedV1Initializer(
        address _admin,
        address _mintReceiver,
        uint256 _mintAmount
    ) public {
        vm.expectRevert("Initializable: contract is already initialized");
        token.initialize(_admin, _mintReceiver, _mintAmount);
    }

    function _deployTokenWithInheritedV1Initializer() internal returns (L1ZkToken) {
        return L1ZkToken(
            address(
                new ERC1967Proxy(
                    address(implementation),
                    abi.encodeWithSignature("initialize(address,address,uint256)", admin, holder, 1e18)
                )
            )
        );
    }
}

contract InitializeV2 is L1ZkTokenTest {
    function test_RevertIf_TheImplementationIsReinitialized() public {
        vm.expectRevert("Initializable: contract is already initialized");
        implementation.initializeV2();
    }

    function test_RevertIf_TheProxyIsReinitialized() public {
        vm.expectRevert("Initializable: contract is already initialized");
        token.initializeV2();
    }
}

contract Mint is L1ZkTokenTest {
    function testFuzz_CreditsTheHolderWithTokensMintedByTheAuthorizedAdapter(uint256 _amount) public {
        _amount = _boundToTokenSupplyCap(_amount);
        _grantAdapterMintingAuthority();
        _mintTokensToHolder(_amount);
        assertEq(token.balanceOf(holder), _amount);
    }

    function testFuzz_IncreasesTotalSupplyByTheMintedAmount(uint256 _amount) public {
        _amount = _boundToTokenSupplyCap(_amount);
        _grantAdapterMintingAuthority();
        _mintTokensToHolder(_amount);
        assertEq(token.totalSupply(), _amount);
    }

    function testFuzz_DoesNotActivateVotingPowerBeforeTheHolderDelegates(uint256 _amount) public {
        _amount = _boundToTokenSupplyCap(_amount);
        _grantAdapterMintingAuthority();
        _mintTokensToHolder(_amount);
        assertEq(token.getVotes(holder), 0);
    }

    function testFuzz_RevertIf_TheCallerDoesNotHaveTheMinterRole(uint256 _amount) public {
        _amount = _boundToTokenSupplyCap(_amount);
        vm.expectRevert(
            bytes(
                string.concat(
                    "AccessControl: account ",
                    Strings.toHexString(uint160(holder), 20),
                    " is missing role ",
                    Strings.toHexString(uint256(token.MINTER_ROLE()), 32)
                )
            )
        );
        vm.prank(holder);
        token.mint(holder, _amount);
    }

    function test_RevertIf_MintingWouldExceedTheSupplyCap() public {
        _grantAdapterMintingAuthority();
        uint256 _amount = uint256(token.maxSupply()) + 1;
        vm.expectRevert("ERC20Votes: total supply risks overflowing votes");
        vm.prank(adapter);
        token.mint(holder, _amount);
    }
}

contract Delegate is L1ZkTokenTest {
    function testFuzz_ActivatesVotingPowerForTheHolderOnL1(uint256 _amount) public {
        _amount = _boundToTokenSupplyCap(_amount);
        _grantAdapterMintingAuthority();
        _mintTokensToHolder(_amount);
        vm.prank(holder);
        token.delegate(holder);
        assertEq(token.getVotes(holder), _amount);
    }
}

contract Burn is L1ZkTokenTest {
    function testFuzz_ReducesTotalSupplyByTheBurnedAmount(uint256 _amount, uint256 _burnAmount) public {
        _amount = _boundToTokenSupplyCap(_amount);
        _burnAmount = _bound(_burnAmount, 0, _amount);
        _grantAdapterMintingAuthority();
        _mintTokensToHolder(_amount);
        vm.prank(holder);
        token.burn(_burnAmount);
        assertEq(token.totalSupply(), _amount - _burnAmount);
    }

    function testFuzz_ReducesDelegatedVotingPowerByTheBurnedAmount(uint256 _amount, uint256 _burnAmount) public {
        _amount = _boundToTokenSupplyCap(_amount);
        _burnAmount = _bound(_burnAmount, 0, _amount);
        _grantAdapterMintingAuthority();
        _mintTokensToHolder(_amount);
        vm.startPrank(holder);
        token.delegate(holder);
        token.burn(_burnAmount);
        vm.stopPrank();
        assertEq(token.getVotes(holder), _amount - _burnAmount);
    }
}

contract MaxSupply is L1ZkTokenTest {
    function test_CapsSupplyAtTwentyOneBillionTokens() public view {
        assertEq(token.maxSupply(), 21_000_000_000e18);
    }
}

contract Clock is L1ZkTokenTest {
    function testFuzz_UsesTheL1BlockTimestamp(uint48 _timestamp) public {
        vm.warp(_timestamp);
        assertEq(token.clock(), _timestamp);
    }
}

contract ClockMode is L1ZkTokenTest {
    function test_ReportsTheTimestampClockMode() public view {
        assertEq(token.CLOCK_MODE(), "mode=timestamp");
    }
}
