# AGENTS.md

Operating notes for AI coding agents (Claude Code, Codex, Cursor, Copilot and others) working in this repository. Everything here is derived from the files actually in the tree, so trust it over guesses, and update it when the facts change.

## What this repository is

PowerPerp is a Uniswap v4 hook that replaces a pool's swap curve with a weighted geometric-mean curve (x^w * y^(1-w) = k), so a liquidity provider picks their exposure to the price move. Weight, fee and share token are fixed at deployment; one hook serves one pool; no owner. Unaudited.

- Homepage: https://power-perp.pages.dev
- Source: https://github.com/nirholas/power-perp
- Primary language: Solidity
- License: Apache License 2.0 (see the LICENSE file)

## Repository layout

- `src/hooks/PowerPerpHook.sol`: the hook. Extends `src/base/ForgeCurveHook.sol` (share token, reserves) which extends OpenZeppelin's `BaseCustomCurve`.
- `src/libraries/WeightedMath.sol`: the invariant and swap maths on PRB Math 60.18 fixed point. `src/libraries/Chains.sol`: PoolManager addresses.
- `src/demo/`: a router and a token used only by the demo page and `script/DeployLocal.s.sol`.
- `test/PowerPerpHook.t.sol`, `test/DeployScript.t.sol`: the Foundry suites (20 tests). `test/utils/ForgeTest.sol` is the shared harness.
- `script/Deploy.s.sol`: mines the CREATE2 salt and deploys; reads its constructor arguments from the environment (`.env.example`).
- `hook.json`: the manifest `specURI()` points at. `web/`: the static site (`web/src/`, `node web/build.mjs` writes the gitignored `web/dist/`). `docs/`: deploying and integrating notes.
- `lib/`: git submodules (`git clone --recurse-submodules`). Do not edit them.

## Setup

```bash
git clone --recurse-submodules https://github.com/nirholas/power-perp
cd power-perp
```

There is no npm install step. `package.json` only has script wrappers.

## Commands

| Task | Command |
|---|---|
| build contracts | `forge build` |
| test | `forge test` (tests here ran on Foundry 1.10.1, Solidity 0.8.26, EVM `cancun`) |
| build the site | `node web/build.mjs` |
| dry-run deploy | `forge script script/Deploy.s.sol --rpc-url $RPC_URL` (needs `WEIGHT0_BPS`, `SWAP_FEE_BPS`, `SHARE_NAME`, `SHARE_SYMBOL`) |

## Rules specific to this repo

- The weight, fee and share token are constructor arguments: changing the constructor means changing `script/Deploy.s.sol`, `.env.example` and `test/DeployScript.t.sol` together.
- The hook's flags are `beforeInitialize | beforeAddLiquidity | beforeRemoveLiquidity | beforeSwap | beforeSwapReturnsDelta` (mask `0x2a88`). Tests, the deploy script and the README must agree.
- Never write "deployed" or "production": `hook.json` lists no deployments and the hook is unaudited.

Run `forge test` before you consider a change finished. If a command fails on code you did not touch, say so in your report instead of silently skipping it.

## Conventions

- `.env` files are gitignored; never commit credentials, and read configuration from environment variables.
- Commit messages follow Conventional Commits (`type(scope): summary`), matching the existing history.
- Read the surrounding code before adding to it, and match its naming, file organisation and error-handling style.
- Keep `README.md` accurate: if a change alters behaviour, commands or configuration, update the docs in the same commit.
- Do not leave TODO comments, stub functions, placeholder data or commented-out code behind. Finish what you start or leave it out.
- Small, focused commits with a subject line that describes the change, not the act of committing.

## Where to raise things

- Bugs and feature requests: https://github.com/nirholas/power-perp/issues
- Questions and ideas: https://github.com/nirholas/power-perp/discussions
- Security issues: report privately at https://github.com/nirholas/power-perp/security/advisories/new, never in a public issue.
