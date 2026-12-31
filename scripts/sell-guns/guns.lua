-- Every gun the mod buys: its number in the game, and which tab and category of the store it goes in. Names and prices come
-- from the game itself; the ones here are only for when those can't be read. Numbers, names and groups: ViceHook's list of
-- weapons (menu/weaponlist.h, MIT). Prices: read from the game, build 1.0.2.1. Two prices: the first is chapter 1's.
-- Not in the list, so never sold: tools, sports gear and other odd items.
local guns = {}
local kind, tab, category
local function group(...) kind, tab, category = ... end
local function gun(hash, name, price, otherTab, otherCategory)
  local low, high = price, price
  if type(price) == "table" then low, high = price[1], price[2] end
  guns[hash] = {name = name, kind = kind, low = low, high = high, place = {otherTab or tab, otherCategory or category}}
end

group("Pistol", 1, 1)
gun(0x63701876, "Duke 1922 Pistol", 1050)
gun(0x29EB8AE0, "Fairview Kalinga .50", 3100)
gun(0x362C337E, "Girardi ES9 Pistol", 700)
gun(0x58A6DAA2, "Klose K17 MCD Pistol", 1700)
gun(0x5875B5DC, "Klose K17 Pistol", 975)
gun(0x7F0243FE, "Pistol")
gun(0x9FCAD864, "Schlamm DRX Pistol", 2100)
gun(0xA0F6D6A7, "Scorpio Nipper .38", 550)
gun(0xB46F4EFE, "Girardi ES18 Pistol", 1550)

group("Revolver", 1, 2)
gun(0x63900E61, "Duke Mustang .357 Revolver", 1800)
gun(0xB0942FB7, "Hawk & Little .38", 1075)
gun(0x796A1F2A, "Hawk & Little Morgan", 3300)
gun(0xA96D4140, "Scorpio Akulus Revolver", 3000)
gun(0x40C2BFB8, "Wortham WCR1", 600)

group("Submachine gun", 2, 1)
gun(0x78F78BAD, "AdB PD-90", 3350)
gun(0x5EA6E528, "BZI Vatra", 1200)
gun(0x3B209582, "Deever Tech DSG SMG", 1350, 1, 3)
gun(0x42A2194A, "Schlamm DW-9 SMG", 1750)
gun(0x9B877501, "Vom Feuer VF5", 2325)
gun(0xEDDA1BF8, "Vom Feuer VF5C", 2600)
gun(0x241C85A2, "Wortham W-10", 825, 1, 3)
gun(0x817F229B, "Zhang Wu Type 9", 1100, 1, 3)

group("Shotgun", 2, 2)
gun(0x73C0E6BD, "Fortune & Son Gorse 425", 850)
gun(0xF238661C, "Fortune & Son Moreland 850", {350, 700})
gun(0x2E40179C, "Girardi AZ1200 Shotgun", 2300)
gun(0xA4C51AAE, "Girardi Super400 Shotgun", 2825)
gun(0x218CBD7D, "Girardi Verro Shotgun", 2700)
gun(0x8A47693C, "Goodwin Comshot 12", 3825)
gun(0x62315124, "Kozlov KVGA-12", 3650)
gun(0x6EE185AC, "Mason & Keen Longshot", 1425)
gun(0xDD26FA33, "Mason & Keen Shortstraw", 1625)
gun(0xE33BF980, "Shotgun")
gun(0x3A7F4DE1, "Shrewsbury Drifter Shotgun", 1150)
gun(0xF6A49C8C, "Shrewsbury Hobo Shotgun", 1325)

group("Assault rifle", 2, 3)
gun(0xD20C3144, "AdB FRA", 2875)
gun(0xA13BCF8E, "Assault Rifle")
gun(0x298D4E30, "Duke 556 Assault Rifle", 1450)
gun(0x1CDD313E, "Hillinger Heathen", 2450)
gun(0x01B42DD9, "Kozlov Hind Assault Rifle", 1700)
gun(0x5DD5E66D, "Kozlov KZ-59", 1250)
gun(0xB371B958, "Vom Feuer VF-G1", 3700)

group("Tactical rifle", 2, 4)
gun(0xE685E32F, "Hawk & Little Mediator", {450, 900})
gun(0xACBF3E81, "Hillinger M306", 2375)
gun(0xCF339C0D, "Hillinger M306 TMR", 2550)
gun(0x77080F3E, "Wortham W-14", 1400)
gun(0x5694B416, "Wortham W-22", 1100)

group("Sniper rifle", 2, 5)
gun(0xF6F083A9, "Fairview FF-50", 3975)
gun(0x2F824957, "Fairview FF-SR", 2950)
gun(0x13A8DC79, "Fortune & Son Laird 350", 950)
gun(0x3DB03763, "Shrewsbury SM-69", 1850)
gun(0xC4E9D4ED, "Shrewsbury SMS-01", 2150)

group("Machine gun", 2, 6)
gun(0xD1882243, "AdB M350", 10000)
gun(0xF2FB85F4, "Goodwin LMG 6", 15250)

group("Launcher", 2, 7)
gun(0x9C7767FE, "Arras Bullhead")
gun(0x7115D13A, "Deever Tech GLR40", 15500)
gun(0x1FEF3CBD, "Hauners H-AT", 16000)
gun(0x5DDF8E20, "Hauners H-AT", 16000)
gun(0x9A605B86, "Hillinger Boomer", 12000)

group("Explosive", 3, 2)
gun(0x82ACE2D4, "Flash Grenade")
gun(0xC24E18BF, "Frag Grenade", 140)
gun(0x517AB3F0, "Molotov")
gun(0x25EAE03C, "Sticky Bomb", 185)

group("Special", 3, 1)
gun(0xCECD88AB, "Arras Flasher")
gun(0xF591E1D5, "Coil Shocker")

group("Melee", 3, 1)
gun(0xA856495A, "Aluminum Bat")
gun(0x29E48687, "Baseball Bat")
gun(0x304358ED, "Baton", 160)
gun(0xE9578D10, "Brass Knuckles", 95)
gun(0x8D6185FC, "Bushcraft Knife", 230)
gun(0x98E79C22, "Chef's Knife")
gun(0x3BB4EDF6, "Claw Hammer")
gun(0xF59F9D17, "Claw Hammer")
gun(0x573FE73A, "Claw Hammer")
gun(0xD5B28DE0, "Cleaver")
gun(0x92B24A47, "Club Hammer")
gun(0x4969611C, "Combat Knife", 285)
gun(0xD39BACD9, "Crowbar")
gun(0xEC26DA4A, "Diving Knife", 300)
gun(0xBB98E9A9, "EDC Knife", 275)
gun(0x1F1A340C, "Fillet Knife")
gun(0x6B992EEE, "Hunting Knife", 125)
gun(0xED6E6008, "Machete")
gun(0x72E7B75C, "Mallet")
gun(0x2EDAFB4B, "Pipe")
gun(0xDC972F17, "Pipe Wrench")
gun(0x2ADA4BA0, "Pipe Wrench")
gun(0x25DCBACC, "Pool Cue")
gun(0xFB1F3128, "Shovel")
gun(0x57DF654F, "Shovel")
gun(0xCD41EFD4, "Shovel")
gun(0x027DF103, "Sledgehammer")
gun(0x44B3E022, "Spade")
gun(0xA17B7528, "Survival Knife", 315)
gun(0x3DEF9F33, "Switchblade", 290)
gun(0xC64CC482, "Torque Wrench")
gun(0x8A545EC9, "Vegetable Knife")
gun(0x6531E559, "Wrench")

-- No store ever sells these, so once sold they'd be gone for good: not for sale.
for _, hash in ipairs{0x796A1F2A, 0xCECD88AB, 0xF591E1D5} do guns[hash].keep = true end     -- H&L Morgan, Arras Flasher, Coil Shocker

return guns
