# Sell Guns

Sell your guns at any gun store in story mode, in a menu that looks and works like the store's own.

Walk up to the clerk, look at them and press **K**. Pick a gun, spin it around in 3D, check its stats, and sell it. The money goes into BuckMe.

**[Download the latest version](../../releases/latest)** (get `Sell.guns.zip`). This repository is the source.

## Features

- A menu made to match the store's: same tabs, layout, sounds and controls
- Your guns in 3D with the mods you put on them. Turn, zoom and move them with the mouse
- Sells guns you're carrying, guns in storage and guns in your trunk
- One gun, one sale: the game gives both characters a copy of every gun you buy and every unique you find, so selling one takes both copies and pays for the mods on both. Your partner's copy goes within seconds if they're with you, or else the next time you meet up or play as them
- Unique variants are listed separately under their own names and shown with their own look, so you always know exactly which gun you're selling
- K switches between buying and selling
- Prices come from the game itself, chapter 1 discounts included
- The clerk won't buy when the store won't serve you, such as when you're wanted

## What you get

| Gun | Pays |
|---|---|
| Your own guns, and the mods you bought for them | 75% of the store price |
| Guns you picked up | 20% |
| Unique guns | 150% of the regular gun's price |

Don't like those numbers? Change them in `config.ini`, along with the key, sounds and 3D view.

**A sale can't be undone.** Most unique guns can't be bought anywhere, so keep a copy of your save.

## Requirements

- GTA 6, Xbox Series build 1.0.2.1, running on a PC. Made and tested on VODKA 0.9.2; other launchers haven't been tried
- [ViceHook](https://github.com/0x000NULL/vicehook) 0.34.0 or newer
- Story mode only

## Install

1. Close the game.
2. Copy `SellGunsPay.asi` and the `scripts` folder into your launcher's `mods` folder.
3. Start the game.

To remove it, delete `mods\SellGunsPay.asi` and `mods\scripts\sell-guns`.

## Running a different version?

This was only made and tested for the versions above. If yours is different, you can have Claude adapt it: give it the source download and tell it which game build, launcher and ViceHook version you have. The source includes `CLAUDE.md`, a porting guide that lists everything tied to the game version and how to test it safely. Back up your saves first; a converted version is as untested as any new mod.

## Known bugs

- **Your partner doesn't always get a copy of a gun you buy.** That's the game, not the mod: it skips them if they already have any version of that gun, such as a unique one. If you buy it again as them, it counts as a second gun and sells on its own.

## Something wrong?

Set `details = 1` in `config.ini`, make it happen again, and send `mod.log` and `ViceHook.log` with your report. Say which launcher and version you use.

## Made with AI: use at your own risk

All of the code was written by Claude. No human programmer has reviewed it. I only directed the work and bug-tested it in the game. The [full source is on GitHub](https://github.com/LennyInfinity1/sell-guns) if you want to check it yourself.

## License

MIT: use it, change it and share it however you want, as long as you keep the credit to LennyInfinity1 and the license text with it. The parts from the projects below stay under their own licenses.

## Credits

- Inspired by "Vendre armes" by Valentin, which first showed how to sell guns as a proper sale
- [ViceHook](https://github.com/0x000NULL/vicehook) by Ethan Aldrich (MIT), with parts of bcpack-rs by Ahmet Dedeler and silicon-rans by Microsoft
- [VISE](https://github.com/letilav0/VISE) by letilav0 (MIT)
