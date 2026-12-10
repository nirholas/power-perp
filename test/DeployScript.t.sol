// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.26;

import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";

import {PowerPerpHook} from "src/hooks/PowerPerpHook.sol";
import {DeployPowerPerp} from "script/Deploy.s.sol";
import {ForgeTest} from "./utils/ForgeTest.sol";

/// @notice The deploy script must hand the hook constructor arguments it accepts. The weight, swap fee and share
/// token name are constructor arguments that cannot change after deployment.
contract DeployScriptTest is ForgeTest {
    uint160 internal constant FLAGS = uint160(
        Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_ADD_LIQUIDITY_FLAG | Hooks.BEFORE_REMOVE_LIQUIDITY_FLAG
            | Hooks.BEFORE_SWAP_FLAG | Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG
    );

    DeployPowerPerp internal script;

    function setUp() public {
        setUpForge();
        script = new DeployPowerPerp();
    }

    /// @dev Process environment variables are shared by every test Foundry runs in parallel, so exactly one test
    /// touches the environment and the other exercises the hook constructor directly.
    function test_readsTheTermsFromTheEnvironmentAndTheHookAcceptsThem() public {
        vm.setEnv("WEIGHT0_BPS", "8000");
        vm.setEnv("SWAP_FEE_BPS", "30");
        vm.setEnv("SHARE_NAME", "PowerPerp LP");
        vm.setEnv("SHARE_SYMBOL", "PPERP-LP");

        (uint256 weight0Bps, uint256 swapFeeBps, string memory shareName, string memory shareSymbol) =
            script.termsFromEnv();
        assertEq(weight0Bps, 8_000);
        assertEq(swapFeeBps, 30);
        assertEq(shareName, "PowerPerp LP");
        assertEq(shareSymbol, "PPERP-LP");

        PowerPerpHook hook = PowerPerpHook(
            deployHookTo(
                "src/hooks/PowerPerpHook.sol:PowerPerpHook",
                FLAGS,
                abi.encode(address(manager), weight0Bps, swapFeeBps, shareName, shareSymbol)
            )
        );
        assertEq(hook.weight0Bps(), 8_000);
        assertEq(hook.swapFeeBps(), 30);
        assertEq(hook.name(), "PowerPerp LP");
        assertEq(hook.symbol(), "PPERP-LP");
    }
}
