// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Address} from "openzeppelin-contracts-v4/utils/Address.sol";

/// @dev Records scheduled operations and relays approved actions for governor unit tests.
contract FakeTokenTimelock {
  error FakeTokenTimelock__OperationNotReady();

  mapping(bytes32 operationId => bool pending) public isOperationPending;
  mapping(bytes32 operationId => bool done) public isOperationDone;
  mapping(bytes32 operationId => uint256 timestamp) private operationReadyAt;

  function getMinDelay() external pure returns (uint256) {
    return 3 days;
  }

  function hashOperationBatch(
    address[] calldata _targets,
    uint256[] calldata _values,
    bytes[] calldata _calldatas,
    bytes32 _predecessor,
    bytes32 _salt
  ) public pure returns (bytes32) {
    return keccak256(abi.encode(_targets, _values, _calldatas, _predecessor, _salt));
  }

  function scheduleBatch(
    address[] calldata _targets,
    uint256[] calldata _values,
    bytes[] calldata _calldatas,
    bytes32 _predecessor,
    bytes32 _salt,
    uint256 _delay
  ) external {
    bytes32 _operationId = hashOperationBatch(_targets, _values, _calldatas, _predecessor, _salt);
    isOperationPending[_operationId] = true;
    operationReadyAt[_operationId] = block.timestamp + _delay;
  }

  function executeBatch(
    address[] calldata _targets,
    uint256[] calldata _values,
    bytes[] calldata _calldatas,
    bytes32 _predecessor,
    bytes32 _salt
  ) external payable {
    bytes32 _operationId = hashOperationBatch(_targets, _values, _calldatas, _predecessor, _salt);
    if (!isOperationPending[_operationId] || block.timestamp < operationReadyAt[_operationId]) {
      revert FakeTokenTimelock__OperationNotReady();
    }
    delete isOperationPending[_operationId];
    delete operationReadyAt[_operationId];
    isOperationDone[_operationId] = true;
    for (uint256 _i = 0; _i < _targets.length; _i += 1) {
      Address.functionCallWithValue(_targets[_i], _calldatas[_i], _values[_i]);
    }
  }
}
