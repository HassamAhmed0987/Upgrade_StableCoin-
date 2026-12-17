
// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import {Script, console2} from "forge-std/Script.sol";

import {DSCEngineV1} from "../src/DSCEngineV1.sol";
import {DSCEngineV2} from "../src/DSCEngineV2.sol";

contract UpgradeLocalV2 is Script {

    function run() external {

        uint256 privateKey = vm.envUint("PRIVATE_KEY");

        address proxyAddress =
            vm.envAddress("DSC_ENGINE_PROXY");

        address treasury =
            vm.envAddress("TREASURY");

        vm.startBroadcast(privateKey);

        // Existing proxy
        DSCEngineV1 proxy = DSCEngineV1(proxyAddress);

        // Deploy V2 implementation
        DSCEngineV2 implementationV2 =
            new DSCEngineV2();

        // Encode V2 initializer
        bytes memory upgradeData = abi.encodeCall(
            DSCEngineV2.initializeV2,
            (treasury)
        );

        // Upgrade and initialize atomically
        proxy.upgradeToAndCall(
            address(implementationV2),
            upgradeData
        );

        vm.stopBroadcast();

        console2.log("========== V2 UPGRADE ==========");
        console2.log("Proxy:", proxyAddress);
        console2.log("V2 Implementation:", address(implementationV2));
        console2.log("Treasury:", treasury);

        DSCEngineV2 upgradedEngine =
            DSCEngineV2(proxyAddress);

        console2.log(
            "Initialized Treasury:",
            upgradedEngine.getTreasury()
        );

        console2.log(
            "Minting Fee:",
            upgradedEngine.getMintingFee()
        );
    }
}
