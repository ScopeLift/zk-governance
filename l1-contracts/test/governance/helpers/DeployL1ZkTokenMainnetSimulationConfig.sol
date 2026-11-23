// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {DeployL1ZkTokenMainnet} from "../../../scripts/governance/DeployL1ZkTokenMainnet.s.sol";
import {SIMULATION_TOKEN_ADMIN, SIMULATION_PROXY_UPGRADE_OWNER} from "./L1ZkTokenSimulationAddresses.sol";

contract DeployL1ZkTokenMainnetSimulationConfig is DeployL1ZkTokenMainnet {
    function run() public override {
        DeployL1ZkTokenMainnet.run();
    }

    function _getDeploymentParams() internal pure override returns (DeploymentParams memory _params) {
        _params = super._getDeploymentParams();
        _params.tokenAdmin = SIMULATION_TOKEN_ADMIN;
        _params.proxyUpgradeOwner = SIMULATION_PROXY_UPGRADE_OWNER;
    }

    function _log(string memory) internal pure override {}
}
