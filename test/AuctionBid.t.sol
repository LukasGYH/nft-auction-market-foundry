// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {AuctionNFT} from "../src/AuctionNFT.sol";
import {NFTAuction} from "../src/NFTAuction.sol";
import {AuctionProxy} from "../src/proxy/AuctionProxy.sol";
import {MockV3Aggregator} from "../src/mocks/MockV3Aggregator.sol";

contract AuctionBidTest is Test {
    function test_EthBidBecomesHighestBid() public {
        // Arrange：部署拍卖代理，铸造并上架一张 NFT。
        AuctionNFT nft = new AuctionNFT("Course NFT", "COURSE");
        MockV3Aggregator feed = new MockV3Aggregator(8, 3000_00000000, "ETH/USD");
        NFTAuction implementation = new NFTAuction();
        AuctionProxy proxy = new AuctionProxy(
            address(implementation),
            abi.encodeCall(NFTAuction.initialize, (address(this), address(feed), address(this)))
        );
        NFTAuction auction = NFTAuction(address(proxy));
        address seller = makeAddr("seller");
        uint256 tokenId = nft.mint(seller, "ipfs://lesson");
        vm.startPrank(seller);
        nft.approve(address(proxy), tokenId);
        auction.createAuction(address(nft), tokenId, 2500 ether, 1 hours);
        vm.stopPrank();
        address bidder = makeAddr("bidder");
        vm.deal(bidder, 1 ether);

        // Act：下一笔调用模拟买家出价，附带 1 ETH。
        vm.prank(bidder);
        auction.placeBid{value: 1 ether}(1, address(0), 1 ether);

        // Assert：查实际的最高出价人。
        assertEq(auction.getAuction(1).highestBidder, bidder);
    }
}
