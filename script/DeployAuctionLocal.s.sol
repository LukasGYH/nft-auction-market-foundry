// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Script, console2} from "forge-std/Script.sol";
import {AuctionNFT} from "../src/AuctionNFT.sol";
import {NFTAuction} from "../src/NFTAuction.sol";
import {AuctionProxy} from "../src/proxy/AuctionProxy.sol";
import {MockV3Aggregator} from "../src/mocks/MockV3Aggregator.sol";

/// @notice Anvil-only classroom deployment. Never deploy a mock oracle to a public network.
contract DeployAuctionLocal is Script {
    function run() external {
        require(block.chainid == 31337, "This script is for local Anvil only");
        vm.startBroadcast();
        (, address deployer,) = vm.readCallers();
        AuctionNFT nft = new AuctionNFT("Course NFT", "COURSE");
        MockV3Aggregator feed = new MockV3Aggregator(8, 3000_00000000, "ETH/USD");
        NFTAuction implementation = new NFTAuction();
        AuctionProxy proxy = new AuctionProxy(
            address(implementation),
            abi.encodeCall(NFTAuction.initialize, (deployer, address(feed), deployer))
        );
        vm.stopBroadcast();

        console2.log("AuctionNFT:", address(nft));
        console2.log("Mock ETH/USD feed:", address(feed));
        console2.log("Auction implementation:", address(implementation));
        console2.log("Auction proxy:", address(proxy));
    }
}
