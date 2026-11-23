// SPDX-License-Identifier: MIT

// Copied from l2-contracts/council/script/interfaces/IZkProtocolGovernor.sol at commit
// 5c666cfff9df834c351d49c48026b10632bc11e2.

pragma solidity ^0.8.24;

// The parts of `ZkProtocolGovernor` the checks read. `DeploySupermajorityGovernor` deploys it as the Supermajority
// Governor; the council project cannot import it, since it is built on OpenZeppelin v4.
interface IZkProtocolGovernor {
  function name() external view returns (string memory);
  function token() external view returns (address);
  function timelock() external view returns (address);
  function clock() external view returns (uint48);
  function votingDelay() external view returns (uint256);
  function votingPeriod() external view returns (uint256);
  function proposalThreshold() external view returns (uint256);
  function quorum(uint256 _timepoint) external view returns (uint256);
  function lateQuorumVoteExtension() external view returns (uint64);
}
