// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {DeployL1ZkToken} from "../../../scripts/governance/DeployL1ZkToken.s.sol";

contract DeployL1ZkTokenLocalTestConfig is DeployL1ZkToken {
    uint256 internal immutable CHAIN_ID;
    address internal immutable TOKEN_ADMIN;
    address internal immutable PROXY_UPGRADE_OWNER;

    constructor(uint256 _chainId, address _tokenAdmin, address _proxyUpgradeOwner) {
        CHAIN_ID = _chainId;
        TOKEN_ADMIN = _tokenAdmin;
        PROXY_UPGRADE_OWNER = _proxyUpgradeOwner;
    }

    function run() public override {
        DeployL1ZkToken.run();
    }

    function _getDeploymentParams() internal view override returns (DeploymentParams memory) {
        return DeploymentParams({chainId: CHAIN_ID, tokenAdmin: TOKEN_ADMIN, proxyUpgradeOwner: PROXY_UPGRADE_OWNER});
    }

    function _log(string memory) internal pure override {}
}
