// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ZkTokenV3} from "./ZkTokenV3.sol";

/// @title L1ZkToken
/// @author [ScopeLift](https://scopelift.co)
/// @custom:security-contact security@zksync.io
/// @notice The Ethereum governance token used for ZK balance migration.
/// @dev Deploy the proxy with an atomic call to `initializeL1(address)`. The L1 initializer starts with zero supply
/// and consumes initialization version 3, preventing subsequent calls to the inherited V1 and V2 initializers.
/// The implementation remains locked by the ZkTokenV3 constructor.
contract L1ZkToken is ZkTokenV3 {
    /// @notice Thrown when the initial token administrator is the zero address.
    error L1ZkToken__InvalidAdmin();

    /// @notice Thrown when the L1 initializer is called on an already initialized token.
    error L1ZkToken__AlreadyInitialized();

    /// @notice Initializes a new L1 token with zero supply and assigns its administrative roles.
    /// @param _admin The address that receives the default, minter, and burner administrator roles.
    /// @dev Must be called atomically in the proxy constructor. No operational minter or burner roles are granted.
    /// Only a fresh proxy at initialization version zero is accepted. Initialization version 3 also disables the
    /// inherited V1 and V2 initializers on the proxy.
    function initializeL1(address _admin) external {
        _revertIfTokenIsAlreadyInitialized();
        _initialize(_admin);
    }

    /// @dev Performs the initialization for `initializeL1(address)` after the fresh-proxy check.
    function _initialize(address _admin) internal reinitializer(3) {
        if (_admin == address(0)) {
            revert L1ZkToken__InvalidAdmin();
        }

        __ERC20_init("ZKsync", "ZK");
        __ERC20Permit_init("ZKsync");
        _grantRole(DEFAULT_ADMIN_ROLE, _admin);
        _grantRole(MINTER_ADMIN_ROLE, _admin);
        _grantRole(BURNER_ADMIN_ROLE, _admin);
        _setRoleAdmin(MINTER_ROLE, MINTER_ADMIN_ROLE);
        _setRoleAdmin(BURNER_ROLE, BURNER_ADMIN_ROLE);
    }

    /// @notice Reverts if any token initialization version has already been consumed.
    function _revertIfTokenIsAlreadyInitialized() internal view {
        if (_getInitializedVersion() != 0) {
            revert L1ZkToken__AlreadyInitialized();
        }
    }
}
