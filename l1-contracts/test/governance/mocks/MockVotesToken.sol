// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @dev Supplies voting weight only for the account and timestamp configured by the test.
/// forge-lint: disable-next-item(mixed-case-function, mixed-case-variable)
contract MockVotesToken {
  mapping(address account => mapping(uint256 timepoint => uint256 votes)) public getPastVotes;

  function clock() public view returns (uint48) {
    return uint48(block.timestamp);
  }

  function CLOCK_MODE() public pure returns (string memory) {
    return "mode=timestamp";
  }

  function __set_getPastVotes_votes(address _account, uint256 _timepoint, uint256 _votes) public {
    getPastVotes[_account][_timepoint] = _votes;
  }
}
