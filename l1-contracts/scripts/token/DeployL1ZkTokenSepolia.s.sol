// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {DeployL1ZkToken} from "./DeployL1ZkToken.s.sol";

contract DeployL1ZkTokenSepolia is DeployL1ZkToken {
    uint256 public constant CHAIN_ID = 11_155_111;
    // Pending governance decisions. Zero placeholders intentionally prevent deployment.
    address public constant TOKEN_ADMIN = address(0);
    address public constant PROXY_UPGRADE_OWNER = address(0);

    function run() public virtual override {
        DeployL1ZkToken.run();
    }

    function _getDeploymentParams() internal pure virtual override returns (DeploymentParams memory) {
        return DeploymentParams({chainId: CHAIN_ID, tokenAdmin: TOKEN_ADMIN, proxyUpgradeOwner: PROXY_UPGRADE_OWNER});
    }
}
