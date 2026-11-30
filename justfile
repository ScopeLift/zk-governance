# Deploys the protocol upgrade council governance on ZKsync Era mainnet. Reads DEPLOYER_PRIVATE_KEY from .env.

set dotenv-load

export PATH := env("HOME") / ".foundry/bin:" + env("PATH")

rpc := "https://mainnet.era.zksync.io"
supermajority := "script/DeploySupermajorityGovernorEraMainnet.s.sol:DeploySupermajorityGovernorEraMainnet"
council := "script/DeployZkProtocolUpgradeGovernanceEraMainnet.s.sol:DeployZkProtocolUpgradeGovernanceEraMainnet"

[working-directory: 'l2-contracts']
dry-run-supermajority:
    forge script {{supermajority}} --zksync --rpc-url {{rpc}} --private-key $DEPLOYER_PRIVATE_KEY

[working-directory: 'l2-contracts']
deploy-supermajority:
    forge script {{supermajority}} --zksync --rpc-url {{rpc}} --private-key $DEPLOYER_PRIVATE_KEY --broadcast

[working-directory: 'l2-contracts']
check-supermajority sg ot:
    SUPERMAJORITY_GOVERNOR={{sg}} OVERRIDE_TIMELOCK={{ot}} DEPLOYER=$(cast wallet address --private-key $DEPLOYER_PRIVATE_KEY) forge script {{supermajority}} --zksync --rpc-url {{rpc}} --sig "check()"

[working-directory: 'l2-contracts/council']
dry-run-council sg ot:
    SUPERMAJORITY_GOVERNOR={{sg}} OVERRIDE_TIMELOCK={{ot}} forge script {{council}} --zksync --rpc-url {{rpc}} --private-key $DEPLOYER_PRIVATE_KEY

[working-directory: 'l2-contracts/council']
deploy-council sg ot:
    SUPERMAJORITY_GOVERNOR={{sg}} OVERRIDE_TIMELOCK={{ot}} forge script {{council}} --zksync --rpc-url {{rpc}} --private-key $DEPLOYER_PRIVATE_KEY --broadcast

[working-directory: 'l2-contracts/council']
check-council sg ot ct cg vg:
    SUPERMAJORITY_GOVERNOR={{sg}} OVERRIDE_TIMELOCK={{ot}} COUNCIL_TOKEN={{ct}} COUNCIL_GOVERNOR={{cg}} VETO_GOVERNOR={{vg}} DEPLOYER=$(cast wallet address --private-key $DEPLOYER_PRIVATE_KEY) forge script {{council}} --zksync --rpc-url {{rpc}} --sig "check()"
