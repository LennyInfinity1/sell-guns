# Porting Sell Guns to another setup

Written for Claude (or anyone else) changing this mod to run on another launcher, ViceHook version or game build. It was made
for GTA 6 Xbox Series build 1.0.2.1 (game version number 1794606036) on VODKA 0.9.2 with ViceHook 0.34.0 or newer. Nothing
else has been tried. Everything below was read from that build; treat it as a starting point on any other, not as fact.

## First, find out what changed

Ask the player for: game build, launcher and version, ViceHook version (first lines of `ViceHook.log`), and `mod.log` from
`mods/scripts/sell-guns` after a try with `details = 1` in `config.ini`. Then:

| What's different | What to expect |
|---|---|
| Only the launcher | Probably nothing to change: the mod talks to ViceHook, not to the launcher. Check that ViceHook itself loads there |
| Only ViceHook | Look for `CALL FAILED` and `ERROR` in `mod.log`, and compare the `vh.*` functions used with its Lua docs |
| The game build | Every address below has to be found again. Natives called by name or number may still work; check each |

## How it's put together

- `scripts/sell-guns/main.lua`: everything the player sees and every decision. In the download the other Lua files are merged
  into it; work on the separate files in the source and merge at the end, or ship them separately (`require` works).
  - `guns.lua`: the guns it buys, their tab, fallback names and prices
  - `models.lua`: which 3D model belongs to which gun, and parts that need special care
  - `pictures.lua`: flat pictures, for when 3D is off or fails
- `plugin/`: `SellGunsPay.asi`, for what Lua can't do: adding money, 3D guns, sounds, the game's prompts, hiding sold guns.
  The two talk through ViceHook events named `sell_guns:*`, listed at the top of `SellGunsPay.cpp`, `GunView.h` and `Keys.h`.

## Rules to keep

These keep players from losing guns or getting money for nothing. Don't relax them to make something work.

1. Pay only after the game confirms the gun is gone. If it's still there, nothing was sold.
2. A gun goes only if the plugin answered first. If payment fails afterwards, it's stored as owed and paid at the next opening.
3. If the game can't say whether a gun is unique, it isn't for sale.
4. A sold unique that comes back isn't paid for twice (`wasSold`; `sold_by` in `store.json`, one list per playthrough).
   Only one bought again in a store is (`Twin.boughtAgain`), and that needs all three of the plugin's unlock hooks on.
   The other character's copy, and that of a bought gun (`Twin`), is taken when they're near or
   played (`view.copies`, `view.clearCopies`). That deletes guns with nobody pressing a key, so
   keep every check in it: both inventories readable, same playthrough, made together with the sold gun, sold gun really gone.
5. A bought gun is on both characters and is paid once. The mods on both copies are paid with it, and never twice (`Twin.markPaid`).
   Two that were bought separately are two guns (`Twin.together`).
6. Game memory is only read, never written. A read that doesn't fit gives nothing, and the mod falls back.
7. `SellGunsPay.asi` installs its hooks only where the bytes match. Never remove that check; find the new place instead.

## What's tied to game build 1.0.2.1

Addresses are offsets from the game's base (`vh.game_base()`, `getGameBase()`).

**Lua (`main.lua`)**

| Name | Value | What it is | If it's wrong |
|---|---|---|---|
| `PRICES` | `0xABB9AA8` | pointer to the price tables; layout is in the comment above it | prices from `guns.lua` |
| `NAMES` | `0xABB75A0` | pointer to the item name table; layout is in the comment above it | names from `guns.lua`, no names for mods |
| `CASH` | `0x7C407083` | the currency that is dollars | no prices from the game |
| `FIRST_CHAPTER` | `0x04867D25` | price id of the half prices in chapter 1 | wrong price for two guns |
| `ID` table | | natives called by number, as ViceHook had no sure name for them | `CALL FAILED` in the log |
| `partnersInventory` | `0xC0000002`, `0xC0000003` | Lucia's and Jason's inventories | the partner keeps a copy of a sold unique |
| `SLOT_*` | | inventory slots: own, picked up, in the trunk | guns missing from the menu |
| `item()` | bytes 16, 36, 40, 48 | gun, slot, equipped, count in an inventory record | wrong guns or none: check this early |
| `STATS` | | effect numbers of the four stat bars | no stats |
| `KNOWN` | | the store's font names | Windows fonts |

**Plugin**

| Where | Value | What it is | If it's wrong |
|---|---|---|---|
| `GunModel.h` `kBuild` | `1794606036` | the build the 3D code is allowed to run on | flat pictures |
| `GunModel.h` `kImage` | `0xB06D000` | size of the game's image | |
| `GunModel.h` `kPin`, `kUnpin` | `0x381A110`, `0x205D410` | hold and release a "create" task | can crash |
| `GunModel.h` `kArrayType` | `0xABC4750` | type of the array the parts are passed in | can crash |
| `GunModel.h` `programVia` | `0x1478`, `0x20`, `0x144`, `0x148` | the way to the running script and its task types | no 3D |
| `GunView.h` `g_direct` | 7 addresses | natives called directly for smooth movement; each is checked by its number | less smooth |
| `Glow.h` `find(...)`, `0xAB7ED20`, the byte pattern | | lights in every frame; the store's exposure values | flicker, wrong brightness |
| `SellGunsPay.cpp` `hookUp` | `0x044D2510`, `0x01500390`, `0x020F4290` | the three unlock checks; bytes are checked | sold uniques show up in the loadout screen |

**Change `kBuild` last.** It's the safety catch: until every address in `GunModel.h` is confirmed on the new build, the wrong
number means flat pictures and the right one can mean a crash.

## A good order

1. Back up the player's saves. Do all testing on a copy.
2. Set `models = 0` in `config.ini` and get the plain menu working: clerk found, guns listed, right names and prices.
3. Check a price in the log against the store's own shelf, for a normal gun and for Fortune & Son Moreland 850 (two prices).
4. Sell one cheap gun. Check that it's gone, that BuckMe went up by the right amount, and that both hold after saving and
   loading. Then a picked-up gun, one from the trunk, one with mods, and a unique last.
5. Find the unlock checks again, so a sold unique stays out of the loadout screen.
6. Do the 3D last: `GunModel.h` first, then `GunView.h` and `Glow.h`.

**Finding an address again:** start from the old build if there's a copy of it. Take 20 to 40 bytes at the old place, blank out
the parts that are addresses, and search for them in the new one; ViceHook's `patternFind` does that. The two tables can also be
found by what's in them: a sorted list of 0x28-byte entries where the Klose K17 (`0x5875B5DC`) leads to 975. ViceHook's and
VISE's newer releases may already have moved some of these; look there first.

## Good to know

- `main.lua` is at Lua's limit of 200 local variables in one function. Put new ones in the `view` table or in a `do ... end`.
- ViceHook reloads the Lua part when `main.lua` changes. The plugin needs the game closed.
- Screen positions are for 2560 x 1440 and are scaled from there.
- The store refuses service by the rules in `view.refuses`. They were worked out by recording what its scripts ask the game.
- "Partner nearby" is 25 m from the door the player came in by. It only decides how high SELL is drawn.

## Tests

`tests/` has a pretend game (from ViceHook's Lua template, MIT) and 91 checks of selling, paying, prices and the menu.
From the `tests` folder, with Lua 5.4: `lua tools/test.lua tests/test_main.lua`. Run them after every change. They prove the
logic, not the addresses: only the real game does that.

## Building the plugin

In `plugin/`, with MinGW-w64 and ViceHook's SDK (in its C++ template):

    x86_64-w64-mingw32-g++ -std=c++17 -O2 -s -shared -static -DNOMINMAX -DWIN32_LEAN_AND_MEAN -DUNICODE -ISDK/inc SellGunsPay.cpp vicehook/ttpf.cpp SDK/lib/ViceHook.lib -o SellGunsPay.asi

## Tell the player

What you changed, what you tested in the game and what you couldn't. If you share the result, keep the licences in README.txt.
