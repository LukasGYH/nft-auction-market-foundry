// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {VmSafe} from "forge-std/Vm.sol";
import {AuctionNFT} from "../src/AuctionNFT.sol";

contract CallerProbe {
    function caller() external view returns (address) {
        return msg.sender;
    }
}

contract FoundryToolsTest is Test {
    function test_EnvironmentReadersParseByType() public {
        vm.setEnv("AUCTION_LESSON_UINT", "3000");
        vm.setEnv("AUCTION_LESSON_ADDRESS", "0x00000000000000000000000000000000000000a1");
        vm.setEnv("AUCTION_LESSON_STRING", "ETH/USD");
        assertEq(vm.envUint("AUCTION_LESSON_UINT"), 3000);
        assertEq(vm.envAddress("AUCTION_LESSON_ADDRESS"), address(0xA1));
        assertEq(vm.envString("AUCTION_LESSON_STRING"), "ETH/USD");
    }

    function test_AddrAndLabelDoNotChangeTheWalletAddress() public {
        // 仅测试数字，不从任何真实钱包读取私钥。
        address account = vm.addr(0xA11CE);
        vm.label(account, unicode"课程买家");
        emit log_named_string("label", vm.getLabel(account));
        assertEq(account, vm.addr(0xA11CE));
        assertEq(vm.getLabel(account), unicode"课程买家");
        emit log_named_string("label", vm.getLabel(account));
        emit log_named_address("address", account);
        emit log_named_uint("balance (wei)", account.balance);
    }

    function test_WarpAndRollChangeDifferentFields() public {
        vm.warp(1000);
        vm.roll(42);
        vm.warp(1200);
        assertEq(vm.getBlockTimestamp(), 1200);
        assertEq(vm.getBlockNumber(), 42);

        vm.roll(47);
        assertEq(vm.getBlockNumber(), 47);
        assertEq(vm.getBlockTimestamp(), 1200);
    }

    function test_DealSetsBalanceRatherThanAddingIt() public {
        address bidder = makeAddr("funded-buyer");
        vm.deal(bidder, 2 ether);
        vm.deal(bidder, 1 ether);
        assertEq(bidder.balance, 1 ether);
    }

    function test_PrankVersusStartPrank() public {
        CallerProbe probe = new CallerProbe();
        address bidder = makeAddr("pretend-buyer");

        vm.prank(bidder);
        assertEq(probe.caller(), bidder);
        assertEq(probe.caller(), address(this));

        vm.startPrank(bidder);
        assertEq(probe.caller(), bidder);
        assertEq(probe.caller(), bidder);
        vm.stopPrank();
        assertEq(probe.caller(), address(this));
    }

    function test_BroadcastWindowUsesTheSelectedSenderInSimulation() public {
        CallerProbe probe = new CallerProbe();
        address sender = makeAddr("broadcast-demo");
        vm.startBroadcast(sender);
        (VmSafe.CallerMode mode, address activeSender,) = vm.readCallers();
        vm.stopBroadcast();
        assertEq(uint256(mode), uint256(VmSafe.CallerMode.RecurrentBroadcast));
        assertEq(activeSender, sender);
        assertEq(probe.caller(), address(this));
    }

    function test_AbiParametersVersusCompleteCallData() public pure {
        address to = address(0xA1);
        bytes memory argsOnly = abi.encode(to, uint256(1000));
        bytes memory callData = abi.encodeWithSignature("transfer(address,uint256)", to, 1000);
        // Cast abi-encode 相当于上面的 argsOnly；Cast calldata 相当于完整 callData。
        assertEq(argsOnly.length, 64);
        assertEq(callData.length, 68);
        assertEq(bytes4(callData), bytes4(0xa9059cbb));
    }

    function test_SignAndVerifyMessageWithoutSendingTransaction() public pure {
        // 仅本地测试用密钥，签的是消息，不是转账交易。
        uint256 lessonKey = 0xA11CE;
        bytes32 digest = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n5", "Hello"));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(lessonKey, digest);
        assertEq(ecrecover(digest, v, r, s), vm.addr(lessonKey));
    }

    function test_RecordAndDecodeNftTransferEvent() public {
        AuctionNFT token = new AuctionNFT("Tool Demo", "TOOLS");
        address buyer = makeAddr("log-buyer");
        vm.recordLogs();
        uint256 minted = token.mint(buyer, "ipfs://demo");

        VmSafe.Log[] memory logs = vm.getRecordedLogs();
        for (uint256 i; i < logs.length; ++i) {
            if (logs[i].emitter != address(token) || logs[i].topics.length != 4) continue;
            if (logs[i].topics[0] != keccak256("Transfer(address,address,uint256)")) continue;
            assertEq(logs[i].topics[1], bytes32(0));
            assertEq(logs[i].topics[2], bytes32(uint256(uint160(buyer))));
            assertEq(uint256(logs[i].topics[3]), minted);
            return;
        }
        fail("ERC721 Transfer log not found");
    }
}
