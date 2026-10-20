// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ZkTokenV3} from "@l2-contracts/ZkTokenV3.sol";

/// @title L1ZkToken
/// @author [ScopeLift](https://scopelift.co)
/// @custom:security-contact security@zksync.io
/// @notice The Ethereum governance token used for ZK balance migration.
/// @dev Inherits the ZkTokenV3 implementation lock and proxy initializer
/// `initialize(address admin, address mintReceiver, uint256 mintAmount)`.
contract L1ZkToken is ZkTokenV3 {}
