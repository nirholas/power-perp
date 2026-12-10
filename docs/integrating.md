# Integrating PowerPerp

## From Solidity

```solidity
import {PowerPerpHook} from "power-perp/src/hooks/PowerPerpHook.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";

PoolKey memory key = PoolKey({
    currency0: currencyA,          // must sort below currency1
    currency1: currencyB,
    fee: 3000,
    tickSpacing: 60,
    hooks: IHooks(address(hook))
});

poolManager.initialize(key, startingSqrtPriceX96);
```

The hook is deployed with its terms as constructor arguments: `new PowerPerpHook{salt: salt}(poolManager, 8_000, 30, "PowerPerp LP", "PPERP-LP")` is an 80% weight on currency0, a 0.30% fee and the share token's name and symbol. One hook serves one pool, and the pool key's `fee` field is never charged because the hook settles the swap itself; the fee is the hook's `swapFeeBps`. Liquidity goes through `hook.addLiquidity` and `hook.removeLiquidity`, not the `PoolManager`.

## From TypeScript

`@hookforge/sdk` is not published to npm. Build it from a clone of [HookForge](https://github.com/nirholas/hookforge) (`npm run build -w @hookforge/registry -w @hookforge/sdk`).

```ts
import {getHook, hookAddress, poolKeyFor, poolId} from "@hookforge/sdk";

const hook = getHook("power-perp");
const address = hookAddress("power-perp", 8453);              // Base
const key = poolKeyFor({
  hook: address,
  currencyA: USDC,
  currencyB: WETH,
  tickSpacing: 60,
});
console.log(poolId(key));
```

## Identifying the hook from an address

Any caller holding only a hook address can find out what it is, without a registry:

```solidity
IHookMetadata(hookAddress).hookName();   // "PowerPerp"
IHookMetadata(hookAddress).specURI();    // points at hook.json
```

The permission bits are in the address itself, so a caller can also decode what the hook participates in with no call at all:

```ts
import {permissionsOf} from "@hookforge/sdk";
permissionsOf(address);
```

## Things that will bite you

- **Deterministic addresses are not deployments.** An address published before a deploy is where the hook *will* be. There is no code at it until the deploy runs.

More at https://power-perp.pages.dev.
