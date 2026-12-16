# ZK Governance
This project includes Ethereum smart contracts for ZK governance.

## L1 contracts

See [L1ZkToken deployment](l1-contracts/DEPLOYMENT.md) for configuration, local and fork tests,
deployment records, and verification.

### Development

#### Requirements

This repository uses the [Foundry](https://book.getfoundry.sh/) development framework for testing. Install Foundry using these [instructions](https://book.getfoundry.sh/getting-started/installation).

#### Setup

Clone the repo:

```
git clone git@github.com:ZKsync-Association/zk-governance.git
cd zk-governance/l1-contracts
```

Build the contracts, with both `solc`:

```
forge compile
```

Run the tests (Foundry only):

```
forge test
```

#### Ethereum governance token and governors

The `governance` profile builds the L1 token and governors together from `l1-contracts/src/governance/`
with Solidity 0.8.24, OpenZeppelin 4.9.6, and 200 optimizer runs. Run these commands from the
repository root with standard Foundry v1.7.1. See the [deployment guide](l1-contracts/DEPLOYMENT.md)
for running the deployment, voting, and proposal lifecycle tests on pinned Ethereum forks.

```sh
git submodule update --init l2-contracts/lib/openzeppelin-contracts l2-contracts/lib/openzeppelin-contracts-upgradeable
FOUNDRY_PROFILE=governance forge test --root l1-contracts \
  --no-match-contract '^L1(ZkTokenDeployment|GovernorsDeployment|Governors(Voting|Lifecycle).*)(Mainnet|Sepolia)(Simulation|Script)$'
yarn build:l1-governance
```

The hash registry reads the size-checked governance release artifacts in `l1-contracts/governance/out/release/`
and the size-checked Council release artifacts in `l1-contracts/council/out/release/`.
Run `yarn build:l1-governance` and `yarn build:l1-council` before updating or checking the registry.
To rebuild the full registry, put Foundry-ZKsync on `PATH` and set `L1_GOVERNANCE_FORGE` to the absolute path
of the standard Forge binary before running `yarn calculate-hashes:rebuild-and-fix`.

#### Deploy the L1 Governors and timelocks

The first governance deployment creates the Token, GovOps, and Supermajority Governors and their three timelocks.
The [Mainnet script](l1-contracts/scripts/governance/DeployL1GovernorsMainnet.s.sol) and
[Sepolia script](l1-contracts/scripts/governance/DeployL1GovernorsSepolia.s.sol) use the same voting settings and
timelock delays. The Token and GovOps settings come from the deployed Era Governors at block `73,057,840`.
The Supermajority and override timelock settings come from the
[Era configuration in PR #91](https://github.com/ScopeLift/zk-governance/blob/7b6129bcc10f9ef24a0852a47d9137325ef0f6a8/l2-contracts/council/script/configs/ZkProtocolUpgradeEraMainnetConfig.sol#L61-L67).

Before deployment, set the initialized Ethereum token proxy and the approved Ethereum guardian addresses in the
corresponding Solidity script. The zero address placeholders stop the script before broadcast. The scripts target
Ethereum Sepolia (`11155111`) and Ethereum Mainnet (`1`). Run the corresponding dry run from `l1-contracts/`.

```sh
FOUNDRY_PROFILE=governance forge script scripts/governance/DeployL1GovernorsSepolia.s.sol:DeployL1GovernorsSepolia \
  --rpc-url sepolia --sender "$DEPLOYER_ADDRESS"

FOUNDRY_PROFILE=governance forge script scripts/governance/DeployL1GovernorsMainnet.s.sol:DeployL1GovernorsMainnet \
  --rpc-url mainnet --sender "$DEPLOYER_ADDRESS"
```

After a live deployment, retain the reviewed script revision and the public `run-*.json` records under
`l1-contracts/broadcast/<script>.s.sol/<chainId>/`. Dry-run records remain ignored.
The Council/Veto deployment uses the Supermajority Governor and override timelock addresses from this step.

#### Council and Veto Governors

The Ethereum Council and Veto Governors use Solidity 0.8.30 and an L1-local `council-governance`
submodule pinned to the same revision as the L2 Council build. Initialize that dependency and its
OpenZeppelin 5.4 submodule and build the release artifacts from the repository root.

```sh
git submodule update --init l1-contracts/council/lib/council-governance
git -C l1-contracts/council/lib/council-governance submodule update --init lib/openzeppelin-contracts
yarn build:l1-council
```

The deployment integration tests load the L1 token and part 1 governor script artifacts so each project
keeps its own Solidity and OpenZeppelin versions. Initialize the main L1 governance dependencies
listed above, then build part 1 before running the Council suite.

```sh
FOUNDRY_PROFILE=governance forge build --root l1-contracts
FOUNDRY_PROFILE=ci forge test --root l1-contracts/council \
  --no-match-contract 'L1ProtocolUpgradeDeployment(Mainnet|Sepolia)Simulation'
```

Set `MAINNET_RPC_URL` and `SEPOLIA_RPC_URL` in the process environment and omit the test filter to run
the pinned Ethereum fork suites as well. To run the Council and Veto unit tests without the part 1
artifacts, use `--no-match-contract L1ProtocolUpgradeDeployment`.

`DeployBase.sol`, `SupermajorityGovernorChecks.sol`, and `interfaces/IZkProtocolGovernor.sol` match
`l2-contracts/council/script` at `5c666cfff9df834c351d49c48026b10632bc11e2` apart from their provenance comments.
The L1 deployment script, configuration schema, and deployment checks account for the initialized L1 token proxy
and the fresh Protocol Timelock.

The [Sepolia](l1-contracts/council/script/DeployZkProtocolUpgradeGovernanceSepolia.s.sol) and
[Mainnet](l1-contracts/council/script/DeployZkProtocolUpgradeGovernanceMainnet.s.sol) entry points use
the [Era policy from PR #91](https://github.com/ScopeLift/zk-governance/pull/91). One seat can propose and
two affirmative seats pass a Council proposal. The Veto Governor allows five days for voting and a four-day
extension. The override window is 14 days.

Set the initialized Ethereum token proxy, governance admin, Foundation veto guardian, and approved Council
roster in the chosen Solidity script. The zero addresses and empty roster prevent deployment until configured.
From `l1-contracts/council/`, export the `SUPERMAJORITY_GOVERNOR` and `OVERRIDE_TIMELOCK` addresses from
the preceding deployment on that network. Set `SUPERMAJORITY_GOVERNOR_DEPLOYER` if its broadcaster differed.
Dry-run the corresponding command and review the transactions before broadcasting.

```sh
forge script script/DeployZkProtocolUpgradeGovernanceSepolia.s.sol:DeployZkProtocolUpgradeGovernanceSepolia \
  --rpc-url "$SEPOLIA_RPC_URL" --sender "$DEPLOYER_ADDRESS"

forge script script/DeployZkProtocolUpgradeGovernanceMainnet.s.sol:DeployZkProtocolUpgradeGovernanceMainnet \
  --rpc-url "$MAINNET_RPC_URL" --sender "$DEPLOYER_ADDRESS"
```

After deployment, set `COUNCIL_TOKEN`, `COUNCIL_GOVERNOR`, `VETO_GOVERNOR`, `PROTOCOL_TIMELOCK`, and
`DEPLOYER` to the deployed addresses and broadcaster, and repeat the command with `--sig "check()"`.

For each network, retain the public Foundry broadcast records from both governance scripts, the
matching compiler artifacts, and the exact source revision for explorer verification. Keep dry-run
records separate from deployments with successful receipts.

## L2 contracts

### Development

#### Requirements

This repository uses the [Foundry](https://book.getfoundry.sh/) development framework for testing. Install Foundry using these [instructions](https://book.getfoundry.sh/getting-started/installation).

This repository uses the [Hardhat](https://hardhat.org/docs) development framework, with the relevant [ZKsync Era plugins](https://docs.zksync.io/build/tooling/hardhat/getting-started.html) for managing deployments, including upgradeable deployments of the token contract.

We use [Volta](https://docs.volta.sh/guide/) to ensure a consistent npm environment between developers. Install volta using these [instructions](https://docs.volta.sh/guide/getting-started).

#### Setup

Clone the repo:

```
git clone git@github.com:ZKsync-Association/zk-governance.git
cd zk-governance/l2-contracts
```

Install the npm dependencies:

```
npm install
```

Build the contracts, with both `solc` and `zksolc`:

```
npm run compile
```

Run the tests (Foundry only):

```
npm test
```

Clean build artifacts, from both `solc` and `zksolc`:

```
npm run clean
```

#### Scripts

This repo contains deployment scripts for each of the contracts, including proper deployment of the token contract using the transparent proxy pattern via the [hardhat-zksync-upgradable](https://docs.zksync.io/build/tooling/hardhat/hardhat-zksync-upgradable.html) plugin.

To test the deploy scripts locally, first start a local zkSync node:

```
npm run local-node
```

Then execute the deploy script of your choice, for example:

```
npm run script -- DeployZkTokenV1.ts
```

The `script` command will first build the contracts using zksolc to make sure the latest version of the contracts—rather than build artifacts from a previous compilation—are being deployed, and then execute the requested script, which is assumed to reside in the `script` subdirectory.

Running the deploy scripts will produce deployment logs locally in either the `.upgradable/` subdirectory (for upgradeable contracts) or the `deployments-zk/` (for non-upgradeable contracts). These should _not_ be checked in for local test deployments, but _should_ be checked in for real deployments, either to testnets or to production.

Each deploy scripts hardcodes deployment parameters as simple constants at the top of each file. Before executing a real deployment, be sure to set these values as appropriate for the environment you're deploying to.

In addition to the deploy scripts, there are also utility scripts for interacting with the deployed contracts, for the purposes of granting roles to accounts, transferring ownership of the token contract, and so on. These scripts are located in the `script` subdirectory, can be run in the same way as the deploy scripts, and also have hardedcoded parameters at the top of each file that should be changed for non-local deployments.
