// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {AuctionNFT} from "../src/AuctionNFT.sol";
import {NFTAuction} from "../src/NFTAuction.sol";
import {NFTAuctionV2} from "../src/NFTAuctionV2.sol";
import {AuctionProxy} from "../src/proxy/AuctionProxy.sol";
import {MockV3Aggregator} from "../src/mocks/MockV3Aggregator.sol";
import {MockERC20} from "../src/mocks/MockERC20.sol";

contract AuctionLifecycleTest is Test {
    AuctionNFT nft;
    NFTAuction auction;
    MockV3Aggregator ethFeed;
    MockERC20 usdc;
    address seller;
    address alice;
    address bob;
    address treasury;
    uint256 tokenId;
    uint256 id;

    // JUnit 的 @BeforeEach：每个测试都从独立的拍卖环境开始。
    function setUp() public {
        vm.warp(1000);
        seller = makeAddr("seller");
        alice = makeAddr("alice");
        bob = makeAddr("bob");
        treasury = makeAddr("treasury");
        vm.deal(alice, 10 ether);
        vm.deal(bob, 10 ether);
        vm.deal(seller, 2 ether);

        nft = new AuctionNFT("Course NFT", "COURSE");
        ethFeed = new MockV3Aggregator(8, 3000_00000000, "ETH/USD");
        MockV3Aggregator usdcFeed = new MockV3Aggregator(8, 1_00000000, "USDC/USD");
        usdc = new MockERC20("Test USDC", "USDC", 6);
        NFTAuction impl = new NFTAuction();
        // 代理部署时执行 initialize；owner、ETH 报价和手续费收款方写在代理中。
        bytes memory init = abi.encodeCall(NFTAuction.initialize, (address(this), address(ethFeed), treasury));
        auction = NFTAuction(address(new AuctionProxy(address(impl), init)));
        auction.setPriceFeed(address(usdc), address(usdcFeed));
        usdc.mint(alice, 5000e6);
        usdc.mint(bob, 5000e6);

        tokenId = nft.mint(seller, "ipfs://lesson");
        vm.startPrank(seller);
        nft.approve(address(auction), tokenId);
        id = auction.createAuction(address(nft), tokenId, 2500e18, 1 hours);
        vm.stopPrank();
    }

    function test_InitializationAndEscrow() public view {
        NFTAuction.Auction memory item = auction.getAuction(id);
        assertEq(auction.owner(), address(this));
        assertEq(auction.feeRecipient(), treasury);
        assertEq(auction.version(), "1.0.0");
        assertEq(item.seller, seller);
        assertEq(item.tokenId, tokenId);
        assertEq(item.startPriceUsd, 2500e18);
        assertEq(item.endTime - item.startTime, 1 hours);
        assertEq(nft.ownerOf(tokenId), address(auction));
    }

    function test_RejectsZeroStartPrice() public {
        vm.expectRevert(NFTAuction.InvalidStartPrice.selector);
        vm.prank(seller);
        auction.createAuction(address(nft), tokenId, 0, 1 hours);
    }

    function test_RejectsDurationBelowMinimum() public {
        vm.expectRevert(NFTAuction.InvalidDuration.selector);
        vm.prank(seller);
        auction.createAuction(address(nft), tokenId, 2500e18, 59);
    }

    function test_EthBelowStartPriceRevertsAndDoesNotKeepFunds() public {
        uint256 beforeBid = alice.balance;
        vm.expectRevert(abi.encodeWithSelector(NFTAuction.BidBelowStartPrice.selector, 1500e18, 2500e18));
        _ethBid(alice, 0.5 ether);
        assertEq(alice.balance, beforeBid);
        assertEq(address(auction).balance, 0);
    }

    function test_EthDeclaredAmountMustMatchValue() public {
        vm.expectRevert(NFTAuction.InvalidBidPayment.selector);
        vm.prank(alice);
        auction.placeBid{value: 0.5 ether}(id, address(0), 1 ether);
    }

    function test_Erc20BidMustNotCarryEth() public {
        vm.expectRevert(NFTAuction.InvalidBidPayment.selector);
        vm.prank(bob);
        auction.placeBid{value: 1 wei}(id, address(usdc), 3500e6);
    }

    function test_SellerCannotBid() public {
        vm.expectRevert(NFTAuction.SellerCannotBid.selector);
        _ethBid(seller, 1 ether);
    }

    function test_CannotBidAtEndTime() public {
        vm.warp(auction.getAuction(id).endTime);
        vm.expectRevert(abi.encodeWithSelector(NFTAuction.AuctionAlreadyEnded.selector, id));
        _ethBid(alice, 1 ether);
    }

    function test_EqualDollarBidIsNotHigher() public {
        _ethBid(alice, 1 ether);
        vm.prank(bob);
        usdc.approve(address(auction), 3000e6);
        vm.expectRevert(abi.encodeWithSelector(NFTAuction.BidNotHighEnough.selector, 3000e18, 3000e18));
        vm.prank(bob);
        auction.placeBid(id, address(usdc), 3000e6);
        assertEq(usdc.balanceOf(bob), 5000e6);
    }

    function test_UsdcOutbidsEthAndOldBidderWithdrawsBeforeExpiry() public {
        _ethBid(alice, 1 ether);
        _usdcBid(bob, 3500e6);
        NFTAuction.Auction memory item = auction.getAuction(id);
        assertEq(item.highestBidder, bob);
        assertEq(item.paymentToken, address(usdc));
        assertEq(item.highestBidUsd, 3500e18);
        assertEq(auction.pendingReturns(alice, address(0)), 1 ether);
        assertLt(block.timestamp, item.endTime);
        uint256 beforeRefund = alice.balance;
        vm.prank(alice);
        auction.withdrawPendingReturn(address(0));
        assertEq(alice.balance, beforeRefund + 1 ether);
        assertEq(auction.pendingReturns(alice, address(0)), 0);
    }

    function test_EthOutbidsUsdcAndRefundPreservesOriginalCurrency() public {
        _usdcBid(alice, 2800e6);
        _ethBid(bob, 1 ether);
        assertEq(auction.pendingReturns(alice, address(usdc)), 2800e6);
        assertEq(auction.pendingReturns(alice, address(0)), 0);
        vm.prank(alice);
        auction.withdrawPendingReturn(address(usdc));
        assertEq(usdc.balanceOf(alice), 5000e6);
        assertEq(auction.pendingReturns(alice, address(usdc)), 0);
    }

    function test_CurrentHighestBidderCannotWithdraw() public {
        _ethBid(alice, 1 ether);
        vm.expectRevert(NFTAuction.NothingToWithdraw.selector);
        vm.prank(alice);
        auction.withdrawPendingReturn(address(0));
    }

    function test_OnlySellerCanCancel() public {
        vm.expectRevert(NFTAuction.NotAuctionSeller.selector);
        vm.prank(alice);
        auction.cancelAuction(id);
    }

    function test_SellerCancelsBeforeAnyBid() public {
        vm.prank(seller);
        auction.cancelAuction(id);
        assertEq(nft.ownerOf(tokenId), seller);
        assertTrue(auction.getAuction(id).ended);
    }

    function test_SellerCannotCancelAfterBid() public {
        _ethBid(alice, 1 ether);
        vm.expectRevert(NFTAuction.AuctionHasBids.selector);
        vm.prank(seller);
        auction.cancelAuction(id);
    }

    function test_CannotFinalizeBeforeExpiry() public {
        vm.expectRevert(abi.encodeWithSelector(NFTAuction.AuctionStillActive.selector, id));
        auction.endAuction(id);
    }

    function test_NoBidsAtExpiryReturnsNftToSeller() public {
        vm.warp(auction.getAuction(id).endTime);
        vm.prank(bob);
        auction.endAuction(id);
        assertEq(nft.ownerOf(tokenId), seller);
        assertTrue(auction.getAuction(id).ended);
    }

    function test_FinalizeEthPaysSellerAndFeeRecipientAndDeliversNft() public {
        uint256 sellerBefore = seller.balance;
        _ethBid(alice, 1 ether);
        vm.warp(auction.getAuction(id).endTime);
        vm.prank(bob);
        auction.endAuction(id);
        assertEq(nft.ownerOf(tokenId), alice);
        assertEq(treasury.balance, 0.015 ether);
        assertEq(seller.balance - sellerBefore, 0.985 ether);
        assertEq(address(auction).balance, 0);
    }

    function test_FinalizeUsdcPaysInUsdcNotEther() public {
        _usdcBid(bob, 3500e6);
        vm.warp(auction.getAuction(id).endTime);
        auction.endAuction(id);
        assertEq(nft.ownerOf(tokenId), bob);
        assertEq(usdc.balanceOf(treasury), 52_500_000);
        assertEq(usdc.balanceOf(seller), 3_447_500_000);
        assertEq(usdc.balanceOf(address(auction)), 0);
    }

    function test_FeeTierBoundaries() public view {
        (, uint16 low) = auction.calculateDynamicFee(1 ether, 1000e18 - 1);
        (, uint16 middle) = auction.calculateDynamicFee(1 ether, 1000e18);
        (, uint16 high) = auction.calculateDynamicFee(1 ether, 10_000e18);
        assertEq(low, 250);
        assertEq(middle, 150);
        assertEq(high, 50);
    }

    function test_OraclePriceUpdateAndUsdcDecimals() public {
        assertEq(auction.getUsdValue(address(0), 1 ether), 3000e18);
        ethFeed.updateAnswer(3500_00000000);
        assertEq(auction.getUsdValue(address(0), 1 ether), 3500e18);
        assertEq(auction.getUsdValue(address(usdc), 3500e6), 3500e18);
    }

    function test_RejectsNonPositiveOracleAnswer() public {
        ethFeed.updateAnswer(0);
        vm.expectRevert(abi.encodeWithSelector(NFTAuction.InvalidOraclePrice.selector, address(0)));
        auction.getUsdValue(address(0), 1 ether);
    }

    function test_RejectsUnconfiguredToken() public {
        address unknown = makeAddr("unconfigured-token");
        vm.expectRevert(abi.encodeWithSelector(NFTAuction.UnsupportedPaymentToken.selector, unknown));
        auction.getUsdValue(unknown, 1);
    }

    function test_OnlyOwnerCanUpgrade() public {
        NFTAuctionV2 impl = new NFTAuctionV2();
        vm.expectRevert(abi.encodeWithSignature("OwnableUnauthorizedAccount(address)", alice));
        vm.prank(alice);
        auction.upgradeToAndCall(address(impl), "");
        assertEq(auction.version(), "1.0.0");
    }

    function test_UpgradePreservesBidAndBuyNowSettlesAndQueuesRefund() public {
        _ethBid(alice, 1 ether);
        NFTAuctionV2 impl = new NFTAuctionV2();
        auction.upgradeToAndCall(address(impl), "");
        NFTAuctionV2 v2 = NFTAuctionV2(address(auction));
        assertEq(v2.version(), "2.0.0");
        assertEq(v2.getAuction(id).highestBidder, alice);
        assertEq(v2.getAuction(id).highestBidAmount, 1 ether);

        vm.prank(seller);
        v2.setBuyNowPrice(id, 4500e18);
        vm.prank(bob);
        v2.buyNow{value: 1.5 ether}(id, address(0), 1.5 ether);
        assertEq(nft.ownerOf(tokenId), bob);
        assertTrue(v2.getAuction(id).ended);
        assertEq(v2.pendingReturns(alice, address(0)), 1 ether);
    }

    // Fuzz：让 Forge 自己选择多组金额，不只跑一个固定样本。
    function testFuzz_UsdQuoteUsesExpectedScale(uint96 amount) public view {
        assertEq(auction.getUsdValue(address(0), uint256(amount)), uint256(amount) * 3000);
    }

    function _ethBid(address bidder, uint256 amount) internal {
        vm.prank(bidder);
        auction.placeBid{value: amount}(id, address(0), amount);
    }

    function _usdcBid(address bidder, uint256 amount) internal {
        vm.startPrank(bidder);
        usdc.approve(address(auction), amount);
        auction.placeBid(id, address(usdc), amount);
        vm.stopPrank();
    }
}
