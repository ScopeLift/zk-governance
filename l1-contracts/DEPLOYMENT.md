# L1ZkToken deployment

The Ethereum deployment consists of a locked `L1ZkToken` implementation, an OpenZeppelin 5
`TransparentUpgradeableProxy`, and the `ProxyAdmin` created inside that proxy's constructor.
There are **two top-level deployment transactions**, not three. The proxy constructor calls
`initializeL1(address)` atomically. The token begins with zero supply, assigns the default,
minter, and burner administrator roles, and grants no operational minter or burner roles.
Initialization version 3 closes the inherited V1 and V2 initialization entrypoints.

The L1 initializer is for a fresh proxy. Do not use this deployment procedure to upgrade or
reinitialize an existing token. The inherited V1/V2 entrypoints cannot be removed because
they are nonvirtual; never deploy an uninitialized proxy or initialize through those methods.

## Configuration status

The temporary token administrator and proxy upgrade owner are **undecided** on both networks.
Their constants are deliberately zero, and production scripts reject them before recording
any transaction. Choose and review the public addresses before replacing these constants:

| Network | Chain ID | Configuration | Pinned simulation block |
| --- | --- | --- | --- |
| Ethereum Mainnet | 1 | `scripts/governance/DeployL1ZkTokenMainnet.s.sol` | 26,284,066 |
| Ethereum Sepolia | 11155111 | `scripts/governance/DeployL1ZkTokenSepolia.s.sol` | 12,005,134 |

The token administrator controls token role assignments. The proxy upgrade owner controls
`ProxyAdmin`, including upgrades and ownership transfers. Neither account receives an
operational minter or burner grant from deployment. Granting bridge/minter permissions and
transferring the temporary token administration are separate post-deployment actions.

The abstract `scripts/governance/DeployL1ZkToken.s.sol` owns validation, deployment, and logging; each
network concrete supplies only its configuration. The deployer is supplied through Foundry's
CLI. No signing material is read by these scripts.

## Local validation

Run these commands from `l1-contracts` with Foundry v1.7.1. Public RPC variable
names are listed in `.env.example`; supply endpoints in the process environment. No secret
file is needed. Forks are selected inside the tests and pinned to the table above. Providers
may require archive access as the pinned blocks age.

```sh
# All tests that do not need a network endpoint (also the CI command).
FOUNDRY_PROFILE=governance forge test --no-match-contract '^L1(ZkTokenDeployment|GovernorsDeployment|Governors(Voting|Lifecycle).*)(Mainnet|Sepolia)(Simulation|Script)$'

# Pinned Mainnet and Sepolia simulations. All state changes happen only in the local test EVM.
FOUNDRY_PROFILE=governance forge test --match-contract '^L1(ZkTokenDeployment|GovernorsDeployment|Governors(Voting|Lifecycle).*)(Mainnet|Sepolia)(Simulation|Script)$' -vvv
```

The [voting suite](test/governance/L1GovernorsVoting.integration.t.sol) runs the same tests independently
for the Token, GovOps, and Supermajority Governors. It uses the [shared deployment setup](test/governance/helpers/L1GovernorsTest.sol)
and each Governor's own proposal snapshot. The authorized bridge mint models migration, and a separate
`ZkTokenV3` proxy supplies the holder's Era delegation history.

The [lifecycle suite](test/governance/L1GovernorsLifecycle.integration.t.sol) follows each proposal through
its Governor and Timelock. Token and GovOps require execution through the Governor. The Supermajority
Timelock also lets anyone execute a ready batch directly. The tests check these permissions, proposal
outcomes, events, and the effect of a governance-approved voting delay change.

```sh
# All three Governors without RPC endpoints
FOUNDRY_PROFILE=governance forge test --match-contract 'L1GovernorsVoting.*Local$'

# One Governor on a pinned fork
FOUNDRY_PROFILE=governance forge test --match-contract L1GovernorsVotingGovOpsSepoliaScript

# All three Governors on the pinned Mainnet and Sepolia forks
FOUNDRY_PROFILE=governance forge test --match-contract '^L1GovernorsLifecycle.*(Mainnet|Sepolia)Script$'
```

The token deployment suite runs locally and on both forks. It checks proxy slots,
upgrade ownership, administrative roles, absence of initial operational grants, metadata,
zero initial supply, supply cap, timestamp clock, signature domain, initialization locks,
mint/transfer/delegate checkpoints, burner authorization, and state-preserving upgrades.

The fork tests deploy fresh contracts using **simulation configurations** that inherit the network
scripts. The token configurations supply a test administrator and proxy owner (`0xa11ce` and `0xb0b`).
The Governor configurations supply the new token proxy and three test guardians. These simulations
leave the future production addresses unverified. After configuring owners and guardians, change the fork
provenances to instantiate the production concretes directly and update the placeholder
rejection tests. The local suite continues testing zero-address and wrong-chain rejection.

## Review a dry run

Tests do not verify broadcast tagging. Also run `forge script` and inspect its public
transaction artifact. While production owners are undecided, use the simulation config:

```sh
FOUNDRY_PROFILE=governance forge script test/governance/helpers/DeployL1ZkTokenSepoliaSimulationConfig.sol:DeployL1ZkTokenSepoliaSimulationConfig \
  --rpc-url sepolia --fork-block-number 12005134 \
  --sender 0x1804c8AB1F12E6bbf3894d4083f33e07309d1f38 -vv
```

For Mainnet, use `test/governance/helpers/DeployL1ZkTokenMainnetSimulationConfig.sol:DeployL1ZkTokenMainnetSimulationConfig`,
RPC alias `mainnet`, and block `26284066`. These commands omit `--broadcast`. Never broadcast a
simulation configuration. Artifacts are named for the simulation helper file, for example
`broadcast/DeployL1ZkTokenSepoliaSimulationConfig.sol/11155111/dry-run/run-latest.json`.

Once actual public owners have been configured, simulate the production concrete:

```sh
FOUNDRY_PROFILE=governance forge script scripts/governance/DeployL1ZkTokenSepolia.s.sol:DeployL1ZkTokenSepolia \
  --rpc-url sepolia --sender "$DEPLOYER_ADDRESS" -vv
```

Use the Mainnet concrete and RPC alias for Mainnet. The production artifact directory is
named after the concrete `.s.sol` file. Inspect every transaction against the two
`// BROADCAST:` comments in the abstract script:

1. `CREATE L1ZkToken`, with no constructor arguments.
2. `CREATE TransparentUpgradeableProxy`, passing that implementation, the approved upgrade
   owner, and `initializeL1(address)` calldata containing the approved token administrator.

Both must have the intended sender, consecutive nonces, zero ETH value, and the correct
chain ID. The second transaction must internally create exactly one `ProxyAdmin` owned by
the approved upgrade owner. There must be no separate initialization, grant, or handoff
transaction. Review `transactions`, their decoded `arguments`, and the proxy transaction's
`additionalContracts` in Foundry's broadcast artifact against the concrete configuration.

## Preserve Foundry's deployment records

Foundry's native artifacts are the deployment record. Preserve these together for each
real deployment:

1. The timestamped public broadcast JSON under
   `broadcast/<ConcreteScript>.s.sol/<chainId>/`, alongside `run-latest.json`. It records
   the chain, deployed addresses, constructor arguments, initializer calldata, transaction
   hashes, and receipts. The proxy's `additionalContracts` entry records its internally
   created `ProxyAdmin`; that contract shares the proxy's creation transaction hash.
   Track the timestamped JSON in Git after verifying the receipts. The Mainnet and Sepolia
   production script records are allowlisted in `.gitignore`.
2. The matching `governance/out/L1ZkToken.sol/L1ZkToken.json`,
   `governance/out/TransparentUpgradeableProxy.sol/TransparentUpgradeableProxy.json`, and
   `governance/out/ProxyAdmin.sol/ProxyAdmin.json`. Their metadata records the compiler version,
   settings, compilation targets, and source content hashes. Copy these into the retained
   deployment record before rebuilding or cleaning, because `governance/out/` is ignored and replaceable.
3. The concrete deployment configuration and exact source revision, including dependency
   revisions. The broadcast's `commit` field alone does not capture uncommitted changes;
   retain the exact source snapshot if the deployed build includes any.

Dry-run artifacts live under `dry-run/` and have no mined receipts or transaction hashes.
Keep simulations distinct from real deployment records. Broadcast artifacts contain the
transaction data; compiler and source provenance come from the matching compiled artifacts
and source revision.

This guide covers local simulations. A real deployment requires separate approval and reviewed
network parameters. Review the dry run before deploying, use an encrypted keystore (`--account`)
or hardware wallet (`--ledger`), and retain the records above. Check that both mined receipts
succeeded and match the recorded transactions. Never use the sensitive artifacts under
`governance/cache/` as deployment records. Saved artifacts do not independently prove current
on-chain state.

## Explorer verification and post-deployment checks

Verify all three contracts from the matching source checkout and compiler settings. Read
addresses and constructor values from the public broadcast JSON, and compiler versions
from the matching compiled artifacts. For example, to verify the internally created admin
with `jq` and Foundry's `cast`:

```sh
BROADCAST_ARTIFACT=broadcast/DeployL1ZkTokenSepolia.s.sol/11155111/run-latest.json
PROXY_ADMIN_ADDRESS=$(jq -r '.transactions[].additionalContracts[]? |
  select(.contractName == "ProxyAdmin") | .address' "$BROADCAST_ARTIFACT")
PROXY_UPGRADE_OWNER=$(jq -r '.transactions[] |
  select(.contractName == "TransparentUpgradeableProxy") | .arguments[1]' "$BROADCAST_ARTIFACT")

FOUNDRY_PROFILE=governance forge verify-contract \
  "$PROXY_ADMIN_ADDRESS" \
  lib/openzeppelin-contracts/contracts/proxy/transparent/ProxyAdmin.sol:ProxyAdmin \
  --chain-id "$(jq -r '.chain' "$BROADCAST_ARTIFACT")" \
  --compiler-version "$(jq -r '.metadata.compiler.version' governance/out/ProxyAdmin.sol/ProxyAdmin.json)" \
  --constructor-args "$(cast abi-encode 'constructor(address)' "$PROXY_UPGRADE_OWNER")" \
  --watch
```

Repeat for `src/governance/L1ZkToken.sol:L1ZkToken` and
`lib/openzeppelin-contracts/contracts/proxy/transparent/TransparentUpgradeableProxy.sol:TransparentUpgradeableProxy`,
using each contract's address and compiler metadata. The implementation has no constructor
arguments; omit `--constructor-args` for it. For the proxy, encode its three recorded
`arguments` with `cast abi-encode 'constructor(address,address,bytes)'`: implementation,
upgrade owner, and initializer calldata, in that order. Configure explorer authentication
externally when verification is authorized. Automatic proxy verification alone does not
prove its internal admin was verified.

After a real deployment, independently inspect the implementation and admin ERC-1967 slots,
`ProxyAdmin.owner()`, administrator roles and role hierarchy, token metadata and domain,
timestamp clock, supply cap, and zero total supply before enabling operational roles.
Check successful receipts and all emitted role grants, and reconcile each deployed address
and constructor input with the broadcast artifact. The fresh implementation and proxy must reject
all three initializer entrypoints. Use read-only calls or a pinned local fork for these
checks; run minting, transfers, delegation, and upgrade rehearsals only on local forks.
