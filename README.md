<div align="center">

# GroundedQoL — Grounded Quality-of-Life Mod & Live Map Radar

### 《禁闭求生 (Grounded)》体验增强工具箱

<p>
  <strong>All-in-one QoL mod for Steam <em>Grounded</em>: Live M-Map Milk Molar &amp; Resource/Creature Radar, Stack / Damage / Harvest Multipliers, Instant Free Build &amp; Craft, Death Inventory Protection &amp; Backpack Recovery — Co-op Friendly &amp; 100% Steam Achievement Safe.</strong>
</p>
<p>
  专为 Steam 版<strong>《禁闭求生 (Grounded)》</strong>打造的轻量级体验增强 Mod：内置<strong>游戏内悬浮菜单</strong>与 <strong>“M” 键大地图实时雷达</strong>，涵盖乳牙/全资源生物追踪、堆叠/伤害/采集倍率、无材料秒建免费制作、死亡保包与一键找包，<strong>支持多人联机且不影响 Steam 成就</strong>。
</p>

<p>
  <a href="https://github.com/XinLinYu/grounded-toolkit-mod/releases/latest">
    <img src="https://img.shields.io/github/v/release/XinLinYu/grounded-toolkit-mod?style=flat-square&color=0ea5e9&label=Latest%20Release" alt="Latest Release" />
  </a>
  <a href="https://github.com/XinLinYu/grounded-toolkit-mod/releases">
    <img src="https://img.shields.io/github/downloads/XinLinYu/grounded-toolkit-mod/total?style=flat-square&color=10b981&label=Downloads" alt="Total Downloads" />
  </a>
  <a href="https://github.com/XinLinYu/grounded-toolkit-mod/stargazers">
    <img src="https://img.shields.io/github/stars/XinLinYu/grounded-toolkit-mod?style=flat-square&color=f59e0b&label=Stars" alt="GitHub Stars" />
  </a>
  <a href="./LICENSE">
    <img src="https://img.shields.io/github/license/XinLinYu/grounded-toolkit-mod?style=flat-square&color=8b5cf6&label=License" alt="MIT License" />
  </a>
  <img src="https://img.shields.io/badge/Grounded-v1.4.7%20(Steam)-22c55e?style=flat-square&logo=steam&logoColor=white" alt="Grounded v1.4.7 Steam" />
  <img src="https://img.shields.io/badge/OS-Windows%2010%2F11%20x64-0078d4?style=flat-square" alt="Windows 10/11 64-bit" />
  <img src="https://img.shields.io/badge/Graphics-DX12%20%2F%20DX11-6366f1?style=flat-square" alt="DirectX 12 and DirectX 11" />
  <img src="https://img.shields.io/badge/Steam%20Achievements-100%25%20Safe-16a34a?style=flat-square" alt="Steam Achievements Safe" />
</p>

<p>
  <strong>🌐 Language / 语言切换：</strong>
  <a href="#english"><strong>English</strong></a>
  &nbsp;·&nbsp;
  <a href="#chinese"><strong>简体中文</strong></a>
  &nbsp;·&nbsp;
  <a href="#screenshots"><strong>Screenshots / 功能截图</strong></a>
  &nbsp;·&nbsp;
  <a href="https://github.com/XinLinYu/grounded-toolkit-mod/releases/latest"><strong>⬇️ Download v1.2.1 / 下载最新版</strong></a>
</p>

</div>

---

<a id="screenshots"></a>

## Feature Screenshots · 功能界面预览

> Press **`Insert`** or **`F8`** in-game to open the overlay menu · 游戏内按 **`Insert`** 或 **`F8`** 随时呼出功能菜单

| Stack, Combat Damage & Harvest Multipliers<br />核心倍率：堆叠上限 / 战斗伤害 / 采集入包与搬运 | Instant Free Build, Free Craft & Death Protection<br />无材料秒建 / 免费制作 / 死亡保包与一键找包 |
| :---: | :---: |
| <img src="./docs/images/menu-multipliers.png" alt="GroundedQoL v1.1.2 Core Multipliers Menu: Stack size 10x, Player & Enemy Combat Damage Base-to-Live readout, and Harvest & Hauling 3x multiplier" width="100%" /> | <img src="./docs/images/menu-build-death.png" alt="GroundedQoL v1.1.2 Instant Build, Free Crafting, Keep Inventory on Death, No Durability Penalty, and One-Click Backpack Recovery" width="100%" /> |
| **M-Map Tracker Catalog (436 Items) & Built-in Chinese IME**<br />**“M” 地图追踪面板（全图目录检索 + 顶层自绘中文候选条）** | **Hotkeys, Hybrid IME Mode & Co-op Host/Client Guide**<br />**快捷键、混合输入法模式与多人联机说明** |
| <img src="./docs/images/menu-map-tracker.png" alt="GroundedQoL v1.1.2 M-Map Resource and Creature Tracker with 436 catalog items, Resource Surveyor sync, and foreground self-drawn Chinese IME candidate bar" width="100%" /> | <img src="./docs/images/menu-shortcuts-coop.png" alt="GroundedQoL v1.1.2 Hotkeys, Hybrid IME Candidate Bar settings, and Co-op Multiplayer Host/Client sharing guide" width="100%" /> |

---

<a id="english"></a>

## English

> **Quick Jump:** [Highlights](#en-features) · [Installation](#en-install) · [Hotkeys & Menu](#en-hotkeys) · [Co-op Multiplayer](#en-coop) · [FAQ](#en-faq) · [Changelog](#en-changelog) · [Build from Source](#en-dev) · [切换到简体中文](#chinese)

**GroundedQoL** is a lightweight, zero-bloat Quality-of-Life (QoL) toolbox mod for the **Steam edition of *Grounded***, combining a native **DirectX 12 / DirectX 11 Dear ImGui overlay** with an **RE-UE4SS Lua gameplay engine**.

Every multiplier and toggle can be adjusted live in-game without ever switching your save to Custom Game mode — keeping **Steam achievements 100% unlocked**.

> [!NOTE]
> **In-Game UI Language:** The in-game overlay menu labels are currently in Simplified Chinese, while the M-Map resource & creature search box natively supports **bilingual English and Chinese queries** (e.g., `Mint`, `Wolf Spider`, `Acorn`, `Quartzite`, `Clay`, `Black Widow`).

<a id="en-features"></a>

### Core Features

#### 1. Live "M" Map Milk Molar & Full-World Resource / Creature Radar
- **Out-of-the-Box Milk Molar Overlay**: Press `M` to open the native world map and immediately see all uncollected **Milk Molars (cyan circles)** and **Mega Milk Molars (gold diamonds)**, with optional **SCA.B Flavor Schemes (purple diamonds)** and dimmed collected molars.
- **Track Any Resource, Ore, Chest, or Creature**: Search across the entire world catalog in **English or Simplified Chinese** and filter by category (Harvest Nodes/Ores, Ground Items, Creatures/Insects, Surveyable Items, Chests/Raw Science). Multi-select tracking assigns high-contrast palette colors with a live count legend on the right side of the map.
- **Live Movement, Despawn & Respawn Sync**: Roaming insects (Wolf Spiders, Black Widows, Ladybugs, etc.) update in real time; collected nodes and slain creatures disappear automatically and reappear when they respawn in-game.
- **Hover Distance & Elevation Indicator**: Hovering over any pin displays its name, distance in `cm / m`, and vertical elevation delta (**Above / Underground / Same Level**) — ideal for cave, tunnel, and treetop Milk Molars.
- **Native 3D Team Waypoints & Resource Surveyor Integration**:
  - Hover any map pin and press **`G`** or **`Ctrl + Left Click`** to drop a native 3D waypoint visible to all co-op teammates.
  - One-click **Unlock All Resource Surveyors** and click **`[原版热区(全队)]`** on surveyable items to push the native red heatmap to the entire squad.
- **Zero-Lag Native Map Alignment**: Reads UE4 Slate `FGeometry` directly at native frame rate when panning or zooming, scaling seamlessly across 1080p / 1440p / 4K and Windowed / Borderless / Fullscreen modes.

#### 2. Item Stack Size Multiplier (Inventory & Storage Chests)
- Freely adjustable from **`1x` to `50x`** (quick presets: `1x / 5x / 10x / 20x / 50x`, default **`10x`**).
- **Single-Item Gear Protection**: Automatically skips weapons, armor, tools, and other stack-size-1 items to prevent durability or upgrade corruption.

#### 3. Combat Damage Multipliers (Zero Compounding, Achievement Safe)
- Independently tune **Player Damage (`0.5x–10.0x`**, presets `1x / 1.25x / 1.5x / 2x / 3x / 5x`, default **`1.5x`**) and **Enemy Damage (`0.2x–3.0x`**, presets `0.5x / 0.75x / 1x / 1.5x / 2x`, default **`1.0x`**) relative to your save's vanilla difficulty baseline (Mild / Medium / Whoa!).
- Live **`Vanilla Base -> Active`** status readout backed by a process-wide persistent Blueprint CDO baseline lock and hot-reload session snapshot ([ADR-0001](./docs/adr/0001-in-place-gamemode-settings.md)), guaranteeing zero multiplier compounding across save reloads or UE4SS hot reloads.

#### 4. Harvest, Loot & Hauling Multiplier (1× Ground Drops, 4-Layer Anti-Dupe)
- Freely adjustable from **`1x` to `20x`** (presets `1x / 2x / 3x / 5x / 10x`, default **`3x`**) using a **"1× ground spawn, multiplied on pickup"** architecture ([ADR-0005](./docs/adr/0005-pickup-multiplier-and-transient-hauling-hook.md)):
  - Keeps ground clutter clean at 1× while applying the multiplier synchronously on `E` pickup, empty-hand auto-equip, held-stack pickup, and creature looting (even on the very first pickup, matching the HUD toast).
  - Supports **wild creature drops** and **perishable insect meats** (auto-clones across open inventory slots).
  - Optional toggles for **carried hauling items** (Grass Planks / Weed Stems — transient pre/post scale capped at 12 per plant without ever reducing vanilla yields) and **natural ground pickups** (Sprigs, Plant Fiber, Pebblets, Mushrooms, Sap).
  - **4-Layer Anti-Dupe Guard**: Player drops/throws, retrieved arrows, recycled buildings/blueprints, chest/roasting spit/jerky rack transfers, crafted outputs, and unstackable gear strictly stay at `1x`.

#### 5. Instant Free Building & Free Crafting
- **Instant Material-Free Building**: Placed blueprints (workbenches, walls, chests, etc.) complete immediately without materials, plus a **One-Click Build All Placed Blueprints** button.
- **Free Workbench & Inventory Crafting / Repair / Upgrade**: Craft, repair, and upgrade tools, weapons, armor, and consumables with zero material cost (queue stations such as Spinning Wheel, Oven, and Grinder preserve vanilla rules).
- **Optional Unlock All Recipes**: Toggle free mode on or off at any time to return seamlessly to vanilla survival.

#### 6. Death Inventory Protection, Durability Shield & One-Click Backpack Recovery
- **Keep Inventory on Death (Off by default)**: Retain all backpack items on death without spawning a dropped loot bag — applied in-place without triggering Custom Mode or locking Steam achievements, with lossless restore when toggled off.
- **No Death Durability Penalty (Independent toggle, Off by default)**: Prevent equipped gear durability loss on death.
- **One-Click Backpack Teleport Recovery** ([ADR-0002](./docs/adr/0002-teleport-lootbag-to-player-feet.md)):
  - **Recover My Backpacks**: Automatically wakes unloaded distant death backpacks, strictly skips demolished building/chest loot bags and empty bags, and arranges your non-empty backpacks in a clean fan formation right in front of you.
  - **Recover Team Backpacks**: In co-op, the host can teleport every online teammate's death backpacks directly to their own feet (offline players' bags are delivered to the host).

#### 7. One-Click Max Mutations & Built-In Update Check
- **One-Click Unlock & Max Mutations (Host Authority, [ADR-0007](./docs/adr/0007-host-authority-mutation-unlock.md))**: Unlock and upgrade all mutations to their vanilla maximum tier for yourself (`解锁我的突变并满阶`) or all currently online teammates (`解锁全队突变并满阶`) directly in Tab 1. Replicates natively to unmodded and crossplay teammates, preserves equipped mutations, loadouts, slots, and Steam achievements, and persists cleanly with the save.
- **About Tab & Non-Blocking Update Check ([ADR-0008](./docs/adr/0008-overlay-update-check-and-external-browser.md))**: Silent background check against GitHub Releases (6-hour local cooldown, toggleable, manual refresh, release summary preview, per-version ignore) with clickable repository/release links that open in your external default browser.

---

<a id="en-install"></a>

### Compatibility & 3-Step Installation

| Requirement | Supported |
| :--- | :--- |
| **Latest Mod Version** | `v1.2.1` |
| **Game Version** | Steam **Grounded `v1.4.7`** |
| **Operating System** | Windows 10 / Windows 11 (64-bit) |
| **Graphics API** | DirectX 12 (default) & DirectX 11 (auto fallback) |
| **Extra Runtimes** | None required (MSVC runtime statically linked `/MT`, RE-UE4SS bundled) |

1. Download the latest portable archive **`GroundedQoL_v1.2.1.zip`** from the [GitHub Releases page](https://github.com/XinLinYu/grounded-toolkit-mod/releases/latest).
2. In Steam, right-click **Grounded** → **Manage** → **Browse local files**, and open:
   ```text
   Grounded\Maine\Binaries\Win64\
   ```
   Verify that `Maine-Win64-Shipping.exe` is inside this folder.
3. Extract **`dwmapi.dll`** and the **`ue4ss`** folder directly into `Win64\`, then launch Grounded normally via Steam.

---

<a id="en-hotkeys"></a>

### Quick Start & Hotkeys

Wait **2–3 seconds** after loading a save for the initial world scan to complete, then use the shortcuts anytime:

| Shortcut | Action |
| :--- | :--- |
| **`Insert`** or **`F8`** | Open / close the in-game overlay menu (`Esc` also closes; cancels IME composition first) |
| **`M`** | Open the native world map with live Milk Molars & tracked resources/creatures |
| **Hover Map Pin + `G`** | Place a native 3D waypoint at the hovered pin (visible to all co-op teammates) |
| **Hover Map Pin + `Ctrl + Left Click`** | Same as above — quick mouse shortcut for native 3D team waypoints |

#### Overlay Menu Tabs
1. **Core Multipliers & Free Mode (`核心倍率与免材设置`)**: Stack multiplier, player/enemy combat damage multipliers (`Base -> Live`), harvest & hauling multipliers, instant free build/craft, death protection, and one-click backpack recovery. All settings persist automatically.
2. **M-Map Tracker (`“M” 地图追踪`)**: Toggle Milk Molars, Mega Milk Molars, SCA.B, collected molars, persistent pin labels, legend, icon scale, Unlock All Surveyors, and search the full catalog in English or Chinese.
3. **Shortcuts & Co-op Guide (`快捷键与联机说明`)**: Quick hotkey reference, Hybrid IME candidate bar mode (`Auto / System Native / Built-in Self-Drawn`), and co-op host/client behavior notes.
4. **About & Auto Update Check (`关于`)**: Author attribution (`XinLinYu`), MIT license, clickable GitHub repository / Releases / Issues links (opens in your external default browser), and background automatic stable-release update checking with 6-hour local cooldown, manual refresh, release summary preview, and per-version ignore ([ADR-0008](./docs/adr/0008-overlay-update-check-and-external-browser.md)).

**One-click max mutations (Host Authority):** Open Section `6. 突变一键解锁并满阶` in Tab 1 to unlock and max all mutations for yourself (`解锁我的突变并满阶`) or all currently online players in the session (`解锁全队突变并满阶`). Changes replicate natively to guests (even without the mod or on crossplay platforms), keep equipped loadouts/slots and Steam achievements intact, and persist when saved. See [ADR-0007](./docs/adr/0007-host-authority-mutation-unlock.md).

---

<a id="en-coop"></a>

### Multiplayer (Co-op Host & Client) Compatibility

*Grounded* uses a host-authoritative co-op model. **Teammates can join your hosted session even without installing the mod:**

| Feature | Host-Only Install (Unmodded Clients)? | Co-op Behavior |
| :--- | :---: | :--- |
| **Player & Enemy Damage Multipliers** | **Shared with entire team** | Host-authoritative (grayed out on clients); combat calculations run on host and apply team-wide |
| **Harvest & Loot Multipliers** | **Shared with entire team** | Host resolves pickups, nodes, and creature drops so teammates receive multiplied yields |
| **Instant Build & Build All Blueprints** | **Shared with entire team** | Host-controlled (grayed out on clients); blueprints placed by teammates also complete instantly |
| **Keep Inventory & No Durability Penalty** | **Shared with entire team** | Host-controlled (grayed out on clients); protects the whole squad without locking achievements |
| **One-Click Backpack Recovery** | **Host can recover team bags** | Host-controlled; "Recover Team Backpacks" teleports each online player's bags to their own feet |
| **One-Click Max Mutations** | **Shared with entire team** | Host-controlled (grayed out on clients); unlocks & maxes all mutations for self or all online teammates (including unmodded/crossplay) and saves permanently |
| **Map Waypoints & Resource Surveyor Heatmap** | **Shared with entire team** | Uses native multiplayer sync; visible directly on teammates' maps |
| **Free Workbench / Inventory Crafting** | **Compatible host + mod clients** | Host can toggle **Team Free Crafting** to auto-sync all compatible clients; when team-wide is off, both host and compatible clients can independently toggle **Personal Free Crafting** (per-player on host; vanilla hosts keep vanilla rules) |
| **Item Stack Size Multiplier** | **Recommended for teammates** | Host and chests use expanded stacks, but unmodded clients' local UI caps manual splits at vanilla limits; installing the same zip with matching multiplier syncs cleanly |
| **M-Map Molars & Custom Resource Tracker** | **Independent per client (Molars shared)** | Teammates who install the zip get their own independent tracker list (clients track full-map foliage plus synced nearby nodes/creatures/chests); Milk Molars & SCA.B sync natively across the team |

> [!TIP]
> **Co-op Tip:** Simply share `GroundedQoL_v1.2.1.zip` with your teammates and have them extract it into `Maine\Binaries\Win64\` for a fully synchronized stack size, free crafting, and independent M-Map radar experience.

---

<a id="en-faq"></a>

### Frequently Asked Questions (FAQ)

**Q1: Does this disable Steam achievements or risk a VAC/account ban?**  
No. GroundedQoL modifies runtime settings in-place without switching your save to Custom Game mode, so Steam achievements remain 100% enabled. *Grounded* is a co-op survival game with no online anti-cheat.

**Q2: Why don't Milk Molars appear immediately when I press `M` right after loading?**  
After loading a save, the mod waits ~2.5 seconds for world actors to finish streaming before running the initial full-map scan. Wait 2–3 seconds and reopen `M`, or click **"立即刷新世界资源" (Refresh World Resources)** in the menu.

**Q3: Nothing happens when I press `Insert` or `F8`.**  
Ensure both `dwmapi.dll` and the `ue4ss` folder are placed directly inside `...\Grounded\Maine\Binaries\Win64\` (next to `Maine-Win64-Shipping.exe`), not in the game's root folder or an extra nested subfolder.

**Q4: How do I cleanly uninstall? Will it affect my save files?**  
Close the game and remove `dwmapi.dll` and the `ue4ss` folder from `Maine\Binaries\Win64\` to uninstall the mod. Uninstalling does not undo mutation ranks already saved by the game.

---

<a id="en-changelog"></a>

### Changelog

#### `v1.2.1` (Latest — Isolated UE4SS Trampoline Pages, Co-op Personal Free Crafting v2 & Backpack Recovery Hardening)
- **Custom Isolated-Page `RE-UE4SS v4.0.0` Eliminating PolyHook2 Heap DEP Crashes ([ADR-0010](./docs/adr/0010-isolated-ue4ss-polyhook2-trampoline-pages.md))**:
  - Patched upstream `PolyHook_2_0` to allocate x64 hook trampolines on dedicated `VirtualAlloc` pages locked to `PAGE_EXECUTE_READ` (W^X) + `FlushInstructionCache` instead of shared default heap pages, eliminating random `0xC0000005` (DEP) crashes on `ProcessLocalScriptFunction` and other hooks; archived the minimal patch, build manifest, and build script in `patches/` and `scripts/build_ue4ss.ps1`, with strict SHA256/PE verification and atomic packaging in `deploy.ps1`.
- **Co-op Personal & Team Free Crafting with Bidirectional v2 Host Confirmation ([ADR-0001](./docs/adr/0001-in-place-gamemode-settings.md))**:
  - Split Free Crafting and Unlock All Recipes into **Host Team** and **Personal** toggles so compatible clients can independently toggle personal free crafting/recipes when team-wide is off, adjudicated per initiating player on the host while preserving vanilla rules under vanilla or older incompatible hosts.
  - Upgraded in-memory sync to a self-authenticated 3-band v2 protocol (`0xA00000` host beacon with `hostTag` fingerprint, `0xB00000` host-authoritative per-client ACK slot, `0xC00000` sequenced preference RPC): separates local checkbox state from host confirmation (displays pending sync until confirmed for both enable and disable), prevents misidentifying stale teammate signals as the host, preserves confirmed client preferences across same-room host respawns, and cleans up on player leave (`MulticastNotifyPlayerLeave`) or room switch.
- **Stone-Surface / Tilted Backpack Recovery & Windows IME Hardening ([ADR-0002](./docs/adr/0002-teleport-lootbag-to-player-feet.md))**:
  - Worked around UE4SS 4.x `OutHit` bitfield masking (`bStartPenetrating`), dynamically computed current and upright collision clearance to land tilted backpacks cleanly on elevated stone surfaces with upright fallback, removed collision-less forced placement, and enforced grounded stance checks, 220 UE pickup-range readback verification, and rollback confirmation.
  - Hardened window-thread Windows IME (TSF/CUAS) focus recovery in `dx11_hook.cpp` when opening the overlay search box.
- **Automated Regression Suite Expanded to 55 Lua Cases (`L1–L42` incl. `L5a`, `L6b–L6j`, `L36b–L36c`) + Full DX11 & DX12 Overlay Suites**.

<details>
<summary><strong>Earlier Releases (<code>v1.2.0</code>, <code>v1.1.2</code>, <code>v1.1.1</code> &amp; <code>v1.1.0</code>)</strong></summary>

#### `v1.2.0` (One-Click Max Mutations & Built-In Update Check)
- **One-Click Unlock & Max Mutations (Host Authority, [ADR-0007](./docs/adr/0007-host-authority-mutation-unlock.md))**:
  - Added Section `6. 突变一键解锁并满阶` in Tab 1 with **Unlock My Mutations** (`解锁我的突变并满阶`) and **Unlock Team Mutations** (`解锁全队突变并满阶`).
  - Iterates `PerksTable` via native `UPerkComponent::UnlockPerkTier(rowHandle, maxTier)` on the host, replicating natively to online teammates (including unmodded and crossplay players) and persisting with the save while preserving equipped mutations, loadouts, slots, and Steam achievements.
- **About Tab, External Browser Links & Background Auto Update Check ([ADR-0008](./docs/adr/0008-overlay-update-check-and-external-browser.md))**:
  - Added the `关于` (About) tab showing mod version, author attribution, MIT license, clickable GitHub/Releases/Issues links (opened safely in the external default browser), and a non-blocking WinHTTP GitHub Releases checker with 6-hour cooldown, manual check, release summary preview, and per-version ignore.
- **Single Source of Truth `VERSION` & Expanded Regression Suite**:
  - Unified version metadata in root `VERSION` (consumed by CMake, Lua, and `deploy.ps1`).
  - Expanded automated regression tests to **43 Lua cases (`L1–L42` incl. `L5a`)** plus DX12/DX11 C++ overlay tests covering mutation unlock and update check flows.

#### `v1.1.2` (Zero-Compounding Damage Baseline, Hot-Reload Snapshot & Host Authority)
- **Eliminated Cross-Reload Damage Multiplier Compounding & Switch Restore Failure ([ADR-0001](./docs/adr/0001-in-place-gamemode-settings.md))**:
  - Identified that built-in difficulties (Mild / Medium / Whoa!) share persistent Blueprint **CDOs** (e.g., `Default__BP_NormalModeSettings_C`) across save reloads. All 7 managed fields on `USurvivalGameModeSettings` now keep permanent process-lifetime CDO vanilla baselines and automatically restore previous CDOs on return to main menu, in-game difficulty switch, or toggle off.
- **Process-Session Baseline Snapshot for UE4SS Hot-Reload Immunity**:
  - The C++ overlay writes a unique process session (`data/session.json`) on startup and purges stale snapshots; Lua binds captured CDO and `UGlobalItemData` stack baselines to the session in `data/runtime_baselines.json`, preventing double-multiplication on `Ctrl+R` hot reloads while cleanly resetting on game restart.
- **Host Authority Refinement & UI Improvements**:
  - Clients skip mutating host-only CDOs (damage, instant build, death protection) with matching disabled controls and clear host-authority notices.
  - Added clear `Base -> Live` damage readout, fixed `1.25x` preset label display, and added `0.5x / 0.75x / 1x / 1.5x / 2x` quick presets for enemy damage.
- **Regression Suite Expanded to 38 Lua Cases (`L1–L37` incl. `L5a`) + DX12/DX11 C++ Tests**, alongside updated [GLOSSARY.md](./GLOSSARY.md) and ADRs.

#### `v1.1.1` (Stability & Low-Level Hardening)
- **Eliminated Long-Session Random Crashes ([ADR-0006](./docs/adr/0006-gamethread-only-lua-scheduler.md))**: Removed `LoopAsync` cross-thread scheduling to prevent UE4SS 4.x `m_hook_lua` stack races (`0xC0000005` / `0xC0000374`); migrated to 100% single-threaded `LoopInGameThreadWithDelay` execution.
- **Fixed UE4SS 4.x `TSoftObjectPtr` Bestiary Parsing & Auto-Sanitized Dirty `trackedIds`**: Eliminated invalid pointer entries in `catalog.json` and auto-cleaned legacy dirty entries in `config.json` on both Lua and C++ sides.
- **Bounded Anti-Dupe Caches & Zero-Overhead Hauling Early-Exit**; expanded Lua regression tests to 34 cases.

#### `v1.1.0` (Initial Official Release)
- **Adaptive DX12 / DX11 Dear ImGui Overlay** with full `Present`/`Present1`/`ResizeBuffers`/`ResizeBuffers1`/`CreateSwapChainForHwnd` resilience (HDR 10-bit PSO rebuild, SwapChain hot rebind, idle zero-overhead pass-through, flicker-free hardware cursor handoff, and window-thread hybrid Chinese IME — [ADR-0003](./docs/adr/0003-window-thread-hybrid-ime.md), [ADR-0004](./docs/adr/0004-idle-passthrough-cursor-and-ondemand-scan.md)).
- **Live M-Map Milk Molar & Resource/Creature Radar** with independent co-op client tracking, hover elevation indicators, native 3D waypoints, and Resource Surveyor sync.
- **Zero-Template-Pollution Pickup & Hauling Multiplier** with 4-layer anti-dupe ([ADR-0005](./docs/adr/0005-pickup-multiplier-and-transient-hauling-hook.md)), stack multiplier, combat damage, instant build/craft, death protection, and backpack recovery ([ADR-0002](./docs/adr/0002-teleport-lootbag-to-player-feet.md)).

</details>

---

<a id="en-dev"></a>

<details>
<summary><strong>Developer Guide: Architecture, Build from Source &amp; Automated Regression Tests</strong></summary>

#### Repository Structure
```text
.
├── VERSION                     # Single source of truth for Mod version (read by CMake, Lua, and deploy.ps1)
├── GLOSSARY.md                 # Domain glossary (vanilla baselines, host authority, pickup multiplier, etc.)
├── docs/
│   ├── adr/                    # Architecture Decision Records (ADR-0001 ~ ADR-0010)
│   └── images/                 # Feature showcase screenshots
├── lua/
│   ├── GroundedQoL/Scripts/    # UE4SS Lua logic layer (GameThread-only scheduler, v2 co-op craft sync, CDO baseline guard, pickup/hauling hooks, mutations, map scanner)
│   └── tests/                  # Offline Lua regression suite (55 test cases L1~L42 incl. L5a, L6b–L6j, L36b–L36c)
├── overlay/
│   ├── CMakeLists.txt          # CMake x64 Release build (statically linked /MT)
│   ├── src/                    # C++ DX12/DX11 Dear ImGui overlay, update checker, hybrid IME & Slate FGeometry M-Map renderer
│   └── tests/                  # Real DX12 / DX11 SwapChain automated regression test host
├── patches/                    # Isolated-page RE-UE4SS v4.0.0 PolyHook2 VirtualAlloc/W^X patch & verified manifest
├── scripts/                    # Out-of-tree RE-UE4SS isolated-page build script (build_ue4ss.ps1)
├── third_party/                # Dear ImGui & MinHook (Git submodules) + nlohmann/json
└── deploy.ps1                  # Verified UE4SS staging, Release x64 build, game deployment & atomic zip packager
```

#### Build, Test & Deploy
```bash
git clone --recursive https://github.com/XinLinYu/grounded-toolkit-mod.git
```
Prerequisites: Visual Studio 2022 / 2026 (C++ Desktop workload + CMake), Windows 10/11 SDK, and RE-UE4SS compatible with Grounded `v1.4.7`.
```powershell
# Build Release x64, deploy to Grounded, and package dist/GroundedQoL_v1.2.1.zip
powershell -ExecutionPolicy Bypass -File .\deploy.ps1 -GameDir "G:\SteamLibrary\steamapps\common\Grounded"

# Run automated regression tests
lua.exe .\lua\tests\lua_regression_test.lua
.\overlay\build\Release\overlay_regression_test.exe dx12 .\overlay\build\Release\GroundedQoLOverlay.dll
.\overlay\build\Release\overlay_regression_test.exe dx11 .\overlay\build\Release\GroundedQoLOverlay.dll
```

</details>

### Acknowledgments, Contributing & License
- Built on top of [RE-UE4SS](https://github.com/UE4SS-RE/RE-UE4SS), [Dear ImGui](https://github.com/ocornut/imgui), [MinHook](https://github.com/TsudaKageyu/minhook), and [nlohmann/json](https://github.com/nlohmann/json).
- Found a bug or have a feature idea? Open an [Issue](https://github.com/XinLinYu/grounded-toolkit-mod/issues) or submit a Pull Request. If **GroundedQoL** made your backyard adventure smoother, consider giving the repo a ⭐!
- Licensed under the [MIT License](./LICENSE).

---

<a id="chinese"></a>

## 简体中文

> **快速导航：** [核心功能](#zh-features) · [安装方法](#zh-install) · [快捷键与菜单](#zh-hotkeys) · [多人联机共享](#zh-coop) · [常见问题](#zh-faq) · [更新日志](#zh-changelog) · [开发者参考](#zh-dev) · [Back to English](#english)

一款专为 Steam 版 **《禁闭求生 (Grounded)》** 打造的轻量级体验增强 Mod，内置**全中文游戏内悬浮菜单**与 **“M” 键大地图实时雷达**。

如果你在游玩《禁闭求生》时遇到过这些烦恼：
- 背包和箱子格子总是不够用，同类材料堆叠上限太低；
- **简易难度太简单、中等难度打怪又太刮痧**，但切自定义模式又会锁 Steam 成就；
- 找**普通乳牙、高级乳牙**和稀有资源全靠对着网页攻略一张张对照，找洞穴里的乳牙更是找得头大；
- 反复刷基础材料、造工作台和建家太耗时间；
- 探险或打 Boss 不小心死了，背包掉在毒气洞、水底或地图另一头，跑尸捡包又累又怕卡地形；
- 和朋友**多人联机当房主**，希望全队一起玩得更爽快。

那么 **GroundedQoL** 就是为你准备的——**所有开关与倍率均可在游戏内随时实时调节，不会把存档切为自定义模式，不影响 Steam 成就解锁**。

---

<a id="zh-features"></a>

### 核心功能介绍

#### 1. “M” 大地图乳牙全显 & 全图资源/生物实时雷达
- **乳牙与高级乳牙开箱即用**：按 `M` 打开游戏原生大地图，地图上会自动标出所有**未采集的普通乳牙（亮蓝圆点）**与**高级乳牙（金色菱形）**；也可按需开启 SCA.B 配色显示，或灰显已采集的乳牙。
- **全游戏资源、矿点与昆虫自由追踪**：在菜单中支持**简体中文 / 英文检索**与分类筛选（采集点/矿石、散落物品、生物/昆虫、全图可扫描资源、宝箱/原始科学点等），支持多选追踪，自动分配高对比度配色并在地图右侧展示图例与数量统计。
- **动态追踪、击杀/采集即消点、重生自动复现**：
  - 徘徊移动中的昆虫（如狼蛛、黑寡妇、瓢虫等）会在大地图上实时跟随更新位置；
  - 采集乳牙、挖掉矿点、摘走资源或击杀昆虫后，对应标记会自动从地图上消失；
  - 只要不是一次性收集品，资源点或昆虫在游戏内刷新重生后，标记会自动重新打回地图上。
- **悬停距离 & 上下高度差提示**：在 M 地图上将鼠标移到任意标点上，会弹出提示卡片，显示中文名称、与你的直线距离，以及 **`上方` / `地下/下方` / `同高度`** 高度差——找地下洞穴、树根或高处的乳牙特别省心。
- **一键放原版全队路标 & 联动原版扫描仪**：
  - 悬停在任意标点上按 **`G` 键** 或 **`Ctrl + 左键`**，可直接在该坐标放置游戏原版 3D 路标，导航清晰且联机队友也能看到；
  - 菜单中支持**一键解锁全图原版资源扫描仪**，点击列表右侧的 **`[原版热区(全队)]`** 还能把对应物品的原版红色热区同步给全队。
- **顺滑贴合原版地图**：拖拽移动与缩放地图时，标点会以游戏原生帧率同步贴合，自动适配 1080P / 2K / 4K 与窗口/全屏模式。

#### 2. 物品堆叠上限倍率（背包 & 箱子通用）
- 支持自由调节 **`1x ~ 50x`**（内置 `1x / 5x / 10x / 20x / 50x` 快捷档位，默认 **`10x`**），大幅减少背包与储物箱被同类物品占满的困扰。
- **装备防误合保护**：自动跳过武器、防具、工具等原版堆叠上限为 `1` 的单件装备，避免耐久度或强化属性出现异常。

#### 3. 战斗伤害倍率自由微调
- 支持以当前存档的**难度原版基准**为底数，按比例独立调节**玩家伤害倍率（`0.5x ~ 10.0x`，内置 `1x / 1.25x / 1.5x / 2x / 3x / 5x` 快捷档位，默认 `1.5x`）**与**怪物伤害倍率（`0.2x ~ 3.0x`，内置 `0.5x / 0.75x / 1x / 1.5x / 2x` 快捷档位，默认 `1.0x`）**。
- 菜单实时展示「**原版基准 -> 实时生效**」对照数值，并内置进程级常驻 CDO 基准锁定与离图/切难度无损还原机制（见 [ADR-0001](./docs/adr/0001-in-place-gamemode-settings.md)），跨多次读档或热重载均严格零复利，**不会触发自定义模式，不影响 Steam 成就**。

#### 4. 采集入包与肩扛搬运数量倍率
- 支持自由调节 **`1x ~ 20x`**（内置 `1x / 2x / 3x / 5x / 10x` 快捷档位，默认 **`3x`**），采用**「地上 1 倍爆出、入包前同步乘倍率」**架构（见 [ADR-0005](./docs/adr/0005-pickup-multiplier-and-transient-hauling-hook.md)）：
  - 锤橡果、砍植物、挖黏土/虫、击杀昆虫时，地上爆出保持原版 1 倍清爽不卡顿，按 `E` 拾取进背包、空手自动装备、手持同类叠加或搜刮虫尸直入背包时，**首次采集即与左下角 HUD 播报同步生效**；
  - 支持**野生昆虫掉落物**与**易腐昆虫生肉**（如幼虫肉、蚜虫肉、象鼻虫肉等，自动按空槽补发副本）；
  - 可选同步作用于**草板 / 杂草茎等肩扛搬运物**（仅砍倒瞬间瞬时缩放并立刻还原原版值，单株总计封顶 12 根且绝不削减原版掉落，零模板污染）以及**地面天然散落物直拾**（树枝、植物纤维、鹅卵石、小蘑菇等）；
  - 内置四重防刷拦截：玩家丢弃/投掷物、射出回收的箭矢、拆毁建筑/取消蓝图返还物、储物箱/烤肉架/晾干架交互拿取、制作产出与不可堆叠武器/防具/工具一律严格保持 1 倍。

#### 5. 无材料秒建 & 工作台免费制作
- **建造无需材料立刻建成**：开启后，放置工作台、墙体、箱子等任意建筑蓝图会直接建成，无需收集材料；另提供**“一键建成已放置的未完工蓝图”**按钮，可瞬间补完之前摆好的建筑虚影。
- **工作台 / 背包免费制作工具与道具**：开启后，在工作台和背包中合成、修理与升级武器防具均无需消耗任何材料（纺车/烤炉/研磨机等队列加工台保持原版规则），立刻制作完成。
- **可选解锁全部配方**：支持随时一键全开或一键关闭无材料模式，玩腻了随时切回原版生存体验。

#### 6. 死亡背包保留、耐久保护与一键找回背包
- **死亡背包保留（默认关闭，按需开启）**：开启后，玩家死亡时**背包内全部物品均完整保留在身上，不生成掉落背包**；直接原地覆写运行时游戏模式设置，**绝不切换存档为自定义模式，不影响 Steam 成就**，关闭开关即无损还原原版难度规则。
- **独立可选：免除死亡装备耐久惩罚（默认关闭）**：可按需单独开启，免除死亡时已穿戴装备扣除耐久的原版惩罚。
- **一键找回掉落背包（瞬移到脚边，见 [ADR-0002](./docs/adr/0002-teleport-lootbag-to-player-feet.md)）**：
  - **一键找回我的背包**：自动唤醒远距离尚未流式加载的掉落背包，严格排除建筑/储物箱拆毁产生的战利品袋与已空背包，将属于你的全部非空掉落背包在**你正前方地面以小扇形错开摆放**（防碰撞弹飞），按 `E` 即可当场拾取；
  - **找回全队背包（各回本人脚边）**：多人联机时由房主一键把每位在线队友的掉落背包瞬移到各自正前方地面（离线玩家的背包自动送至房主脚边方便代收）。

#### 7. 突变一键解锁并满阶与内置自动更新检查
- **突变一键解锁并满阶（房主权威，见 [ADR-0007](./docs/adr/0007-host-authority-mutation-unlock.md)）**：在菜单第一页「6. 突变一键解锁并满阶」支持一键点击「解锁我的突变并满阶」或「解锁全队突变并满阶」。通过游戏原版逐项升阶接口由房主写入并原生同步给全队在线队友（含未装 Mod 或跨平台队友）且随存档永久保存，完整保留当前已装备突变、套装、槽位与 Steam 成就。
- **关于页与静默自动检查更新（见 [ADR-0008](./docs/adr/0008-overlay-update-check-and-external-browser.md)）**：菜单新增「关于」页签，展示当前版本、作者署名、MIT 协议与可点击外链（自动拉起系统默认浏览器并支持复制链接）；内置后台非阻塞 GitHub Releases 自动检查更新（6 小时本地冷却、可开关、支持手动立即检查、更新摘要预览与按版本忽略）。

---

<a id="zh-install"></a>

### 适用版本与安装方法

- **当前最新版本**：`v1.2.1`（适配 Steam 版 Grounded `v1.4.7`，兼容 DirectX 12 与 DirectX 11，支持 Windows 10 / 11 64 位）。
- **安装步骤（3 步完成，无需额外运行库）**：
  1. 前往本仓库的 [Releases 页面](https://github.com/XinLinYu/grounded-toolkit-mod/releases/latest) 下载最新版绿色安装包 `GroundedQoL_v1.2.1.zip`。
  2. 在 Steam 库中右键点击 **Grounded** → **管理** → **浏览本地文件**，依次进入目录：
     ```text
     Grounded\Maine\Binaries\Win64\
     ```
     确认该文件夹内有 `Maine-Win64-Shipping.exe`。
  3. 将压缩包内的 **`dwmapi.dll`** 和 **`ue4ss`** 文件夹全部解压复制到上述 `Win64` 目录下即可。
- **启动方式**：直接从 Steam 正常启动游戏即可，无需第三方启动器。

---

<a id="zh-hotkeys"></a>

### 快速上手与快捷键

进入存档后等待约 **2~3 秒**，插件会自动完成全图乳牙与资源目录加载，之后即可随时使用：

| 操作 / 快捷键 | 功能说明 |
| :--- | :--- |
| **`Insert`** 或 **`F8`** | 随时打开 / 关闭中文工具箱悬浮菜单（按 `Esc` 也可关闭菜单，组词期优先取消组词） |
| **`M`** | 打开游戏原生大地图，自动渲染普通乳牙、高级乳牙与你勾选的追踪资源 |
| **大地图悬停 + `G` 键** | 在鼠标悬停的标点处一键放置游戏原版 3D 路标（全队可见） |
| **大地图悬停 + `Ctrl + 左键`** | 同上，鼠标流快捷放置原版 3D 路标 |

#### 菜单页签说明
1. **核心倍率与免材设置**：调整物品堆叠倍率、玩家/怪物伤害倍率、采集数量倍率、无材料秒建与免费制作，以及**死亡背包保留、免除死亡耐久惩罚与一键找回背包**。所有配置修改会自动保存，下次进游戏直接沿用。
2. **“M” 地图追踪（乳牙 & 全资源）**：开关普通乳牙、高级乳牙、SCA.B 配色、图标大小与常驻标签；下方搜索框已完整支持 **Windows 微软拼音 / 搜狗 / 微信 / 小狼毫等中文输入法及候选字展示**（支持中英文混合检索，如 `薄荷`、`狼蛛`、`橡果`、`石英`、`树液`），勾选追踪或点右侧 `原版热区(全队)` 即可调用游戏原版扫描仪。
3. **快捷键与联机说明**：游戏内随时查阅操作提示、切换**输入法候选框模式**（`自动 / 强制系统原生 / 强制内置自绘`）以及查看联机注意事项。
4. **关于**：展示当前版本、作者署名（`XinLinYu`）、MIT 协议与 GitHub 仓库/下载/反馈外链（点击直接唤起系统外部默认浏览器并支持复制链接），内置启动静默自动检查更新（6 小时本地冷却、可开关、支持手动立即检查、精简更新摘要预览与按版本忽略，详见 [ADR-0008](./docs/adr/0008-overlay-update-check-and-external-browser.md)）。

**突变一键解锁并满阶（房主权威）：** 在第一页「6. 突变一键解锁并满阶」中，房主可分别点击「解锁我的突变并满阶」或「解锁全队突变并满阶」。写入后由游戏原生同步给当前在线客机并随存档永久保存（客机不装 Mod 或跨平台联机同样生效），保留当前已装备突变、套装与槽位且不影响 Steam 成就；后续新进房间的队友只需房主再点一次全队按钮即可补齐。详见 [ADR-0007](./docs/adr/0007-host-authority-mutation-unlock.md)。

---

<a id="zh-coop"></a>

### 多人联机（房主模式）共享说明

《禁闭求生》联机采用房主主机权威机制，**哪怕队友完全不装本 Mod 也能正常进你的房间**，各项功能的联机共享情况如下：

| 功能 | 仅房主安装，队友不装能否共享？ | 实际表现说明 |
| :--- | :---: | :--- |
| **玩家伤害倍率 / 怪物伤害倍率** | **全队完全共享** | 仅房主可调整（客机端灰显提示），伤害结算在房主主机端完成，全队打怪与受击倍率自动同步 |
| **采集与掉落数量倍率** | **全队完全共享** | 矿石、糖果、怪物掉落与地面拾取均由主机结算，队友采集同样享多倍 |
| **无材料秒建建筑 & 一键建完蓝图** | **全队完全共享** | 仅房主可开启与执行（客机端灰显提示），队友放置工作台等任意建筑蓝图也会立刻免材料建成 |
| **死亡背包保留 / 免除死亡耐久惩罚** | **全队完全共享** | 仅房主可开关（客机端灰显提示），房主开启后全队死亡均保留全部背包物品，不影响 Steam 成就 |
| **一键找回掉落背包（我的 / 全队）** | **房主可帮全队找回** | 仅房主可操作（客机端灰显提示）；房主点击「找回全队背包」后，在线队友的背包会直接瞬移到各自脚边 |
| **突变一键解锁并满阶（我的 / 全队）** | **全队完全共享** | 仅房主可操作（客机端灰显提示）；房主点击「解锁全队突变并满阶」后，所有在线队友（含未装 Mod 与跨平台队友）立即同步并随存档保存 |
| **M 地图快捷路标 & 原版扫描热区** | **全队完全共享** | 调用游戏原版联机同步接口，队友地图直接可见 |
| **工作台 / 背包免费制作** | **兼容主客机按需开关** | 房主可开启「全队免费制作」自动同步给已装同版 Mod 的队友；房主关闭全队时，兼容房主与客机也可各自独立开关「个人免费制作」互不影响（加入未装兼容 Mod 的原版房主时维持原版规则） |
| **物品堆叠上限倍率** | **建议队友一起安装** | 主机与箱子按大堆叠生效，但未装 Mod 的队友手动拖拽拆分时，本地 UI 仍按原版上限截断；队友解压压缩包并设成相同倍率即可完美同步 |
| **M 地图乳牙与独立追踪标点 / 菜单** | **各自独立追踪（乳牙共享）** | 队友解压压缩包即可各自独立勾选并仅在本机 M 地图显示追踪标点（客机自动追踪全图植被及周边已同步的采集点/生物/宝箱，主客机互不共享）；乳牙/高级乳牙/SCA.B 由游戏原生全队共享同步 |

> [!TIP]
> **联机小贴士**：只需把下载的 `GroundedQoL_v1.2.1.zip` 直接发给队友，让队友解压到自己的 `Maine\Binaries\Win64\` 目录下，双方即可享受到完全一致的大堆叠、免费制作与全图实时追踪体验。

---

<a id="zh-faq"></a>

### 常见问题（FAQ）

**Q1：会影响 Steam 成就解锁或导致封号吗？**  
不会。本插件完全不把存档切换为“自定义模式”，Steam 成就正常解锁；《Grounded》为合作生存游戏且无在线反作弊系统，正常与好友联机使用即可。

**Q2：刚进入存档按 `M` 为什么地图上还没出现乳牙？**  
读取存档后插件会延迟约 `2.5` 秒等待世界实体加载完毕再做首次全图扫描。稍等 2~3 秒重新按 `M` 即可看到全部乳牙；也可以按 `Insert / F8` 打开菜单点击**“立即刷新世界资源”**。

**Q3：按 `Insert` 或 `F8` 没有弹出菜单怎么办？**  
请确认 `dwmapi.dll` 和 `ue4ss` 文件夹确实放在了 `...\Grounded\Maine\Binaries\Win64\`（与 `Maine-Win64-Shipping.exe` 同级），而不是放进了游戏根目录或子文件夹里。

**Q4：在菜单搜索框里打中文看不到候选框怎么办？**  
插件默认在窗口/无边框全屏模式下自动唤醒并定位系统原生输入法候选窗，在独占全屏下自动切换为内置自绘候选条；若因第三方输入法皮肤或 Steam 覆盖层遮挡了系统候选窗，可在菜单「**快捷键与联机说明**」页将「输入法候选框模式」切换为 **「强制使用内置自绘候选条」**。

**Q5：怎么彻底卸载？会影响我原来的存档吗？**  
退出游戏后，删除 `Maine\Binaries\Win64\` 下的 **`dwmapi.dll`** 和 **`ue4ss`** 文件夹即可卸载。已经保存的突变进度不会因卸载而撤销。

---

<a id="zh-changelog"></a>

### 更新日志

#### `v1.2.1`（隔离跳板页版 UE4SS、客机免费制作双向确认与石面找包加固 / 最新）
- **自编译隔离跳板页版 `RE-UE4SS v4.0.0`，根治 PolyHook2 共享堆页 DEP 闪退（[ADR-0010](./docs/adr/0010-isolated-ue4ss-polyhook2-trampoline-pages.md)）**：
  - 将上游 `PolyHook_2_0` x64 钩子跳板从默认进程堆共享页改为独立 `VirtualAlloc` 私有页并锁定为 `PAGE_EXECUTE_READ`（W^X）+ `FlushInstructionCache`，从源头消除 `ProcessLocalScriptFunction` 等钩子触发的 `0xC0000005`（DEP）随机闪退；仓库归档最小补丁与验收清单（`patches/`）及构建脚本（`scripts/build_ue4ss.ps1`），`deploy.ps1` 升级为固定暂存副本 PE/SHA256 强校验与同卷原子替换打包。
- **联机免费制作与全配方解锁拆分「全队 / 个人」并升级双向 v2 确认协议（[ADR-0001](./docs/adr/0001-in-place-gamemode-settings.md)）**：
  - 房主可开关「全队免费制作 / 全队解锁配方」自动同步兼容客机；全队关闭时，兼容房主与客机可各自独立勾选「个人开关」，由房主端按实际发起玩家隔离裁决，未开启的队友与加入原版房主时均维持原版规则。
  - 升级三段纯内存 v2 协议（`0xA00000` 房主身份指纹信标 + `0xB00000` 房主权威下发的客机确认槽 + `0xC00000` 带序偏好 RPC）：严格分离「已勾选」与「房主已应用」，开启与关闭均等待当前房主回写确认槽，未确认时菜单显示「待同步」且不提前点亮本地制作，拒绝上一轮旧候选码；接收端双向核验 `hostTag` 与服务端确认槽防止误认队友残留旧值；房主同房死亡重生保留已确认客机偏好，仅在离房、切档或 `MulticastNotifyPlayerLeave` 时及时清理。
- **一键找回背包石面/侧倒姿态适配与输入法焦点加固（[ADR-0002](./docs/adr/0002-teleport-lootbag-to-player-feet.md)）**：
  - 规避 UE4SS 4.x `OutHit` 位域漏掩码导致的 `bStartPenetrating` 误判；动态计算当前姿态与目标扶正姿态碰撞净空并优先保留原旋转落位，原姿态受阻时按扶正净空回退；彻底移除无碰撞硬放，补齐站稳检测、220 UE 就地拾取读回复核、多包防重叠与失败回滚确认。
  - 优化 `dx11_hook.cpp` 窗口线程 TSF/CUAS 输入法激活流程，提升菜单搜索框中文打字稳定性。
- **全量回归测试扩容至 55 项 Lua 用例（`L1 ~ L42` 含 `L5a`、`L6b–L6j`、`L36b–L36c`）与完整 DX11 / DX12 C++ 悬浮层测试**。

<details>
<summary><strong>历史版本更新日志（<code>v1.2.0</code>、<code>v1.1.2</code>、<code>v1.1.1</code> &amp; <code>v1.1.0</code>）</strong></summary>

#### `v1.2.0`（突变一键满阶与内置自动更新检查）
- **新增突变一键解锁并满阶（房主权威，[ADR-0007](./docs/adr/0007-host-authority-mutation-unlock.md)）**：
  - 菜单第一页新增「6. 突变一键解锁并满阶」区块，房主可一键点击「解锁我的突变并满阶」或「解锁全队突变并满阶」；
  - 遍历原版 `PerksTable` 调用 `UPerkComponent::UnlockPerkTier(rowHandle, maxTier)`，由引擎原生同步给当前在线客机（含未装 Mod 或跨平台队友）并随存档永久保存，完整保留已装备突变、套装、槽位与 Steam 成就。
- **新增「关于」页签、外链直达浏览器与后台静默自动检查更新（[ADR-0008](./docs/adr/0008-overlay-update-check-and-external-browser.md)）**：
  - 菜单新增「关于」页签，展示当前版本号、作者署名（`XinLinYu`）、MIT 开源协议及 GitHub 仓库/Releases/Issues 可点击外链（安全唤起系统默认浏览器并支持复制链接）；
  - 基于 WinHTTP 后台非阻塞查询最新 GitHub 正式版，支持 6 小时本地冷却、开关控制、手动立即检查、精简更新摘要预览与按版本忽略。
- **版本号单一事实来源 `VERSION` 与回归测试扩容**：
  - 统一根目录 `VERSION` 供 CMake、Lua 与 `deploy.ps1` 共享读取；
  - Lua 自动化回归测试扩容至 **43 项用例（`L1 ~ L42` 含 `L5a`）**，并扩展 DX12/DX11 C++ 悬浮层测试覆盖突变按钮与自动检查更新链路。

#### `v1.1.2`（伤害倍率复利根治、热重载基准保护与房主权威收口）
- **彻底根治跨读档伤害倍率复利暴增与开关还原失效（[ADR-0001](./docs/adr/0001-in-place-gamemode-settings.md)）**：
  - 查明《Grounded》内建难度（简易 / 中等 / 哇哦）的 `SurvivalModeManagerComponent.GameModeSettings` 指向跨存档常驻内存的蓝图 **CDO**（如 `Default__BP_NormalModeSettings_C`），将 `USurvivalGameModeSettings` 全部 **7 个受管字段**统一改为「常驻蓝图 CDO 原版基准进程内永不清空 + 非 CDO 临时实例按完整对象名独立管理」，并在退回主菜单、暂停菜单在线切难度或关闭开关时主动无损还原旧 CDO，彻底杜绝跨存档串味与复利。
- **进程会话级基准快照防 UE4SS 热重载二次叠乘**：
  - C++ 悬浮层在每次游戏进程启动时写出唯一进程会话 `data/session.json` 并自动清理过期快照；Lua 层将首次采集的 CDO 与 `UGlobalItemData` 堆叠基准绑定会话写入 `data/runtime_baselines.json`，同一进程触发 UE4SS 热重载（`Ctrl+R`）时自动复原首次原版基准，重启游戏自动作废重采。
- **房主权威收口与悬浮菜单体验优化**：
  - 联机客机端跳过覆写本地伤害倍率、无材料秒建与死亡保护 CDO，菜单同步置灰客机受限控件并给出统一房主权威提示；
  - 房主端实时状态行清晰展示 `玩家 原版 X.XXx -> 实时 Y.YYx | 怪物 原版 X.XXx -> 实时 Y.YYx`；修复玩家伤害 `1.25x` 快捷按钮显示格式，并为怪物伤害补充 `0.5x / 0.75x / 1x / 1.5x / 2x` 快捷档位。
- **领域文档与全量回归测试扩容至 38 项 Lua 用例（`L1 ~ L37` 含 `L5a`）**，同步更新 [GLOSSARY.md](./GLOSSARY.md) 与 [ADR-0001](./docs/adr/0001-in-place-gamemode-settings.md)，并在 DX12 C++ 测试中校验 `session.json` 与过期快照清理。

#### `v1.1.1`（稳定性与底层修复）
- **根治长时间游玩/高频交互下的随机闪退（[ADR-0006](./docs/adr/0006-gamethread-only-lua-scheduler.md)）**：彻底移除后台异步线程 `LoopAsync` + 周期跨线程 `ExecuteInGameThread`，杜绝 UE4SS 4.x `m_hook_lua` 跨线程踩栈（`0xC0000005` / `0xC0000374`），全面迁移至 `LoopInGameThreadWithDelay` 纯游戏主线程调度。
- **修复 UE4SS 4.x 生物图鉴 `TSoftObjectPtr` 软类指针解析与历史脏配置自动清洗**：彻底消除 `catalog.json` 无效指针条目，并在 Lua 与 C++ 双向自动清理旧版损坏的 `trackedIds`。
- **防刷缓存有界化与搬运 Hook 零开销早退**；Lua 回归测试扩容至 34 项。

#### `v1.1.0`（首个正式版）
- **DX12 / DX11 全中文游戏内悬浮菜单与高鲁棒性渲染（[ADR-0003](./docs/adr/0003-window-thread-hybrid-ime.md) / [ADR-0004](./docs/adr/0004-idle-passthrough-cursor-and-ondemand-scan.md)）**：完整挂钩 `Present` / `Present1` / `ResizeBuffers` / `ResizeBuffers1` / `CreateSwapChainForHwnd`，支持 HDR 10-bit PSO 重建、SwapChain 热重绑、空闲零开销直通、无闪烁单一硬件光标托管与窗口主线程混合中文输入法。
- **“M” 大地图乳牙全显 & 全图资源/生物实时雷达（含联机客机独立追踪）**：原生 Slate `FGeometry` 零延迟贴合、悬停距离与高度差、全队 3D 原版路标与资源扫描仪联动。
- **采集入包与肩扛搬运倍率（零模板污染 + 四重防刷，[ADR-0005](./docs/adr/0005-pickup-multiplier-and-transient-hauling-hook.md)）**、堆叠/战斗伤害/无材料秒建免费制作/死亡保护与一键找包（[ADR-0002](./docs/adr/0002-teleport-lootbag-to-player-feet.md)）。

</details>

---

<a id="zh-dev"></a>

<details>
<summary><strong>开发者参考：项目结构、源码编译与回归测试</strong></summary>

#### 目录结构
```text
.
├── VERSION                     # 插件版本号单一事实来源（CMake / Lua / deploy.ps1 统一读取）
├── GLOSSARY.md                 # 领域术语表（统一难度原版基准、战斗伤害倍率、死亡保护、掉落背包、房主权威、采集入包倍率与独立追踪定义）
├── docs/
│   ├── adr/                    # 架构决策记录（ADR-0001~0010）
│   └── images/                 # 各功能界面截图
├── lua/
│   ├── GroundedQoL/Scripts/
│   │   ├── main.lua            # UE4SS Lua 逻辑层（纯 GameThread 调度、双向 v2 免费制作同步、CDO 基准防污染与会话快照、入包倍率、搬运瞬时缩放、死亡保护与客机多源地图扫描）
│   │   ├── mutations.lua       # 突变一键解锁并满阶（纯 Lua 房主权威实现，见 ADR-0007）
│   │   └── json.lua            # 轻量级 JSON 编解码库
│   └── tests/
│       └── lua_regression_test.lua  # Lua 逻辑层全场景离线自动化回归测试套件（55 项用例 L1~L42 含 L5a/L6b–L6j/L36b–L36c）
├── overlay/
│   ├── CMakeLists.txt          # CMake 构建配置（静态链接 MSVC 运行时 /MT）
│   ├── src/                    # C++ DX12/DX11 双后端 Dear ImGui 悬浮菜单与 M 地图投影渲染
│   └── tests/                  # 真实 DX12 / DX11 SwapChain 自动化回归测试宿主
├── patches/                    # 隔离跳板页版 RE-UE4SS v4.0.0 PolyHook2 VirtualAlloc/W^X 补丁与验收清单
├── scripts/                    # 仓库外隔离版 RE-UE4SS 构建脚本（build_ue4ss.ps1）
├── third_party/                # Dear ImGui / MinHook (Git Submodules) 与 nlohmann/json
└── deploy.ps1                  # 隔离版 UE4SS 强校验、一键编译 Release x64、部署到游戏目录并原子打包联机绿色压缩包
```

#### 从源码编译、测试与部署
1. 克隆仓库（含子模块）：
   ```bash
   git clone --recursive https://github.com/XinLinYu/grounded-toolkit-mod.git
   ```
2. 准备环境：Visual Studio 2022 / 2026（含 C++ 桌面开发工具与 CMake）、Windows 10/11 SDK，并确保游戏目录已安装适配 Grounded `v1.4.7` 的 RE-UE4SS。
3. 运行部署脚本（可传入本机 Grounded 安装路径）：
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\deploy.ps1 -GameDir "G:\SteamLibrary\steamapps\common\Grounded"
   ```
   编译产物会部署到游戏目录，同时在 `dist/` 下生成可直接分发给联机队友的绿色压缩包。
4. 运行自动化回归测试（可选）：
   ```powershell
   # Lua 业务逻辑全场景回归测试（需 Lua 5.3+）
   lua.exe .\lua\tests\lua_regression_test.lua
   # C++ 真实 DX12 / DX11 SwapChain 悬浮层回归测试
   .\overlay\build\Release\overlay_regression_test.exe dx12 .\overlay\build\Release\GroundedQoLOverlay.dll
   .\overlay\build\Release\overlay_regression_test.exe dx11 .\overlay\build\Release\GroundedQoLOverlay.dll
   ```

</details>

### 致谢、反馈与开源协议

本项目基于以下优秀开源项目构建，特此致谢：
- [RE-UE4SS](https://github.com/UE4SS-RE/RE-UE4SS)
- [Dear ImGui](https://github.com/ocornut/imgui)
- [MinHook](https://github.com/TsudaKageyu/minhook)
- [nlohmann/json](https://github.com/nlohmann/json)

欢迎通过 [Issues](https://github.com/XinLinYu/grounded-toolkit-mod/issues) 反馈问题或提出新功能建议。如果 **GroundedQoL** 提升了你的后院生存体验，欢迎点亮一颗 ⭐ 支持！

本项目基于 [MIT 协议](./LICENSE) 开源。
