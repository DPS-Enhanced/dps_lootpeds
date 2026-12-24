<p align="center"><img src=".github/dps-logo.svg" alt="DelPerroSands" width="360"></p>

# dps_lootpeds

Armed robbery of street NPCs, for Qbox servers on FiveM for GTAV Enhanced.

**Status:** Starts clean. Not yet tested in game.

## What it does

A player with a weapon in hand can hold up a ped on the street and take their cash.
There are no commands and no keys to learn. It all runs from the target eye.

## How a robbery goes

1. Draw a weapon. Any weapon counts: melee, handgun, shotgun, rifle or throwable.
2. Use the target eye on a ped close by and pick **Rob**.
3. The ped reacts. Most put their hands up.
4. A bar runs for 16 seconds. You aim at the ped and cannot move or shoot.
5. When the bar ends you get the cash and the ped runs.

Press X to stop the bar. Stopping costs nothing. Stop within 3 seconds and the ped can
still be robbed. After that the ped is spent.

The Rob option shows only when all of this is true:

- The ped is a human NPC, alive and on foot.
- The ped was not spawned or registered by another script.
- The ped has not been robbed before.
- You are on foot, close enough, and hold a weapon.
- You are not police, unless `PoliceCanRob` is on.

## The reactions

The server rolls a reaction each time a robbery starts.

| Reaction | Default weight | What happens |
|---|---|---|
| Surrender | 85 | The ped faces you with its hands up and stays put. You get cash at the end. |
| Flee | 12 | The ped runs. No cash. |
| Fight | 3 | The ped draws a knife or a bat and attacks. No cash. |

A ped that fled or fought cannot be tried again.

## The police alert

Each ped has one chance, 60 percent by default, to raise a police call when the robbery starts.
The call goes through `dps_npc` to the dispatch board as "Armed robbery", code 10-31, priority 2.
It carries the ped's position and the street, cross street and zone.
The board shows the call, sets the waypoint and draws the blip.
`dps_npc` limits how many calls one part of the map can raise.

## What the server checks

A player's game cannot grant money. The server decides everything that matters.

- The cash amount is rolled on the server when the robbery starts.
- One robbery per player at a time.
- The player must hold a weapon from their inventory, at the start and at the end.
- The ped must be real, alive, on foot and close to the player, at the start and at the end.
- The bar cannot be skipped. The server times it.
- A cooldown runs between payouts.
- Each ped pays once. Robbed peds are tracked until they leave the game or the resource restarts.

## Settings

All in `config.lua`.

| Option | Default | Meaning |
|---|---|---|
| `Distance` | `3.0` | How close you must be, in metres |
| `Duration` | `16` | How long the bar runs, in seconds |
| `Cooldown` | `30` | Seconds between payouts for one player |
| `MinPolice` | `0` | Officers that must be on duty before anyone can rob |
| `PoliceCanRob` | `false` | Whether police may rob peds |
| `AlertChance` | `60` | Chance of a police call, in percent |
| `Cash` | `{ min = 10, max = 100 }` | The payout range, paid as the `money` item |
| `Reactions` | `{ surrender = 85, flee = 12, fight = 3 }` | Weights for how a ped reacts |
| `FightWeapons` | `{ 'WEAPON_KNIFE', 'WEAPON_BAT' }` | What a fighting ped may draw. Empty means fists. |

## Install

1. Put this folder in your server's `resources`.
2. `ensure dps_lootpeds` after `ox_lib`, `ox_target`, `ox_inventory`, `qbx_core` and `dps_npc`.

## Needs

- `ox_lib`
- `ox_target`
- `ox_inventory`
- `qbx_core`
- `dps_npc`

The police call also needs a dispatch board behind `dps_core`. Without one the robbery still works and no call is raised.

## Planned

Looting dead peds may return later.

## Credit

Descends from mh-lootpeds by MaDHouSe.

## Licence

GPL-3.0. See `LICENSE`.

## Recent changes

- **4.0.0** Rewritten as armed robbery of street NPCs. Qbox only. Dead-ped looting, the framework bridge and the loot tables are gone.
