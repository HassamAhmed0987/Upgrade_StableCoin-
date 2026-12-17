
// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import {Script, console2} from "forge-std/Script.sol";

import {DecentralizedStableCoin} from "../src/DecentralizedStableCoin.sol";
import {DSCEngineV1} from "../src/DSCEngineV1.sol";

import {MockERC20} from "../src/mocks/MockERC20.sol";
import {MockV3Aggregator} from "../src/mocks/MockV3Aggregator.sol";

import {ERC1967Proxy} from
    "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

contract DeployLocalV1 is Script {

    function run() external {

        uint256 privateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(privateKey);

        vm.startBroadcast(privateKey);

        // 1. Deploy DSC
        DecentralizedStableCoin dsc =
            new DecentralizedStableCoin();

        // 2. Deploy collateral tokens
        MockERC20 weth = new MockERC20(
            "Wrapped Ether",
            "WETH",
            18
        );

        MockERC20 wbtc = new MockERC20(
            "Wrapped Bitcoin",
            "WBTC",
            8
        );

        // 3. Deploy mock price feeds
        MockV3Aggregator ethFeed =
            new MockV3Aggregator(8, 2000e8);

        MockV3Aggregator btcFeed =
            new MockV3Aggregator(8, 30000e8);

        // 4. Prepare arrays
        address[] memory tokens = new address[](2);
        tokens[0] = address(weth);
        tokens[1] = address(wbtc);

        address[] memory feeds = new address[](2);
        feeds[0] = address(ethFeed);
        feeds[1] = address(btcFeed);

        // 5. Deploy V1 implementation
        DSCEngineV1 implementationV1 =
            new DSCEngineV1();

        // 6. Initialize proxy
        bytes memory initializationData = abi.encodeCall(
            DSCEngineV1.initialize,
            (tokens, feeds, address(dsc))
        );

        ERC1967Proxy proxy = new ERC1967Proxy(
            address(implementationV1),
            initializationData
        );

        // 7. Transfer DSC ownership to proxy
        dsc.transferOwnership(address(proxy));

        // 8. Mint mock collateral to deployer
        weth.mint(deployer, 1000 ether);
        wbtc.mint(deployer, 1000 * 1e8);

        vm.stopBroadcast();

        // Deployment addresses
        console2.log("========== V1 DEPLOYMENT ==========");
        console2.log("Deployer:", deployer);
        console2.log("DSC:", address(dsc));
        console2.log("WETH:", address(weth));
        console2.log("WBTC:", address(wbtc));
        console2.log("ETH Feed:", address(ethFeed));
        console2.log("BTC Feed:", address(btcFeed));
        console2.log("V1 Implementation:", address(implementationV1));
        console2.log("Proxy:", address(proxy));
        console2.log("DSC Owner:", dsc.owner());
    }
}
