// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Script} from "forge-std/Script.sol";
import {console2} from "forge-std/console2.sol";
import {TransparentUpgradeableProxy} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import {ProxyAdmin} from "@openzeppelin/contracts/proxy/transparent/ProxyAdmin.sol";
import {ERC1967Utils} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Utils.sol";
import {L1ZkToken} from "../../src/governance/L1ZkToken.sol";

abstract contract DeployL1ZkToken is Script {
    struct DeploymentParams {
        uint256 chainId;
        address tokenAdmin;
        address proxyUpgradeOwner;
    }

    L1ZkToken public implementation;
    L1ZkToken public token;
    TransparentUpgradeableProxy public proxy;
    ProxyAdmin public proxyAdmin;

    function run() public virtual {
        DeploymentParams memory _params = _getDeploymentParams();
        _validateDeploymentParams(_params);
        bytes memory _initializer = abi.encodeCall(L1ZkToken.initializeL1, (_params.tokenAdmin));

        _log(string.concat("Chain ID: ", vm.toString(_params.chainId)));
        _log(string.concat("Temporary token administrator: ", vm.toString(_params.tokenAdmin)));
        _log(string.concat("Proxy upgrade owner: ", vm.toString(_params.proxyUpgradeOwner)));

        vm.startBroadcast();
        (, address _deployer,) = vm.readCallers();
        _log(string.concat("Deployer: ", vm.toString(_deployer)));
        _log("[1/2] Deploying the locked L1ZkToken implementation");
        // BROADCAST: deploy the L1ZkToken implementation
        implementation = new L1ZkToken();
        _log("[2/2] Deploying the proxy with atomic initialization and its owned ProxyAdmin");
        // BROADCAST: deploy the initialized proxy; OpenZeppelin 5 creates its ProxyAdmin internally
        proxy = new TransparentUpgradeableProxy(address(implementation), _params.proxyUpgradeOwner, _initializer);
        vm.stopBroadcast();

        token = L1ZkToken(address(proxy));
        proxyAdmin = ProxyAdmin(address(uint160(uint256(vm.load(address(proxy), ERC1967Utils.ADMIN_SLOT)))));
        _validateDeployment(_params);
        _log(string.concat("L1ZkToken implementation: ", vm.toString(address(implementation))));
        _log(string.concat("L1ZkToken proxy: ", vm.toString(address(proxy))));
        _log(string.concat("ProxyAdmin: ", vm.toString(address(proxyAdmin))));
    }

    function _getDeploymentParams() internal view virtual returns (DeploymentParams memory);

    function _log(string memory _message) internal view virtual {
        console2.log(_message);
    }

    function _validateDeploymentParams(DeploymentParams memory _params) internal view {
        if (block.chainid != _params.chainId) {
            revert("DeployL1ZkToken: wrong chain; select the RPC for the configured network");
        }
        if (_params.tokenAdmin == address(0)) {
            revert("DeployL1ZkToken: tokenAdmin is zero; replace the placeholder with the approved administrator");
        }
        if (_params.proxyUpgradeOwner == address(0)) {
            revert("DeployL1ZkToken: proxyUpgradeOwner is zero; replace the placeholder with the approved owner");
        }
    }

    function _validateDeployment(DeploymentParams memory _params) internal view {
        if (
            address(uint160(uint256(vm.load(address(proxy), ERC1967Utils.IMPLEMENTATION_SLOT))))
                != address(implementation)
        ) {
            revert("DeployL1ZkToken: proxy implementation slot does not match the deployed implementation");
        }
        if (address(proxyAdmin).code.length == 0 || proxyAdmin.owner() != _params.proxyUpgradeOwner) {
            revert("DeployL1ZkToken: ProxyAdmin is missing or has the wrong upgrade owner");
        }
        if (
            !token.hasRole(token.DEFAULT_ADMIN_ROLE(), _params.tokenAdmin)
                || !token.hasRole(token.MINTER_ADMIN_ROLE(), _params.tokenAdmin)
                || !token.hasRole(token.BURNER_ADMIN_ROLE(), _params.tokenAdmin)
        ) {
            revert("DeployL1ZkToken: token administrator roles were not initialized correctly");
        }
        if (
            token.totalSupply() != 0 || token.hasRole(token.MINTER_ROLE(), _params.tokenAdmin)
                || token.hasRole(token.BURNER_ROLE(), _params.tokenAdmin)
        ) {
            revert("DeployL1ZkToken: expected zero initial supply and no operational roles for the administrator");
        }
    }
}
