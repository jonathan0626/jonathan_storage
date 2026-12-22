<picture>
  <source media="(max-width: 640px)" srcset="./docs/images/cover-mobile.webp">
  <img src="./docs/images/cover.webp" width="100%" alt="Linked Storage · FiveM">
</picture>

Purchase a personal safe once and access the same **10 kg, 5-slot** inventory from three locations. Each location can charge a different price. The server checks proximity and ownership before opening a safe.

<p align="center">
  <a href="#install">Install</a> &nbsp;·&nbsp;
  <a href="#locations">Locations</a> &nbsp;·&nbsp;
  <a href="#inventory">Inventory</a> &nbsp;·&nbsp;
  <a href="#verify">Verify</a>
</p>

<p align="center">
  <picture>
    <source media="(max-width: 640px)" srcset="./docs/images/purchase-mobile.webp">
    <img width="100%" src="./docs/images/guide.webp" alt="Press E at a safe to review the price, weight limit, slot count and linked locations">
  </picture>
</p>

## Install

Use a FiveM server with **OneSync**, ESX Legacy, ox_lib, oxmysql and ox_inventory. Install the resource in `resources/[local]/jonathan_storage` and start it after its dependencies.

```cfg
ensure oxmysql
ensure ox_lib
ensure es_extended
ensure ox_inventory
ensure jonathan_storage
```

**Existing servers** · Back up your database and keep the original `stashId`, owner mode and ESX character identifiers. On first access, [ownership.lua](ownership.lua) checks for a matching legacy stash and records its owner without rewriting the contents. An empty stash that was already purged before upgrading has no legacy row to import.

**Database** · Startup creates `jonathan_storage_ownership` to retain purchases even when empty inventories are cleaned up. The database user needs permission to create this table, read and insert ownership records, and read `ox_inventory`. No separate SQL import is required.

## Locations

| Site | Coordinates | Purchase price |
| --- | --- | ---: |
| 01 | `-570.36, -170.82, 38.18` | 5,000 |
| 02 | `2340.16, 3136.35, 48.21` | 5,000 |
| 03 | `-3588.78, -4012.86, 57.51` | 3,000 |

Press **E** within three metres to review the local price. Confirm to buy, or use **Esc** to leave the preview. After purchase, **E** opens the inventory at any linked site. Closing a submitted purchase does not cancel the transaction.

Edit [config.lua](config.lua) to move the safes or adjust prices. All three default sites use `PTSD` with a separate inventory for each character. Linked sites must agree on ownership mode, slot count and capacity in grams. Cash uses the ESX wallet. To charge vouchers, set `purchaseByMoney = false` and configure a plain, stackable item and count.

## Inventory

The default uses the native ox_inventory interface. The optional two-column panel lets players choose a slot, enter a quantity and transfer items in either direction. Enable it with `Config.useCustomInventoryUI = true`.

<p align="center">
  <picture>
    <source media="(max-width: 640px)" srcset="./docs/images/inventory-mobile.webp">
    <img width="760" src="./docs/images/inventory.webp" alt="Optional inventory interface with a selected water stack and quantity control">
  </picture>
</p>

**Choosing a stack** · Each row shows its slot number. The selection includes the source and slot so you can tell two identical stacks apart. If another player changes the selected stack in a shared safe, the panel refreshes and asks you to select again.

The [transfer adapter](inventory.lua) compares the item's name, label, count and metadata with a private snapshot kept on the server for up to two minutes. It rechecks the character and distance after checking capacity, before removing items. A failed addition triggers an attempt to restore the original slot. Keep the native interface for nested containers or servers that depend on custom swap hooks.

<details>
<summary>Original in-game screenshots</summary>

<p align="center">
  <img width="37%" src="./docs/images/safe-original.png" alt="Original safe and in-world prompt">
  <img width="48%" src="./docs/images/purchase-original.png" alt="Original 3,000-point purchase screen">
</p>

The safe artwork is based on these captures. The redesigned panels above use sample data.

</details>

## Verify

From the resource directory, run the simulated server, client and panel tests with Lua 5.4 and Node.js 20 or later.

```sh
lua tests/run.lua
node --test tests/nui.test.cjs
```

Before going live, test an existing character and a new buyer on a development server. Verify that a second location opens the same safe without charging again, then check another character, a full inventory and a restart. ESX payments and SQL writes are separate operations. Review the server log if a refund or item restoration fails.

<p align="center">
  <a href="https://github.com/jonathan0626#fivem-scripts"><picture><source media="(max-width: 720px)" srcset="./docs/images/j-tech/all-mobile.svg"><img width="100%" src="./docs/images/j-tech/all.svg" alt="J-Tech Scripts — All 12 FiveM scripts"></picture></a><br>
  <a href="https://github.com/jonathan0626/jonathan_items"><picture><source media="(max-width: 720px)" srcset="./docs/images/j-tech/items-mobile.svg"><img width="33.33%" src="./docs/images/j-tech/items.svg" alt="Item Packs — Preview and redeem"></picture></a><a href="https://github.com/jonathan0626/jonathan_propmenu"><picture><source media="(max-width: 720px)" srcset="./docs/images/j-tech/propmenu-mobile.svg"><img width="33.33%" src="./docs/images/j-tech/propmenu.svg" alt="Prop Menu — Inspect 3D models"></picture></a><a href="https://github.com/jonathan0626/jonathan_afk"><picture><source media="(max-width: 720px)" srcset="./docs/images/j-tech/afk-mobile.svg"><img width="33.33%" src="./docs/images/j-tech/afk.svg" alt="AFK Rewards — Timed payouts"></picture></a>
</p>
