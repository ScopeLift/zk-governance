// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

contract Constants {
  uint256 constant VOTES_PER_SEAT = 1e18;
  uint256 constant MAX_MEMBER_COUNT = 20;
  /// @notice The seats of FOR votes a proposal needs in the test Council Governor. More than one, so the tests cover a
  /// proposal that has FOR votes but not yet enough of them.
  uint256 constant QUORUM_SEATS = 2;
  uint48 constant VOTING_DELAY = 1 days;
  uint32 constant VOTING_PERIOD = 3 days;
  uint256 constant MAX_VETO_THRESHOLD = 1e30;
  uint48 constant VOTING_PERIOD_EXTENSION = 2 days;
  uint16 constant VOTING_PERIOD_EXTENSION_THRESHOLD_PCT = 50;

  string constant PROPOSAL_DESCRIPTION = "A protocol upgrade";

  /// @notice An Era mainnet block before the Protocol Timelock role migration, while `ZkProtocolGovernor` holds the
  /// Protocol Timelock roles. The script-provenance smoke tests deploy the council governance and run the migration on
  /// a fork of it.
  uint256 constant ERA_MAINNET_FORK_BLOCK = 72_650_000;
  /// @notice An Era mainnet block after the Supermajority Governor and council governance deployments (final broadcast
  /// tx at block 73,214,318) and before the Protocol Timelock role migration. The deployed-provenance smoke tests run
  /// against the live contracts on a fork of it.
  uint256 constant ERA_MAINNET_DEPLOYED_FORK_BLOCK = 73_214_322;
  uint256 constant ERA_MAINNET_CHAIN_ID = 324;

  /// @notice The Veto Governor deployed on Era mainnet, which the Protocol Timelock role migration gives the roles to.
  address constant ERA_MAINNET_VETO_GOVERNOR = 0x1A5386b85B18D431d7C1aa1BD51322B93b4f1cB4;
  /// @notice The calldata of the six calls in the Era mainnet Protocol Timelock role migration proposal, exactly as
  /// published for `ZkProtocolGovernor`. Each call targets the Protocol Timelock with no value. The first three grant
  /// PROPOSER_ROLE, EXECUTOR_ROLE and CANCELLER_ROLE to the Veto Governor; the last three revoke the same roles from
  /// `ZkProtocolGovernor`.
  bytes constant MIGRATION_GRANT_PROPOSER_CALLDATA =
    hex"2f2ff15db09aa5aeb3702cfd50b6b62bc4532604938f21248a27a1d5ca736082b6819cc10000000000000000000000001a5386b85b18d431d7c1aa1bd51322b93b4f1cb4";
  bytes constant MIGRATION_GRANT_EXECUTOR_CALLDATA =
    hex"2f2ff15dd8aa0f3194971a2a116679f7c2090f6939c8d4e01a2a8d7e41d55e5351469e630000000000000000000000001a5386b85b18d431d7c1aa1bd51322b93b4f1cb4";
  bytes constant MIGRATION_GRANT_CANCELLER_CALLDATA =
    hex"2f2ff15dfd643c72710c63c0180259aba6b2d05451e3591a24e58b62239378085726f7830000000000000000000000001a5386b85b18d431d7c1aa1bd51322b93b4f1cb4";
  bytes constant MIGRATION_REVOKE_PROPOSER_CALLDATA =
    hex"d547741fb09aa5aeb3702cfd50b6b62bc4532604938f21248a27a1d5ca736082b6819cc100000000000000000000000076705327e682f2d96943280d99464ab61219e34f";
  bytes constant MIGRATION_REVOKE_EXECUTOR_CALLDATA =
    hex"d547741fd8aa0f3194971a2a116679f7c2090f6939c8d4e01a2a8d7e41d55e5351469e6300000000000000000000000076705327e682f2d96943280d99464ab61219e34f";
  bytes constant MIGRATION_REVOKE_CANCELLER_CALLDATA =
    hex"d547741ffd643c72710c63c0180259aba6b2d05451e3591a24e58b62239378085726f78300000000000000000000000076705327e682f2d96943280d99464ab61219e34f";

  /// @notice This project's EraVM build output and the artifacts of the council contracts it deploys, used to verify
  /// the deployed contracts' EraVM code hashes.
  string constant COUNCIL_ERAVM_ARTIFACTS = "./zkout/";
  string constant COUNCIL_TOKEN_ARTIFACT = "CouncilERC20.sol/CouncilERC20.json";
  string constant COUNCIL_GOVERNOR_ARTIFACT =
    "ZkProtocolUpgradeCouncilGovernor.sol/ZkProtocolUpgradeCouncilGovernor.json";
  string constant VETO_GOVERNOR_ARTIFACT = "ZkProtocolUpgradeVetoGovernor.sol/ZkProtocolUpgradeVetoGovernor.json";

  /// @notice The main l2-contracts project's build output, relative to this project. The smoke tests deploy the
  /// OpenZeppelin v4 contracts that project builds, which this project cannot compile, from its artifacts: EVM ones in
  /// `out` and EraVM ones in `zkout`. With `l2-contracts/lib` initialized recursively, run
  /// `forge build src/ZkProtocolGovernor.sol` and `forge build --zksync src/ZkProtocolGovernor.sol --remappings
  /// 'erc4626-tests/=lib/openzeppelin-contracts/lib/erc4626-tests/' --remappings
  /// 'openzeppelin/=lib/openzeppelin-contracts/contracts/'` in `l2-contracts` first, since `--zksync` writes only
  /// `zkout` and auto-detection resolves those two prefixes differently on a clean checkout than on the machine that
  /// deployed the Supermajority Governor.
  string constant MAIN_PROJECT_EVM_ARTIFACTS = "../out/";
  string constant MAIN_PROJECT_ERAVM_ARTIFACTS = "../zkout/";
  /// @notice The main project's root, relative to this project, which the source paths in its artifacts are relative
  /// to.
  string constant MAIN_PROJECT_ROOT = "../";
  /// @notice What a setup failure about the main project's artifacts tells the reader to run.
  string constant MAIN_PROJECT_BUILD_COMMANDS =
    "in l2-contracts (with `lib` initialized recursively), run `forge build src/ZkProtocolGovernor.sol` and `forge build --zksync src/ZkProtocolGovernor.sol --remappings 'erc4626-tests/=lib/openzeppelin-contracts/lib/erc4626-tests/' --remappings 'openzeppelin/=lib/openzeppelin-contracts/contracts/'`";

  /// @notice The main project's artifacts of the contracts `DeploySupermajorityGovernor` deploys, relative to its
  /// artifact directories.
  string constant OVERRIDE_TIMELOCK_ARTIFACT = "TimelockController.sol/TimelockController.json";
  string constant SUPERMAJORITY_GOVERNOR_ARTIFACT = "ZkProtocolGovernor.sol/ZkProtocolGovernor.json";

  /// @notice EraVM's system contract that marks bytecode hashes as known, which a contract's bytecode must be before
  /// EraVM deploys it.
  address constant KNOWN_CODES_STORAGE = 0x0000000000000000000000000000000000008004;
}
