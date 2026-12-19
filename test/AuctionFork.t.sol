// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import {NFTAuction} from "../src/NFTAuction.sol";
import {AuctionProxy} from "../src/proxy/AuctionProxy.sol";

contract AuctionForkTest is Test {
    function test_ForkReadsOracleAndWritesOnlyLocalProxy() public {
        string memory rpc = vm.envOr("LESSON_FORK_RPC_URL", string(""));
        uint256 height = vm.envOr("LESSON_FORK_BLOCK", uint256(0));
        address feed = vm.envOr("LESSON_FORK_FEED", address(0));
        vm.skip(bytes(rpc).length == 0 || height == 0 || feed == address(0));

        uint256 forkId = vm.createSelectFork(rpc, height);
        assertEq(vm.activeFork(), forkId);
        assertEq(block.number, height);

        // RPC 只在需要时读取该区块的历史数据；不向远端广播。
        (, int256 price,,,) = AggregatorV3Interface(feed).latestRoundData();
        assertGt(price, 0);
        NFTAuction impl = new NFTAuction();
        NFTAuction local = NFTAuction(
            address(
                new AuctionProxy(
                    address(impl), abi.encodeCall(NFTAuction.initialize, (address(this), feed, address(this)))
                )
            )
        );
        address feeWallet = makeAddr("fork-fee-wallet");
        local.setFeeRecipient(feeWallet);
        assertEq(local.feeRecipient(), feeWallet);
        uint8 decimals = AggregatorV3Interface(feed).decimals();
        assertEq(local.getUsdValue(address(0), 1 ether), uint256(price) * 1e18 / 10 ** uint256(decimals));
    }
}
