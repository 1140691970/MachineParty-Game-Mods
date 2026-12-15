<div align="center">

<img src="../../apps/desktop/src-tauri/icons/128x128@2x.png" width="80" alt="MachineParty Game Mods icon">

# MachineParty Game Mods

### Standalone open-source 12-player expansion, multi-difficulty lobby bots & scalable minigame suite for Machine Party.

Automatically detects your local Steam copy of [Machine Party](https://store.steampowered.com/app/4108000/Machine_Party/), installs the suite with verified SHA-256 backups, and cleanly restores the vanilla game at any time.

<p align="center">
  <a href="../../CHANGELOG.md"><img src="https://img.shields.io/badge/release-v0.0.5-C99A49?style=flat-square" height="24" alt="Release: v0.0.5"></a>
  <a href="../../LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0--only-64748B?style=flat-square" height="24" alt="License: GPL-3.0-only"></a>
</p>

<p align="center">
  <a href="#quick-start"><img src="https://img.shields.io/badge/Windows-x64-D99A24?style=flat-square" height="24" alt="Windows: x64"></a>
  <a href="../../catalog/games.json"><img src="https://img.shields.io/badge/Steam-Machine%20Party%20v2.1.2-7A2431?style=flat-square" height="24" alt="Steam: Machine Party v2.1.2"></a>
  <a href="https://github.com/1140691970/MachineParty-Game-Mods"><img src="https://img.shields.io/badge/GitHub-MachineParty--Game--Mods-1F2937?style=flat-square" height="24" alt="GitHub Repository"></a>
</p>

[简体中文](../../README.md) · **English**

</div>

---

## Overview

- **Clean-room standalone loader**: Ships an embedded Godot `GDPC v3` non-destructive loader (`mpgm_bootstrap.gd` + `pck_loader.rs`) with process checks, file-fingerprint backups, and one-click Steam restore.
- **Bidirectional `mpm-core` compatibility**: Integrates official MIT-licensed [`JamesGZM/mpm-core`](https://github.com/JamesGZM/mpm-core) (`v0.2.0`) and `sdk/mpm-core/` validation tooling with a SHA-256 package lock (`catalog/mpm-core-lock.json`), enabling seamless cross-compatibility with third-party `mpm-core` minigames.
- **Default 12-player adaptive capacity (`mpgm-multiplayer`)**: Supports up to **12 players** by default without cluttering lobby UI switches, adapting 8-player scene layouts under MIT from `MachineParty-Overtime` and extending in-game logic for 2–4P, 5–8P, and 9–12P sessions across official minigames.
- **Multi-difficulty lobby bots (`mpgm-bots`)**: Spawn, auto-fill, or clear ready bots in 2–12P lobbies with four difficulty tiers (`Easy / Normal / Hard / Nightmare`), per-bot difficulty toggling, and anti-stuck watchdogs.
- **Arcade Foundry desktop manager**: Built with Rust + Tauri 2 + native ES modules, featuring trilingual UI (`zh-CN` / `zh-TW` / `en`), minigame cover gallery with show/hide toggle, allowlisted author repository links, external `.zip` mod import/removal, and one-click Steam launch.

## Repository Structure

| Path                          | Description                                                                                                       |
| ----------------------------- | ----------------------------------------------------------------------------------------------------------------- |
| `core/mpm-core/`              | Official MIT `mpm-core v0.2.0` shared runtime (Hub v3, Team Party support, FX pool, event bus, hook chain)        |
| `sdk/mpm-core/`               | `mpm-core` headless test harness & mod linter (`mock_loader.gd`, `mock_game_env.gd`, `lint.mjs`)                  |
| `core/mpgm-multiplayer/`      | 12P adaptive multiplayer capacity module (with 8P scene layout adaptation under MIT from `MachineParty-Overtime`) |
| `core/mpgm-bots/`             | Multi-difficulty lobby bot module with per-game AI brains and watchdog recovery                                   |
| `games/rail-eist/`            | Original cliffside roller-coaster heist minigame (`Rail Heist`, 8/12P dynamic scaling)                            |
| `games/cut-off-chaos/`        | Original 1200m industrial highway motorcycle brawl minigame (`Cut-Off Chaos`, 8/12P dynamic scaling)              |
| `games/roller-carnival/` etc. | 7 integrated `GPL-3.0-only` community minigames by `JamesGZM` (listed below)                                      |
| `apps/desktop/`               | Standalone desktop installer (Rust + Tauri 2 + native ES modules + cover assets)                                  |
| `catalog/games.json`          | Single source of truth for modules and minigames (suite `v0.0.5`)                                                 |
| `scripts/`                    | Deterministic packager, release builder, contract tests, local debug runner, and scaffold tool                    |

## Built-in Modules & Minigames

### Core Modules (3)

| Module                  | Version  | Author   | Notes                                                                                             |
| ----------------------- | -------- | -------- | ------------------------------------------------------------------------------------------------- |
| `core/mpm-core`         | `v0.2.0` | JamesGZM | Official MIT shared runtime (Hub v3, `team_support`, `fx_pool`, `event_bus`, `hook_chain`)        |
| `core/mpgm-multiplayer` | `v0.0.2` | k        | 12P adaptive multiplayer (with 8P scene layout adaptation under MIT from `MachineParty-Overtime`) |
| `core/mpgm-bots`        | `v0.0.2` | k        | 2–12P multi-difficulty lobby bots & auto-fill                                                     |

### Minigames (10)

| Minigame          | Version   | Author   | Category | Description                                                                    |
| ----------------- | --------- | -------- | -------- | ------------------------------------------------------------------------------ |
| `rail-eist`       | `v0.0.2`  | k        | Race     | Cliffside roller-coaster heist: dodge lasers & pendulums, steal cone helmet & fire 1 cannonball |
| `roller-carnival` | `v0.1.16` | JamesGZM | Race     | Jump or duck as rollers accelerate across dynamic player counts                |
| `bubble-blitz`    | `v0.1.10` | JamesGZM | Party    | Fast 3-HP water-bubble arena across 4 randomized maps with conveyor belts      |
| `spike-ring`      | `v0.1.8`  | JamesGZM | Survival | 60s circular pit survival: dodge lasers & shrinking ring while shoving rivals  |
| `core-heist`      | `v0.1.5`  | JamesGZM | Party    | 75s team energy heist (auto Red/Blue temp teams when Team Party is off)                           |
| `bomb-cart`       | `v0.1.5`  | JamesGZM | Party    | 2–4 team 75s rail assault (auto Red/Blue temp teams when Team Party is off)                   |
| `voltage-greed`   | `v0.1.3`  | JamesGZM | Survival | 3-round electric-chair push-your-luck with voltage sabotage                    |
| `bonus-standoff`  | `v0.1.3`  | JamesGZM | Party    | 5-round vault round-table showdown (pure mouse controls)                       |
| `cut-off-chaos`   | `v0.0.2`  | k        | Race     | 1200m industrial highway motorcycle brawl: weave roadblocks, punch rivals & drop banana peels |
| `mingle-doors`    | `v0.0.1`  | kk       | Survival | 2–12P circular carousel & numbered blast-door survival elimination with 5s evacuation |

## Quick Start

```bash
npm test
npm run lint:mods
npm run test:rust
npm run lint:rust
npm run dev
```

Release build (`dist/` is ignored by git):

```bash
npm run build:release
```

## License & Legal Notices

Licensed under the [GNU General Public License v3.0 only](../../LICENSE) (`GPL-3.0-only`).

MachineParty Game Mods is an unofficial community project and is not affiliated with or endorsed by the developer or publisher of _Machine Party_. **All game files, artwork, models, audio, and trademarks belong to their respective rightsholders.** This repository redistributes no copyrighted game assets and only patches user-owned local installations cleanly on disk. See [THIRD_PARTY_NOTICES.md](../../THIRD_PARTY_NOTICES.md).

## Acknowledgements

- **Special thanks to [JamesGZM (machine-party-mod-manager)](https://github.com/JamesGZM/machine-party-mod-manager)** (GPL-3.0-only): This project primarily references his minigame creation & registration methodology (`mpm-core` Hub / lazy-loaded minigame conventions), adopts his built-in lobby bots (`lobby-bots`) approach, follows his open-source governance and safe backup/fingerprint restore architecture, and integrates his 7 community minigames under `GPL-3.0-only`.
- **Special thanks to [DarkJadeStone (MachineParty-Overtime)](https://github.com/DarkJadeStone/MachineParty-Overtime)** (MIT License): The inspiration for expanding room capacity from 8 players to **12 players** originated from `DarkJadeStone`'s pioneering work on `MachineParty-Overtime`.
- **Thanks to [Krunk-theduck (MPML)](https://github.com/Krunk-theduck/MachinePartyModLoader)** for community mod loader conventions.
