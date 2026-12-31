SellGunsPay.asi pays for guns sold with the Lua mod in scripts\sell-guns. It adds money, tells the game that sold unique guns
aren't unlocked any more (so the loadout screen doesn't offer them), makes copies of the game's gun pictures without the pink rim (it only reads the game's files) and plays the game's own shop menu sounds. Only when that mod asks.
Built from SellGunsPay.cpp with MinGW-w64 against the ViceHook 0.34.0 SDK:
  x86_64-w64-mingw32-g++ -std=c++17 -O2 -s -shared -static -DNOMINMAX -DWIN32_LEAN_AND_MEAN -ISDK/inc SellGunsPay.cpp vicehook/ttpf.cpp SDK/lib/ViceHook.lib -o SellGunsPay.asi
Where the game checks unlocks: VISE, core/src/native_items.cpp.
Reading the game's pictures: ttpf.cpp, ttpf.h and gamepictures.h from ViceHook (MIT, see vicehook/LICENSE), unchanged.
ttpf.cpp holds parts of bcpack-rs by Ahmet Dedeler (MIT/Apache-2.0) and Microsoft's silicon-rans (MIT); see its header.
How to play the game's sounds: VISE (MIT, (c) 2026 letilav0), core/src/game_ui.cpp.

GunView.h, GunModel.h, Lock.h: the gun in 3D behind the menu. How the game builds one and darkens the shop was read from
recordings of its own store. How a script can wait for the game's "create" tasks: ViceHook, src/spawn.cpp. Several natives'
names and the control list: VISE.
Keys.h: with K the menu changes places with the store's own. The game has no call for that, so this presses the right mouse
button, E or Ctrl as a player would: only then, only in the game's window. Prompts.h: the game's prompts in the shop, away
while the menu is up. StoreLook.h: how the store's menu exposes its picture, read in the game.
