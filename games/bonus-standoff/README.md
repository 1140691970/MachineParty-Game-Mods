# Bonus Standoff (`bonus-standoff` / 暗槍分紅)

Theatrical 2–8+ player underground vault round-table showdown combining *Ca$h 'n Guns* and *007* (`both` mode: FFA + native [`team-party`](../team-party/README.md); `allow_local_couch = false`) built on [`mpm-core`](https://github.com/JamesGZM/mpm-core) `>= v0.2.0` (`minigame_sdk` Hub v3 dynamic slot `>= 1000` & `create_team_support()`).

## Gameplay

- **Admission (`both`, 2–8+ Players, Online / Bots)**:
  - `mode_support = "both"`, `min_teams = 2`, `max_teams = 4`, `min_total_players = 2`, `min_players_per_team = 1`, `allow_local_couch = false`.
  - Seats all 2–8+ players around a bolted weathered steel industrial round table lit by a suspended worklamp with real-time shadows, rotating each client's camera so the local player always sits at 6 o'clock facing inward.
- **5 Fast 1-Phase RPS Rounds (`~40s`, Pots `[60, 80, 100, 120, 160]`)**:
  - **Prep (`2.5s`)**: Opening `YOU` corner bracket + `3-2-1-GO!` countdown and in-frustum FX warmup.
  - **Choose (`5.0s`, accelerates to `0.45s` when all lock)**: Pick **ONE** move secretly using a centered countdown bar + last-3s urgent ticks and **pure mouse controls** with contextual `CursorManager` icons (`point` / `hover` / `grab` / `invalid`), 3D hover cues, and **client-only live 3D character preview & ready poses** on your own 6-o'clock character (remote peers never see them during `Choose`):
    - **Click Gold — Grab Gold**: Left-click the beveled center bullion stack (or bottom Grab chip) to lunge forward and rake gold inward; all un-shot Grabbers split the round pool evenly.
    - **Click Rival — Shoot Rival**: Left-click any rival across the table (or hover a rival to aim, then click the bottom Shoot chip). Spend 1 ammo (start `2`, max `3`, `+1` drop in Round 3) to blast a Grabber (`$0` & `death_1` knockback) and steal their cut plus `+$20` takedown bonus! Mutual shooters clash in mid-air (`$0` each).
    - **Click Self / Right-Click — Duck Behind Blast Hatch**: Left-click your own seat (highlighted by a green floor ring and hatch peek), right-click anywhere, or click the bottom Duck chip to close your eyes and hunch deep behind the table-bolted armored blast hatch; every shooter tricked earns **`+$30` Bait Bonus + `+1` Ammo**. If all players duck, the lockbox confiscates the gold with a clown horn!
  - **Reveal (`2.6s`)**: Simultaneous skeleton-driven arm/torso poses (`SeatedPoseModifier`), real `hand.R`-mounted official 3D handguns + 3D aim lasers, tracers, spinning brass shell casings, shield impact recoil, clash sparks, staggered dual seated idles + eye blinking, `death_1` knockbacks, flying bullion bars, and overhead outcome popups.
- **Native `team-party` Crossfire**: Teammates cannot target each other; one squadmate can rush the pot while another picks off greedy enemies or baits rival bullets.

## Files

| File | Purpose |
| --- | --- |
| `mod.json` | Manifest (`id: "bonus-standoff"`, `minLoaderApi: 2`, `requires: ["mpm-core"]`, `mpm-core >= 0.2.0`) |
| `main.gd` | MPML v2 entry registering scripts & `"both"` (`allow_local_couch = false`) admission |
| `official_minigame.gd` | Official `Minigame` signal/RPC lifecycle adapter |
| `config.gd` | 5-round gold pots, ammo constants, circular vault table/seat/camera geometry |
| `bonus_standoff_game.gd` | Host-authoritative 5-round 1-phase RPS state machine, anti-cheat snapshots, audio & `mpm-core` `create_team_support()` integration |
| `arena_meshes.gd` | Gritty industrial chamber with official GLB vault door/shelves/trolleys/barrels/crates/lamps, grounded baked chairs, bolted steel table, brushed bullion bars, table-bolted hinged blast hatches, official 3D handguns & staggered dual seated idles/eyes |
| `fx_pool.gd` | Pre-allocated lasers, muzzle flashes, tracers, brass shell casings, clash sparks, blood & flying bullion pools |
| `hud_ui.gd` | `YOU` bracket, `3-2-1-GO!`, top-left round badge, 3-chip bottom action strip & summary |
| `ai_controller.gd` | 3-archetype RPS AI (`Greedy`, `Shooter`, `Baiter`) with team crossfire |
| `self_test.gd` | Deterministic headless `--self-test`, `--smoke-test`, and `--capture-screenshot` staging |

## Local Testing

```bash
chmod +x mods/bonus-standoff/run_mac.sh
./mods/bonus-standoff/run_mac.sh --self-test
./mods/bonus-standoff/run_mac.sh --smoke-test
node scripts/mod-lint.mjs
node --test tests/mods/bonus-standoff-team.test.mjs
./mods/bonus-standoff/run_mac.sh --screenshot .agent/mod-dev/dist/bonus_standoff_4p.png --players=4
./mods/bonus-standoff/run_mac.sh --screenshot .agent/mod-dev/dist/bonus_standoff_8p.png --teams=4 --per-team=2
```
