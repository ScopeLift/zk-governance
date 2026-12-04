// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

/// @notice The part of ZKsync Era's L1Messenger system contract the tests use. Past `ZkProtocolGovernor` protocol
/// upgrade proposals call `sendToL1` from the Protocol Timelock to send an upgrade proposal to L1.
interface IL1Messenger {
  /// @notice Emitted for every message sent to L1, with its sender and the hash of the message.
  event L1MessageSent(address indexed _sender, bytes32 indexed _hash, bytes _message);

  /// @notice Sends `_message` to L1 from the caller, and returns the message's hash.
  function sendToL1(bytes calldata _message) external returns (bytes32);
}
