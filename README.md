# NFT 拍卖 · Foundry 练习工作区

这是原拍卖作业的独立 Solidity/Foundry 版本。保留原合约与 UUPS 代理结构，不需要 Node.js、npm 或 Hardhat。本项目把 OpenZeppelin 5.1.0、Chainlink 1.5.0 的聚合器接口和课程练习用的 forge-std 源码放在 `lib/`，避免为了跑练习另装 npm 依赖。

## 从哪几个文件开始看

| 文件 | 看点 |
|---|---|
| `foundry.toml` | 源码、测试路径，编译器，优化设置，Anvil RPC 别名 |
| `test/AuctionBid.t.sol` | 按「准备 → 执行 → 断言」读 NFT 上架、出价与最高出价人 |
| `script/DeployAuctionLocal.s.sol` | `run`、`startBroadcast`、逻辑合约与代理的部署 |
| `src/NFTAuction.sol` | 原拍卖逻辑，未为适配 Foundry 改写 |

## 1. 先跑 Forge，不开 Anvil

```sh
forge build
forge test -vv
forge test --gas-report
forge build --sizes --skip test --skip script
```

`build` 产生产物，不部署；`test` 自带模拟环境。第一次需要可用的 Solidity 0.8.28 编译器，缺失时 Forge 会尝试下载。如果离线且机器已有该编译器，可加 `--offline --use /path/to/solc-0.8.28`。

## 2. 再开 Anvil，用 Cast 确认连对链

终端 A：

```sh
anvil --hardfork cancun
```

终端 B（在本项目目录）：

```sh
RPC=http://127.0.0.1:8545
cast chain-id --rpc-url "$RPC"            # 应为 31337
cast rpc eth_accounts --rpc-url "$RPC"    # 只列本地测试账户地址
```

下方 `SENDER` 填上一步任意一个 Anvil 测试地址，不填私钥。另开过 Anvil 或改了端口，就用实际地址：

```sh
SENDER=0x你的Anvil测试账户地址
forge script script/DeployAuctionLocal.s.sol:DeployAuctionLocal --rpc-url "$RPC" --sender "$SENDER"
forge script script/DeployAuctionLocal.s.sol:DeployAuctionLocal --rpc-url "$RPC" --sender "$SENDER" --unlocked --broadcast
```

第一条只模拟；第二条才向**本机** Anvil 发送部署交易。脚本要求 Chain ID 为 31337，并部署模拟 ETH/USD 预言机，**不要拿它部署到公开网**。不要在公开网复用 Anvil 的测试账户或私钥。

## 3. 用 Cast 看部署结果

复制部署输出中的 `Auction proxy` 和 `Mock ETH/USD feed` 地址：

```sh
PROXY=0x本地拍卖代理地址
FEED=0x本地模拟预言机地址
cast code "$PROXY" --rpc-url "$RPC"
cast call "$PROXY" 'owner()(address)' --rpc-url "$RPC"
cast call "$FEED" 'latestRoundData()(uint80,int256,uint256,uint256,uint80)' --rpc-url "$RPC"
cast --to-unit 1000000000000000000 ether
```

代理有代码、owner 是部署者；报价第二项是 `300000000000`，按 8 位精度等于 3000 USD。金额换算命令不访问链。想练 ABI 编码，可用 `cast abi-encode` 查看参数数据，用 `cast calldata` 查看带函数选择器的完整调用数据；两者都不发送交易。

## 4. 课件里剩下的边界

- **分叉**按指定区块向远端 RPC 读取数据，本地模拟的写入不回传。本项目的默认练习不需要远端 RPC。
- **源码验证**与部署独立。Etherscan 比对源码编译产物和已部署的字节码，不是安全审计。本地 Anvil 练习不用 Etherscan。
- **消息签名**和发交易是两回事；在学习项目中只用测试账户。不要把助记词或私钥保存进仓库。

## 5. 测试对应到课件

| 文件 | 可以逐个跑的场景 |
|---|---|
| `test/AuctionBid.t.sol` | 最小例子：用 1 ETH 出价并断言最高出价人 |
| `test/AuctionLifecycle.t.sol` | 初始化和 NFT 托管、起拍价与支付校验、ETH/USDC 换算与竞争、原币退款、取消、超时、流拍、成交与平台费、UUPS 升级和一口价、模糊测试 |
| `test/FoundryTools.t.sol` | 环境变量类型、地址和标签、拨时间和区块、准备余额和模拟调用者、广播范围、ABI 编码、消息签名、记录和解码 ERC721 事件 |
| `test/AuctionFork.t.sol` | 固定区块读真实节点的预言机数据，写操作留在分叉本地；不配置时主动跳过 |

```sh
forge test --match-path test/FoundryTools.t.sol -vv
forge test --match-test test_UsdcOutbidsEthAndOldBidderWithdrawsBeforeExpiry -vv
forge test --match-test testFuzz_UsdQuoteUsesExpectedScale -vv
```

分叉课例只需提供三个变量：`LESSON_FORK_RPC_URL`（节点 URL）、`LESSON_FORK_BLOCK`（回放的区块高度）、`LESSON_FORK_FEED`（该链在那个高度已有的 ETH/USD 预言机地址）。再执行 `forge test --match-path test/AuctionFork.t.sol -vv`。指定历史高度时，节点必须能提供该高度的历史状态。不需要私钥，也不要加 `--broadcast`。

编译配置、`forge build`、`cast`、Anvil 常驻服务和 Etherscan 验证属于命令行或部署流程，不是 Solidity 合约单测；对应上面的联调步骤。学习时建议先跑最小用例，再看带 `setUp()` 的完整生命周期测试。
