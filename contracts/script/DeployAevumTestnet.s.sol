// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Script, console2} from "forge-std/Script.sol";
import {AevumPayRouter} from "../src/AevumPayRouter.sol";

/// @notice Deploys AevumPayRouter wired directly to live tUSD8 on QDay Aevum Testnet (Chain ID 44005).
contract DeployAevumTestnet is Script {
    // Verified live tUSD8 proxy on QDay Aevum Testnet (44005)
    address public constant AEVUM_TUSD8 = 0x456569838f1d43009A91ebA4263147Afd7233483;

    function run() external returns (AevumPayRouter router) {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(pk);
        router = new AevumPayRouter(AEVUM_TUSD8);
        vm.stopBroadcast();

        console2.log("=== AevumPay Deployment on QDay Aevum Testnet (44005) ===");
        console2.log("AevumPayRouter:", address(router));
        console2.log("Wired tUSD8:   ", AEVUM_TUSD8);
    }
}
