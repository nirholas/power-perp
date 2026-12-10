# PowerPerp

PowerPerp is a Uniswap v4 hook that replaces a pool's swap curve with a weighted geometric-mean curve (`x^w * y^(1-w) = k`), so a liquidity provider picks how much of the price move they want instead of always getting the square root of it. The weight, swap fee and share token are fixed at deployment, one hook serves one pool, and it has no owner. Unaudited.

- **Site:** https://power-perp.pages.dev
- **Catalogue:** https://hookforge.pages.dev
- **Contract:** [`src/hooks/PowerPerpHook.sol`](src/hooks/PowerPerpHook.sol)
- **Licence:** Apache-2.0

## What it does

| | |
| --- | --- |
| Curve | Weighted geometric mean `x^w * y^(1-w) = k`, `w` = `weight0Bps / 10000` on currency0. `5000` is the ordinary constant-product pool. |
| Callbacks | `beforeInitialize`, `beforeAddLiquidity`, `beforeRemoveLiquidity`, `beforeSwap`, `beforeSwapReturnsDelta` (5 of 14). Mask `0x2a88`. |
| Fee | One static fee, `swapFeeBps`, fixed at deployment. It stays in the reserves for providers; the hook keeps nothing for itself. |
| Where the funds sit | In the hook, as ERC-6909 claims on the `PoolManager`. Providers hold an ERC-20 share token and burn it to withdraw pro rata. |
| Pools served | Exactly one. The first pool that initializes with the hook binds it. |
| Admin | None. No owner, pause, upgrade path or parameter setter in the contract. |

## How it works

Hold the weighted geometric mean constant, `x^w * y^(1-w) = k`, where `x` and `y` are the hook's reserves of currency0 and currency1 and `w` is the weight on currency0. A provider's value, measured in currency1, then moves with `price^w`, where `price` is currency0 priced in currency1. A test pins this: after a large trade the 80% pool's value follows the price move to the power 0.8 and the 50% pool's to the power 0.5, within the fee.

- At `w = 0.5` that is the square root every constant-product pool gives.
- At `w = 0.8` the pool holds mostly currency0 and the provider keeps most of its move.
- At `w = 0.2` the pool is mostly currency1 and the provider is nearly flat to currency0.

Selling `dx` of currency0 into the pool returns `dy = y * (1 - (x / (x + dx))^(w / (1 - w)))`. The exponent is a real number, so the maths runs in 60.18 fixed point on PRB Math's `pow`, and every quote rounds against the trader. That includes the power itself: `pow` is an approximation whose error on a dust trade can exceed the trade, so each power is widened by `MAX_POW_RELATIVE_ERROR` (one part in 10^14, Balancer's figure) in the direction that favours the pool, and a same-block round trip never pays the trader.

The fee is charged on the unspecified side of the swap: it trims what the trader receives on an exact-input swap and is added to what the trader pays on an exact-output swap (rounded up). It joins the reserves, so providers earn it through their shares. `quote`, `quoteGross` and `quoteFee` return the numbers a swap will settle at.

The hook replaces the swap in `beforeSwap`: it takes the whole specified amount, settles the quoted amount and returns a delta, so v4's own swap step has nothing left to price and the pool key's `fee` field is never charged. Liquidity does not use ticks. Providers call `addLiquidity` and `removeLiquidity` on the hook itself (the `PoolManager` path reverts with `LiquidityOnlyViaHook`), the first deposit mints the geometric mean of what it supplied (1000 shares locked in the hook for good), and later deposits are trimmed to the reserve ratio, with the amounts taken rounded up so rounding never moves value from the providers already in to the one joining. Shares go to the account that called `addLiquidity`, so a router depositing for someone else receives them.

## Prior art

Weighted geometric-mean pools are Balancer's, and have been since 2020. The contribution here is bringing the same invariant to Uniswap v4 as a custom curve behind a hook, so a provider can choose their exposure to the pair they quote. The maths is deliberately the well-understood one.

## Where it does not help

A weighted pool is more exposed to one side by construction, so a provider who picks a high weight and is wrong about direction loses more than a constant-product provider would. That is the point of the parameter, not a defect, but it does mean the weight is a directional view and should be chosen as one. Gas is also higher than a constant-product pool: every quote evaluates a real-exponent `pow`, which costs a few thousand gas more than a multiply.

## Using it

The weight, fee and share token are constructor arguments, fixed for the life of the hook. Deploy one hook per pool, then initialize the pool with the hook's address in the key.

```solidity
// Weight 80% on currency0, 0.30% fee, ERC-20 share token "PowerPerp LP".
PowerPerpHook hook = new PowerPerpHook{salt: salt}(poolManager, 8_000, 30, "PowerPerp LP", "PPERP-LP");

poolManager.initialize(key, startingSqrtPriceX96); // key.hooks = IHooks(address(hook))

// Liquidity goes through the hook, not the PoolManager.
hook.addLiquidity(
    BaseCustomAccounting.AddLiquidityParams({
        amount0Desired: 100e18,
        amount1Desired: 100e18,
        amount0Min: 0,
        amount1Min: 0,
        deadline: block.timestamp + 1,
        tickLower: 0,
        tickUpper: 0,
        userInputSalt: bytes32(0)
    })
);
```

On a live chain the hook address must carry the flag bits, so `script/Deploy.s.sol` mines a CREATE2 salt and reads the constructor arguments from the environment (see Deploy below). Swaps then go through any v4 router; read `hook.quote(zeroForOne, exactInput, amount)` first.

### Parameters

| Parameter | Unit | Limits |
| --- | --- | --- |
| `weight0Bps` | Basis points of weight on currency0 (`5000` = 50%). | 1000 to 9000 inclusive, else `InvalidWeight()`. |
| `swapFeeBps` | Basis points of the curve's quoted amount. | Below 10000, else `InvalidFee()`. Nothing else bounds it, so a deployer can set a fee of 99.99%. |
| `shareName`, `shareSymbol` | Name and symbol of the ERC-20 liquidity share token. | Any strings. |

The `sqrtPriceX96` passed to `initialize` is not read by the curve. The hook's price is its reserve ratio (`spotPrice()`, in 18 decimals), and a pool with no liquidity cannot be quoted (`NoLiquidity()`).

## What it does not do

- It does not serve more than one pool. A second `initialize` with the same hook reverts (`AlreadyInitialized`), so deploy one hook per pool.
- It does not use ticks or ranges. There is no concentrated liquidity: the curve covers the whole price range.
- It does not let the weight or fee change after deployment, and has no owner to change anything.
- It does not take a fee for itself. The only fee is `swapFeeBps`, and it stays in the reserves.
- It does not give a provider the constant-product exposure. A provider at a high weight is a directional bet on currency0 and loses more than a constant-product provider if that bet is wrong.
- It does not make `addLiquidity` credit anyone but the caller. Shares are minted to `msg.sender`.

## What it reverts with

| Error | Meaning |
| --- | --- |
| `AlreadyInitialized()` | Hook was already initialized. |
| `AmountTooSmall()` | A deposit was too small to mint any shares, or a withdrawal too small to return anything. |
| `ERC20InsufficientAllowance(address,uint256,uint256)` | Indicates a failure with the `spender`’s `allowance`. Used in transfers. |
| `ERC20InsufficientBalance(address,uint256,uint256)` | Indicates an error related to the current `balance` of a `sender`. Used in transfers. |
| `ERC20InvalidApprover(address)` | Indicates a failure with the `approver` of a token to be approved. Used in approvals. |
| `ERC20InvalidReceiver(address)` | Indicates a failure with the token `receiver`. Used in transfers. |
| `ERC20InvalidSender(address)` | Indicates a failure with the token `sender`. Used in transfers. |
| `ERC20InvalidSpender(address)` | Indicates a failure with the `spender` to be approved. Used in approvals. |
| `ExpiredPastDeadline()` | A liquidity modification order was attempted to be executed after the deadline. |
| `InsufficientInitialLiquidity()` | The first deposit must exceed the permanently locked minimum. |
| `InsufficientReserves()` | The pool cannot fill this swap without emptying the side being bought. |
| `InvalidFee()` | The fee must be below 100%. |
| `InvalidNativePayer(address)` | The native currency was settled on behalf of a `payer` other than the contract paying it. |
| `InvalidNativeValue()` | Native currency was not sent with the correct amount. |
| `InvalidWeight()` | The weight must leave both sides a real share; a pool weighted entirely to one side is not a pool. |
| `LiquidityOnlyViaHook()` | Liquidity was attempted to be added or removed via the `PoolManager` instead of the hook. |
| `NoLiquidity()` | A quote was requested against an empty pool. |
| `PoolNotInitialized()` | Pool was not initialized. |
| `SafeERC20FailedOperation(address)` | An operation with an ERC-20 token failed. |
| `TooMuchSlippage()` | Principal delta of liquidity modification resulted in too much slippage. |

## The callbacks it claims

Uniswap v4 reads a hook's permissions from the low fourteen bits of its own address, which is why deploying one means mining a CREATE2 salt. This hook claims 5 of the fourteen:

- `beforeInitialize`
- `beforeAddLiquidity`
- `beforeRemoveLiquidity`
- `beforeSwap`
- `beforeSwapReturnsDelta`

Mask: `0x2a88`, so every deployment of this hook has an address ending in those bits.

## It says what it is, on-chain

Every hook in this family implements `IHookMetadata`: four view functions that let an indexer, a wallet, a router or an agent identify a hook from its address alone, with no registry in the loop.

```bash
cast call $HOOK "hookName()(string)"    # PowerPerp
cast call $HOOK "hookVersion()(string)" # 1.0.0
cast call $HOOK "specURI()(string)"     # the machine-readable manifest
cast call $HOOK "hookTags()(string[])"  # curve, custom-curve, weighted, lp-economics, exposure
```

The manifest this repository ships as [`hook.json`](hook.json) is what `specURI()` points at.

## Build and test

```bash
git clone --recurse-submodules https://github.com/nirholas/power-perp
cd power-perp
forge build
forge test
```

Foundry (the tests here run on 1.10.1), Solidity 0.8.26, EVM version `cancun` (Uniswap v4 requires transient storage).

## Deploy

```bash
# Dry run: mines the salt and prints the address without sending anything.
forge script script/Deploy.s.sol --rpc-url $RPC_URL

# For real.
forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast --verify
```

Needs `PRIVATE_KEY`, `WEIGHT0_BPS`, `SWAP_FEE_BPS`, `SHARE_NAME` and `SHARE_SYMBOL` in the environment (copy `.env.example`) and a funded deployer on the target chain. See [`docs/deploying.md`](docs/deploying.md).

## Status

**Unaudited.** It extends OpenZeppelin's `BaseCustomCurve` hook base and is tested against a real `PoolManager` (20 Foundry tests). No third party has reviewed it. Read "where it does not help" above before putting money behind it. Not affiliated with Uniswap Labs.

## FAQ

### What is a weighted pool and how is PowerPerp different from a normal Uniswap pool?

A normal v4 pool is constant-product (`x * y = k`) inside concentrated ranges, which gives a provider a payoff proportional to the square root of the price. PowerPerp holds `x^w * y^(1-w)` constant instead, so the provider's value moves with `price^w`. The weight `w` is chosen when the hook is deployed.

### Is this a perpetual futures product?

No. Despite the name there is no leverage, funding rate, margin or liquidation in the contract. It is an AMM curve whose weight sets the provider's exposure to the price of currency0.

### Which weight should I pick?

`5000` reproduces the constant-product exposure. Above it you hold more currency0 and keep more of its move up or down; below it you are closer to flat against currency0. The contract accepts 1000 to 9000. The weight is a directional view: pick it as one.

### Can one deployment serve several pools?

No. The hook binds to the first pool that initializes with it and refuses a second one. Deploy one hook per pool, each with its own weight, fee and share token.

### How do I add or remove liquidity?

Call `addLiquidity` and `removeLiquidity` on the hook, not on the `PoolManager` (that path reverts with `LiquidityOnlyViaHook`). You receive ERC-20 shares at `msg.sender`, burn them to withdraw both tokens pro rata, and the first deposit locks 1000 shares in the hook permanently. `tickLower` and `tickUpper` are ignored.

### Who gets the swap fee?

Liquidity providers. The fee stays in the hook's reserves, so each share is worth more after a swap. The hook has no fee recipient and no owner.

### Is it audited or deployed?

It is unaudited, and nothing in this repository is a deployment: `hook.json` lists no deployed addresses. Deploy it yourself with `script/Deploy.s.sol`.

### What does it cost in gas compared with a constant-product pool?

More. Every quote evaluates a real-exponent `pow` in 60.18 fixed point. The contract's own notes put the difference at a few thousand gas per quote; this repository does not benchmark it.

### How do I deploy it?

Set `WEIGHT0_BPS`, `SWAP_FEE_BPS`, `SHARE_NAME` and `SHARE_SYMBOL` (see `.env.example`) plus `PRIVATE_KEY` and `RPC_URL`, then run `forge script script/Deploy.s.sol --rpc-url $RPC_URL` for a dry run and add `--broadcast --verify` to send it. `test/DeployScript.t.sol` proves the script's arguments are the ones the hook constructor accepts.

<!-- three.ws:growth -->
## More from the same author

- [All repositories by nirholas](https://github.com/nirholas/nirholas#readme): the full catalog, grouped by topic
- [three.ws](https://three.ws): the platform for 3D AI agents with Solana wallets, a skill marketplace and x402 payments
- Questions or ideas: [open an issue](https://github.com/nirholas/power-perp/issues) or [start a discussion](https://github.com/nirholas/power-perp/discussions)

<!-- /three.ws:growth -->

<!-- nirholas:watermark -->

---

<p align="center">
  Built by <a href="https://github.com/nirholas"><b>nirholas</b></a> · <a href="https://x.com/nichxbt">@nichxbt</a> · <a href="https://github.com/nirholas">github.com/nirholas</a>
</p>

<!-- /nirholas:watermark -->
