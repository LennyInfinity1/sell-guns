-- Sell guns: sell your guns, carried or stored, to a gun store clerk.
-- Inspired by "Vendre armes" by Valentin, which first showed how to sell a gun as a proper sale.
-- SellGunsPay.asi does the paying. A gun is paid for only once the game no longer has it.
-- Made for game build 1.0.2.1. Changing it for another build, launcher or ViceHook? Start with CLAUDE.md in the source
-- download: it lists every address and number tied to the build, what happens when each is wrong, and how to test safely.

local Guns = require("guns")

local OPEN_DISTANCE, CLOSE_DISTANCE, FACE_ANGLE = 4.0, 6.0, 70.0
local SCAN_MS = 300

local SLOT_WEAPONS, SLOT_OWNED, SLOT_PICKED_UP, SLOT_TRUNK = 0x5FF915FB, 0x7A78C04D, 0x1D2757A5, 0xB0D77466
local REASON_SOLD, TAG_UNIQUE, SHOP_TYPE = vh.joaat("SOLD"), vh.joaat("CI_TAG_UNIQUE_WEAPON"), vh.joaat("ammunation")

-- Models of gun store staff, from ViceHook's list of the game's people.
local CLERKS = {
  [0x8566220304C8BF4F] = "s_f_x_aa_ammunationcity_00", [0xFA25FE0CDAF5B302] = "s_f_x_aa_ammunationphils_00",
  [0xF2AE901FB13E0D9D] = "s_f_x_aa_ammunationrural_00", [0x4FA07D230E619966] = "s_m_x_aa_ammunationcity_00",
  [0x76B312E007E2F9A3] = "s_m_x_aa_ammunationrural_00",
  -- some gun counters are run by a pawn shop's people
  [0xC4781C17670810FD] = "s_f_x_aa_pawnshopstafflow_00", [0xE0ADBB9BB33B815A] = "s_f_x_aa_pawnshopstaffmid_00",
  [0xA6FCB79C76D2293D] = "s_m_x_aa_pawnshopstafflow_00", [0x3F4D85C0CD72133F] = "s_m_x_aa_pawnshopstaffmid_00",
}
-- Works at a gun store but sells nothing, so buys nothing either: the man at the shooting range.
local NOT_CLERKS = {[0x32B8FA7FAEF12B7C] = "s_m_x_aa_shootingrangeworker_00"}

-- Natives ViceHook has no name for, or a guessed one: called by id.
local ID = {
  closest_shop = 0x19AE747E17A5C889, is_shop_type = 0x2DA75B0B6ABD5FFE, role_area = 0x21C0E8FEBFE08354,
  shop_anchor = 0x46672075B8E14E2E, root_guid = 0x3A4F8A203A40DC55, mission_inventory = 0xFDF92E7C584EED5A,
  version_on_object = 0x0BBE7D0D80981DB3, effect_playing = 0x651F95D81107C58A,
  store_gun = 0x462AB879AFF3BBB1, take_gun = 0xD7510256C5C1AE15,
}

-- ---- log ----------------------------------------------------------------------------------------------------------

local details = vh.config.get("log", "details", false)

local function log(...)          -- always
  vh.log_file(...)
end
local steps = {}
local function trace(...)        -- written at once with details = 1
  if details then vh.log_file("  ", ...) return end
  steps[#steps + 1] = string.format("%8d  ", vh.ticks() % 100000000) .. table.concat({...}, " ")
  if #steps > 80 then table.remove(steps, 1) end
end
local function writeSteps()      -- after a problem: what led up to it
  if #steps > 0 then vh.log_file("steps before this (time in ms):\n  " .. table.concat(steps, "\n  ")) end
  steps = {}
end
local last = {}
local function traceChange(what, text)   -- only when it differs from last time
  if last[what] ~= text then last[what] = text trace(what .. ": " .. text) end
end
local function say(text, seconds)
  log("shown: " .. text)
  local ok, id = pcall(vh.hud.toast, text, seconds or 5)
  if not ok or not id then pcall(vh.notify, text) end
end

-- ---- natives ------------------------------------------------------------------------------------------------------

local failedOnce = {}
-- true and the result, or false when the call failed. A failure is logged once and never stops the mod.
local function call(name, ...)
  local ok, r = pcall(vh.native, ID[name] or name, ...)
  if ok then return true, r end
  if not failedOnce[name] then
    failedOnce[name] = true
    log("CALL FAILED " .. name .. ": " .. tostring(r))
  end
  return false, nil
end
local function value(name, ...) local _, r = call(name, ...) return r end
local function yes(name, ...)    -- calls by id may give a number instead of a boolean
  local r = value(name, ...)
  if math.type(r) == "integer" then return r & 0xFFFFFFFF ~= 0 end
  return r == true
end
local function u32(n) return math.type(n) == "integer" and n & 0xFFFFFFFF or nil end

local function player() return value("PLAYER::PLAYER_PED_ID") end
local function position(e) return e and value("ENTITY::GET_ENTITY_COORDS", e, true) end
local function distance(a, b)
  if not a or not b then return math.huge end
  local x, y, z = a.x - b.x, a.y - b.y, a.z - b.z
  return math.sqrt(x * x + y * y + z * z)
end
local function modelOf(e)
  local ok, m = pcall(vh.model_key, e)
  return ok and m or nil
end
local function modelText(m)
  if not m then return "unknown model" end
  local ok, name = pcall(vh.model_name, m)
  return string.format("0x%016X %s", m, ok and name or CLERKS[m] or "?")
end
local function pause(ms) vh.wait(ms) end

-- ---- the clerk ----------------------------------------------------------------------------------------------------

local taught = vh.store.get("taught", {})
if type(taught) ~= "table" then taught = {} end
local function taughtKey(m) return string.format("m%016X", m) end

local function interiorOf(e) return u32(value("INTERIOR::GET_INTERIOR_FROM_ENTITY", e)) or 0 end

-- People close to the player, nearest first: {ped, far, facing, model}.
local function peopleAround(me, radius)
  local pos = position(me)
  if not pos then return {} end
  local list, seen = {}, {}
  local function add(ped, from)
    if not ped or ped == me then return end
    for _, p in ipairs(seen) do if p == ped then return end end
    seen[#seen + 1] = ped
    local far = distance(pos, position(ped))
    if far > radius or yes("PED::IS_PED_A_PLAYER", ped) or not yes("PED::IS_PED_HUMAN", ped) then return end
    if yes("ENTITY::IS_ENTITY_DEAD", ped) then return end
    list[#list + 1] = {ped = ped, far = far, from = from, model = modelOf(ped),
                       facing = yes("PED::IS_PED_FACING_PED", me, ped, FACE_ANGLE)}
  end
  local ok, near, why = pcall(vh.nearby, "ped", pos, radius)
  if ok and near then
    for _, p in ipairs(near) do add(p, "nearby") end
  else
    traceChange("vh.nearby", "no list: " .. tostring(ok and why or near))
  end
  -- vh.nearby only knows people the game already gave a handle. This asks the game itself.
  local out = vh.buffer(64)
  local called, found = call("PED::GET_CLOSEST_PED", pos, radius, true, true, out, false, true, true, true)
  if called and found then
    local read, ped = pcall(out.entity, out, 0)
    if read then add(ped, "closest") end
  end
  table.sort(list, function(a, b) return a.far < b.far end)
  return list
end

-- Is the player inside the nearest gun store? True when the store's marker is in the interior the player is in.
local function gunStoreNear(me)
  local pos, inside = position(me), interiorOf(me)
  if not pos or inside == 0 then return false end
  local shop = value("closest_shop", pos, 80.0, SHOP_TYPE)
  if not shop or shop == 0 or not yes("is_shop_type", shop, SHOP_TYPE) then return false, shop end
  local anchor = value("shop_anchor", shop)
  if type(anchor) == "number" or not anchor then return false, shop end
  for up = 0, 2 do   -- the marker can sit right at the floor
    if u32(value("INTERIOR::GET_INTERIOR_AT_COORDS", {x = anchor.x, y = anchor.y, z = anchor.z + up})) == inside then return true, shop end
  end
  return false, shop
end

local function hasStaffRole(ped)
  local role = u32(value("role_area", ped))
  return role ~= nil and role ~= 0, role
end

local function whyClerk(p)
  if p.model and NOT_CLERKS[p.model] then return nil end
  if p.model and CLERKS[p.model] then return "gun store model" end
  if p.model and taught[taughtKey(p.model)] then return "taught" end
  return nil
end

local function findClerk(me)
  if yes("PED::IS_PED_IN_ANY_VEHICLE", me, false, false, false) then return nil end
  local people = peopleAround(me, OPEN_DISTANCE)
  local best
  for _, p in ipairs(people) do
    p.why = whyClerk(p)
    if p.why and p.facing and not best then best = p end
  end
  local lines = {}
  for _, p in ipairs(people) do
    lines[#lines + 1] = modelText(p.model) .. (p.facing and " faced" or " not faced") .. (p.why and " CLERK (" .. p.why .. ")" or "")
  end
  traceChange("people within " .. OPEN_DISTANCE .. " m", #lines == 0 and "none" or table.concat(lines, " | "))
  return best, people
end

-- Who the game has him focused on: it shows its own choices for that person, such as "Weapons & mods", and so does this mod.
-- Both answers came and went with its own prompts, to the frame (log of Dec 28, 2026).
local target = vh.buffer(16)
local function focusedOn(ped)
  local who
  if yes("PLAYER::_IS_PLAYER_FREE_FOCUSING", 0) and yes("PLAYER::GET_PLAYER_INTERACTION_TARGET_ENTITY", 0, target, false, false) then
    local read, e = pcall(target.entity, target, 0)
    who = read and e or nil
  end
  traceChange("focus", who == nil and "nobody" or who == ped and "the clerk" or "someone else")
  return who ~= nil and who == ped
end

local function report(me)
  log("---- report ----")
  local pos = position(me)
  if pos then log(string.format("player at %.1f %.1f %.1f, interior %d", pos.x, pos.y, pos.z, interiorOf(me))) end
  local shop, id = gunStoreNear(me)
  log("gun store near: " .. tostring(shop) .. ", id " .. tostring(id))
  local state = vh.game_state()
  log("game state: " .. (state and (state.free and "free" or tostring(state.reason)) or "unknown"))
  for _, p in ipairs(peopleAround(me, 12.0)) do
    local _, role = hasStaffRole(p.ped)
    log(string.format("person %.1f m, %s, %s, interior %d, role %s, found by %s", p.far, modelText(p.model),
      p.facing and "faced" or "not faced", interiorOf(p.ped), tostring(role), p.from))
  end
  log("---- end of report ----")
end

local function teach(me, aimedAt)          -- aimedAt: only the one he's focused on
  for _, p in ipairs(peopleAround(me, OPEN_DISTANCE)) do
    if p.facing and (not aimedAt or focusedOn(p.ped)) and p.model and not NOT_CLERKS[p.model] then
      taught[taughtKey(p.model)] = true
      vh.store.set("taught", taught)
      log("taught clerk: " .. modelText(p.model))
      say("Got it, this person now buys guns. Focus on them to sell.")
      return true
    end
  end
  if aimedAt then return false end
  report(me)
  say("Nobody in front of you to teach. Stand close and look at the clerk.")
  return false
end

-- ---- the player's guns --------------------------------------------------------------------------------------------

local function inventoryOf(me) return value("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", me) end

local function child(inv, parent, i)
  local out = vh.buffer(64)
  return yes("INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_CHILD", inv, parent, i, out) and out or nil
end
local function item(inv, guid)
  local out = vh.buffer(256)
  local called, found = call("INVENTORY::INVENTORY_GET_INVENTORY_ITEM", inv, guid, out, false)
  if not called then return nil, "failed" end
  if not found then return nil end
  return {hash = out:u32(16), slot = out:u32(36), count = out:u32(48), equipped = out:u32(40) ~= 0, record = out}
end
local function guidText(b) return string.format("%016X%016X", b:i64(0), b:i64(8)) end

-- true or false, nil when the game doesn't say (then the gun isn't sold)
local function isUnique(inv, guid, hash, depth)
  local called, tagged = call("ITEMDATABASE::_ITEMDATABASE_DOES_ITEM_HAVE_TAG", hash, TAG_UNIQUE, 0)
  if not called then return nil end
  if tagged then return true end
  if depth >= 2 then return false end
  for i = 0, 29 do
    local g = child(inv, guid, i)
    if not g then break end
    local part = item(inv, g)
    if part then
      local r = isUnique(inv, g, part.hash, depth + 1)
      if r ~= false then return r end
    end
  end
  return false
end

-- Every gun the game lists for the player, one entry per copy; nil and why when it can't be read.
local function readGuns(inv)
  if not inv then return nil, "no inventory id" end
  local root = vh.buffer(64)
  if not call("root_guid", inv, root) then return nil, "no inventory root" end
  local case, n = nil, 0
  for i = 0, 199 do
    local g = child(inv, root, i)
    if not g then break end
    n = n + 1
    local o = item(inv, g)
    if o and o.slot == SLOT_WEAPONS then case = g break end
  end
  if not case then return nil, "no weapon slot among " .. n .. " entries" end
  local guns = {}
  for i = 0, 199 do
    local g = child(inv, case, i)
    if not g then break end
    local o = item(inv, g)
    if o then
      o.guid, o.id = g, guidText(g)
      guns[#guns + 1] = o
    end
  end
  return guns
end

-- In % of the shop price: regular guns of yours, guns picked up off the ground, and unique ones.
local USUAL = {rate = 75, pickup_rate = 20, unique_rate = 150}
local function rate(name)
  local r = tonumber(vh.config.get("sell", name, USUAL[name])) or USUAL[name]
  return math.max(1, math.min(500, math.floor(r)))
end

-- The game's own cash prices for an item (a gun or a mod): what the store asks for it right now and its highest price, or nil.
-- Reads only. An item has one or more prices, each with an id and things that must be unlocked for it. Two guns have a second
-- one, half as high, that the store only uses in the first chapter (its id: FIRST_CHAPTER; the price's data doesn't say so,
-- the store's script does: guides give the discount for that chapter, and later he paid the full price, Dec 30, 2026).
-- So: the lowest of those that count now. With none that counts, or a story that can't be read, the lowest of all.
-- A price: its id, a list of {currency, amount} at 0x10 (number at 0x18), a list of 8-byte unlocks at 0x20 (number at 0x28).
local gamePrice, cheapest
do
local CASH, FIRST_CHAPTER = 0x7C407083, 0x04867D25
local NOT_OFFERED = {[0x82F1E033] = true, [0x3B79583B] = true, [0x0C4302CE] = true}    -- skipped or special in the store's scripts; the second is "cost_free"
-- How far the story is: the highest chapter with a story mission that's on or finished, or nil when that can't be read.
local chapter, chapterAt
local function chapterNow()
  local now = vh.ticks()
  if chapterAt and now - chapterAt < 5000 then return chapter end
  chapterAt, chapter = now, nil
  local ok, why = pcall(function()
    local seen, any = {}, false
    for _, node in ipairs(vh.flow_active() or {}) do seen[node & 0xFFFFFFFF], any = true, true end
    if not any then return end
    local _, text = vh.flow("finished 20000")
    for id in (type(text) == "string" and text or ""):gmatch("%f[%w]%x%x%x%x%x%x%x%x%f[%W]") do seen[tonumber(id, 16)] = true end
    for _, m in ipairs(vh.missions()) do
      if m.kind == "Story" and seen[m.node & 0xFFFFFFFF] then chapter = math.max(chapter or 1, m.chapter) end
    end
  end)
  if not ok then chapter = nil traceChange("story", "can't be read: " .. tostring(why))
  else traceChange("story", chapter and "chapter " .. chapter or "no story mission found") end
  return chapter
end
-- The game's own list of prices (build 1.0.2.1, from ViceHook's docs): a table at PRICES with two lists, each {address, number},
-- at 0x30 and 0x48. An entry is 0x28 bytes, sorted by the item's number at its start, with its prices, 0x30 bytes each, at
-- 0x18 (how many: 0x20).
local PRICES = 0xABB9AA8
local function peek(at, format, size)
  local b = at and at > 0x10000 and vh.mem_read(at, size)
  return b and #b >= size and string.unpack(format, b) or nil
end
local function priceList(hash)
  local all = peek(vh.game_base() + PRICES, "<i8", 8)
  for _, at in ipairs{0x30, 0x48} do
    local list, high = peek(all and all + at, "<i8", 8), peek(all and all + at + 8, "<I2", 2) or 0
    local low = 0
    while list and low < high do
      local mid = (low + high) // 2
      local entry = list + mid * 0x28
      local h = peek(entry, "<I4", 4)
      if not h then break end
      if h == hash then
        local first, n, found = peek(entry + 0x18, "<i8", 8), peek(entry + 0x20, "<I2", 2) or 0, {}
        for i = 0, math.min(n, 64) - 1 do found[#found + 1] = first and vh.mem_read(first + i * 0x30, 0x30) end
        return found
      end
      if h < hash then low = mid + 1 else high = mid end
    end
  end
  return {}
end
local priceCache = {}
local function pricesOf(hash)
  local known = priceCache[hash]
  if known == nil then
    known = {}
    local ok, variants = pcall(priceList, hash)
    for _, v in ipairs(ok and variants or {}) do
      local price = {id = string.unpack("<I4", v, 1), needs = {}}
      local at, n = string.unpack("<i8", v, 0x11), string.unpack("<I2", v, 0x19)
      local list = at > 0x10000 and n > 0 and n <= 16 and vh.mem_read(at, n * 8)
      for i = 0, list and #list // 8 - 1 or -1 do
        local currency, amount = string.unpack("<I4I4", list, i * 8 + 1)
        if currency == CASH and amount > 0 and amount <= 1000000 then price.cash = math.min(price.cash or amount, amount) end
      end
      at, n = string.unpack("<i8", v, 0x21), string.unpack("<I2", v, 0x29)
      list = at > 0x10000 and n > 0 and n <= 16 and vh.mem_read(at, n * 8)
      price.unread = n > 0 and not (list and #list >= n * 8)
      for i = 0, not price.unread and n > 0 and n - 1 or -1 do
        price.needs[#price.needs + 1] = string.unpack("<I4", list, i * 8 + 1)
      end
      if price.cash then known[#known + 1] = price end
    end
    priceCache[hash] = known
  end
  return known
end
local function counts(price)
  if price.unread or NOT_OFFERED[price.id] then return false end
  if price.id == FIRST_CHAPTER and (chapterNow() or 1) > 1 then return false end
  for _, need in ipairs(price.needs) do if not yes("UNLOCK::UNLOCK_IS_UNLOCKED", need, 0) then return false end end
  return true
end
function gamePrice(hash)
  local now, low, high
  for _, p in ipairs(pricesOf(hash)) do
    low, high = math.min(low or p.cash, p.cash), math.max(high or p.cash, p.cash)
    if (not now or p.cash < now) and counts(p) then now = p.cash end
  end
  return now or low, high
end
function cheapest(kind)       -- what a gun no store sells counts as: the cheapest of its kind
  local least
  for hash, gun in pairs(Guns) do
    local price = gun.kind == kind and not gun.keep and (gamePrice(hash) or gun.low)
    if price and (not least or price < least) then least = price end
  end
  return least
end
end

local function nameOf(hash)
  local ok, text = pcall(vh.text_label_get, hash)
  return ok and type(text) == "string" and text ~= "" and text or nil
end

-- The name the store shows for an item. An item's own hash is a text only for some; for the rest the game keeps a table of
-- names (build 1.0.2.1, from VISE's docs/re-notes-wardrobe-sections.md): 0x30 bytes an item, sorted by hash, with a list of
-- labels, each {type, texts}. Reads only, and anything that doesn't fit gives nil.
local NAMES, LABEL_TYPES = 0xABB75A0, {0x73186832, 0x00DCA6E6, 0x1E32A1BB}
local function readAs(at, format, size)
  local b = at and at > 0x10000 and vh.mem_read(at, size)
  if b and #b >= size then return (string.unpack(format, b)) end
end
local itemText, itemName
do
function itemText(hash, kinds)     -- the first of those kinds of label that it has
  local name
  pcall(function()
    local all = readAs(vh.game_base() + NAMES, "<i8", 8)
    local list, n = readAs(all and all + 0x110, "<i8", 8), readAs(all and all + 0x118, "<I2", 2)
    local low, high = 0, n or 0
    while list and low < high do
      local mid = (low + high) // 2
      local at = list + mid * 0x30
      local h = readAs(at, "<I4", 4)
      if not h then return end
      if h == hash then
        local labels, count = readAs(at + 0x10, "<i8", 8), readAs(at + 0x18, "<I2", 2) or 0
        for _, kind in ipairs(kinds) do
          for i = 0, math.min(count, 16) - 1 do
            if readAs(labels + i * 0x18, "<I4", 4) == kind then
              local text = readAs(readAs(labels + i * 0x18 + 8, "<i8", 8), "<I4", 4)
              name = name or text and nameOf(text)
            end
          end
        end
        return
      elseif h < hash then low = mid + 1 else high = mid end
    end
  end)
  return name
end
local itemNames = {}
function itemName(hash)
  if itemNames[hash] == nil then itemNames[hash] = nameOf(hash) or itemText(hash, LABEL_TYPES) or false end
  return itemNames[hash] or nil
end
end

-- Which of a gun's parts were bought. The game lists every part the gun has, and the factory ones have prices too. Each
-- item's id has a counter in its upper half: the factory parts were made together with the gun, so theirs follow each
-- other, first in the list. What comes after that was bought. Parts bought in one go (a colour palette is 11 of them, and
-- costs what they add up to) follow each other too, and count as one purchase.
local function counter(id) return tonumber(id:sub(17, 24), 16), id:sub(25) end
local function boughtParts(parts)
  local factory, purchases, last, lastRest = true, 0, nil, nil
  for i, p in ipairs(parts) do
    local n, rest = counter(p.id)
    local follows = last ~= nil and n == last + 1 and rest == lastRest
    if i > 1 and not follows then factory = false end
    p.bought = not factory and p.price ~= nil
    if not factory and not follows then purchases = purchases + 1 end
    p.purchase = not factory and purchases or nil
    last, lastRest = n, rest
  end
  return purchases
end

local function partsOf(inv, guid)
  local parts = {}
  for i = 0, 59 do
    local g = child(inv, guid, i)
    if not g then break end
    local o = item(inv, g)
    if o then parts[#parts + 1] = {hash = o.hash, slot = o.slot, id = guidText(g), price = (gamePrice(o.hash))} end
  end
  return parts, boughtParts(parts)
end

local Twin = {all = vh.store.get("twins", {})}       -- the partner's copies of guns, see below
-- What was bought for a gun, {name, sum} for each purchase; a colour palette is many parts.
local function modsOf(parts)
  local bought = {}
  for _, p in ipairs(parts) do
    if p.bought and not p.paid then
      local b = bought[#bought]
      if not b or b.purchase ~= p.purchase then b = {purchase = p.purchase, names = {}, parts = 0, sum = 0} bought[#bought + 1] = b end
      b.parts, b.sum = b.parts + 1, b.sum + p.price
      local n = itemName(p.hash)
      if n and #b.names < 2 and b.names[#b.names] ~= n then b.names[#b.names + 1] = n end
    end
  end
  for i, b in ipairs(bought) do
    local name = b.parts > 4 and b.names[1] and b.names[1] .. " palette" or b.parts > 4 and "Color palette" or table.concat(b.names, " + ")
    b.name = name ~= "" and name or "Mod " .. i
  end
  return bought
end

-- One entry of the game's can hold several guns, its versions: your regular one and every unique one you found. Gives
-- the list of them, each {guid, id, hash, name, unique, pay, lines, mods}, or nil and why the entry isn't for sale.
-- guid is nil for a gun with no versions (grenades).
local function appraise(inv, g, info, picked)
  if not info then return nil, "not a gun that's for sale" end
  if info.keep then return nil, "special gun, can't be bought back" end
  local low, high = gamePrice(g.hash)
  local shop = low or info.low or cheapest(info.kind)
  local full = high or info.high or shop
  if not shop or not full then return nil, "no price known" end

  local versions, uniques = {}, 0
  for i = 0, 29 do
    local vg = child(inv, g.guid, i)
    if not vg then break end
    local v = item(inv, vg)
    if v then
      local u = isUnique(inv, vg, v.hash, 1)
      if u == nil then return nil, "can't tell whether it's unique" end
      versions[#versions + 1] = {guid = vg, id = guidText(vg), hash = v.hash, unique = u}
      if u then uniques = uniques + 1 end
    end
  end
  if #versions == 0 then versions[1] = {id = g.id, hash = g.hash} end
  if uniques == 0 then      -- the model itself can be a one of a kind
    local u = isUnique(inv, g.guid, g.hash, 2)
    if u == nil then return nil, "can't tell whether it's unique" end
    versions[1].unique = u
  end

  for _, v in ipairs(versions) do
    v.pay, v.lines, v.mods = 0, {}, 0
    v.name = v.unique and nameOf(v.hash) or itemName(g.hash) or info.name
    local function add(what, base, kind, mod)
      local percent = rate(kind)
      local pay = math.floor(base * percent / 100)
      v.pay = v.pay + pay
      v.lines[#v.lines + 1] = {what = what, detail = percent .. "% of ", base = base, pay = pay, mod = mod}
    end
    if v.unique then add(v.name, full, "unique_rate")
    else
      add("Gun", shop, picked and "pickup_rate" or "rate")
      local parts = v.guid and partsOf(inv, v.guid) or {}
      v.parts = parts
      if v.guid and not picked then Twin.markPaid(inv, v.hash, v.id, parts) end
      local bought = modsOf(parts)
      if #bought > 0 then v.mods = #bought end
      for _, b in ipairs(picked and {} or bought) do add(b.name, b.sum, "rate", true) end
    end
  end
  return versions
end

-- The store's tabs and categories.
local TABS = {
  {name = "SIDEARMS", "Pistols", "Revolvers", "Submachine Guns"},
  {name = "LONGARMS", "Submachine Guns", "Shotguns", "Assault Rifles", "Tactical Rifles", "Sniper Rifles", "Machine Guns", "Launchers"},
  {name = "EQUIPMENT", "Melee Weapons", "Explosives"},
}

-- What SellGunsPay.asi has to build to show a gun in 3D, as text: the model, +parts to put on, -parts to take off. As the
-- game's store does it: the version itself, which is all a unique one needs, then the bought parts, and off come the
-- factory parts from the same places (checked against recordings of four guns). nil: no 3D model known.
local Models = require("models")
local function buildOf(base, v)
  local model = Models.models[base]
  if not model then return nil end
  local list, filled = {string.format("%08X", model)}, {}
  if v.guid then
    list[2] = string.format("+%08X", v.hash)
    local odd, off = Models.odd[base] or {}, {}
    for _, p in ipairs(v.parts or {}) do
      if (p.bought or odd[p.hash] ~= nil) and #list < 50 then
        filled[p.slot] = true
        list[#list + 1] = string.format("+%08X", p.hash)
        if odd[p.hash] then off[#off + 1] = odd[p.hash] end
      end
    end
    for _, p in ipairs(v.parts or {}) do
      if not p.bought and odd[p.hash] == nil and filled[p.slot] then list[#list + 1] = string.format("-%08X", p.hash) end
    end
    for _, h in ipairs(off) do list[#list + 1] = string.format("-%08X", h) end
  end
  return table.concat(list, " ")
end

local refused = {}   -- copies the game wouldn't take away, until the game restarts

-- Unique guns that were sold, kept in store.json for each playthrough: hash = the ids they had. The game has a list of
-- unlocks apart from the inventory, and its loadout screen makes an unlocked gun again, with a new id, when it's picked
-- (seen Dec 2026, also for guns sold with their whole entry, once the model was bought again). So such a copy isn't paid, and
-- the plugin hides sold guns from the loadout. While it does, a new copy can only be one from a store, which sells a few
-- unique ones (they were sold out after a sale, Dec 31, 2026, but may come back): that's a gun like any other. With a gun's old id back in either one's inventory, a save from before the sale
-- was loaded: then it's a gun like any other.
-- The game also gives both characters a copy of each unique gun when one finds it. The sale takes the seller's; the other
-- one's goes when he or she is played next (clearCopies below).
-- An id is 16 digits that are the same for all, a counter, and 8 digits that things made in one go share. "Unarmed" is made
-- when a playthrough starts, for both characters at once, so its last 8 say which playthrough this is.
local soldBy, sold, play = vh.store.get("sold_by", {}), {}, nil
local function key(hash) return string.format("%08X", hash) end
local function playOf(guns)
  for _, g in ipairs(guns or {}) do if g.hash == 0x5595784F then return g.id:sub(25) end end
end
local function usePlay(inv)
  play = playOf(readGuns(inv)) or "unknown"
  local old = vh.store.get("sold", {})      -- before 1.17.0 there was one list for all
  if play ~= "unknown" and next(old) then
    soldBy[play] = soldBy[play] or old
    vh.store.set("sold_by", soldBy)
    vh.store.set("sold", {})
  end
  sold = soldBy[play] or {}
  traceChange("playthrough", play)
  Twin.findBought(inv)
end
local function guidOf(id)
  local b = vh.buffer(16)
  for i, at in ipairs{4, 0, 12, 8} do b:set_u32(at, tonumber(id:sub(i * 8 - 7, i * 8), 16)) end
  return b
end

-- The two characters' inventories are 0xC0000002 and 0xC0000003. Nil for any other, such as a mission's own.
local function partnersInventory(inv)
  local n = u32(inv)
  return (n == 0xC0000002 or n == 0xC0000003) and inv ~ 1 or nil
end
-- Is a sold gun still there under an old id, with one of the two? Nil when the inventory doesn't answer.
local function stillThere(inv, hash, ids)
  for _, where in ipairs{inv, partnersInventory(inv)} do
    for _, id in ipairs(ids) do
      local o, bad = item(where, guidOf(id))
      if bad then return nil end
      if o and key(o.hash) == hash then           -- and the entry it belongs to
        local parent = vh.buffer(16)
        for at = 0, 12, 4 do parent:set_u32(at, o.record:u32(0x14 + at)) end
        local entry, gone = item(where, parent)
        if gone then return nil end
        if entry or parent:i64(8) == 0 then return true end
      end
    end
  end
  return false
end
local function wasSold(inv, hash)
  local ids = sold[key(hash)]
  return ids ~= nil and stillThere(inv, key(hash), ids) == false
end
-- Was this copy made together with one that was sold, so the other half of a pair?
function Twin.ofSold(hash, id)
  for _, old in ipairs(sold[key(hash)] or {}) do
    if old == id or Twin.together(old, id) then return true end
  end
  return false
end
-- Bought again after the sale, not handed out by the loadout: only when the plugin says all its hooks are on.
function Twin.boughtAgain(hash, id) return Twin.hooked == true and not Twin.ofSold(hash, id) end
-- The sold versions one of the two has bought again, by key: those aren't hidden any more.
function Twin.findBought(inv)
  Twin.again = {}
  if not next(sold) or not Twin.hooked then return end
  for _, where in ipairs{inv, partnersInventory(inv)} do
    local guns = readGuns(where)
    for _, g in ipairs(playOf(guns) == play and guns or {}) do
      for i = 0, g.slot == SLOT_OWNED and 29 or -1 do
        local vg = child(where, g.guid, i)
        if not vg then break end
        local o = item(where, vg)
        if o and sold[key(o.hash)] and not Twin.ofSold(o.hash, guidText(vg)) then Twin.again[key(o.hash)] = true end
      end
    end
  end
end
local function rememberSold(v)
  local ids = sold[key(v.hash)] or {}
  for i = #ids, 1, -1 do if ids[i] == v.id then table.remove(ids, i) end end
  ids[#ids + 1] = v.id
  while #ids > 10 do table.remove(ids, 1) end
  sold[key(v.hash)] = ids
  if Twin.again then Twin.again[key(v.hash)] = nil end
  soldBy[play or "unknown"] = sold
  vh.store.set("sold_by", soldBy)
end

-- A gun bought in a store goes to both characters, but its mods only to the one who bought them (checked in the game, Dec 30,
-- 2026). So it's one gun, sold once: the sale pays for the mods on both copies, and the partner's copy goes when he or she is
-- played next. For each such gun, by its version's hash: the id that was sold, and the partner's that has to go. The
-- pistols and knives they start with aren't shared: their ids are as old as the playthrough.
-- The partner's own regular and unique versions, {guid, id} by hash. Nil when they can't be read, or belong to another playthrough.
function Twin.theirs(inv)
  local other = partnersInventory(inv)
  local guns = other and readGuns(other)
  if not guns or play == nil or play == "unknown" or playOf(guns) ~= play then return nil end
  local map = {}
  for _, g in ipairs(guns) do
    for i = 0, g.slot == SLOT_OWNED and 29 or -1 do
      local vg = child(other, g.guid, i)
      if not vg then break end
      local o, id = item(other, vg), guidText(vg)
      if o and id:sub(25) ~= play then map[o.hash] = {guid = vg, id = id, inv = other, who = u32(other) == 0xC0000002 and "Lucia" or "Jason"} end
    end
  end
  return map
end
-- Were these made in one go: the same last 8 digits, and counters close together (it counts milliseconds; a purchase's two
-- copies were 64 to 427 apart). A partner who already has a version of a gun, such as a unique one, gets no copy (seen with
-- the KVGA-12): then each buys one, minutes apart, and those are two guns.
function Twin.together(a, b)
  return a:sub(25) == b:sub(25) and math.abs(tonumber(a:sub(17, 24), 16) - tonumber(b:sub(17, 24), 16)) <= 3000
end
function Twin.list() return Twin.all[play or ""] or {} end
function Twin.remember(v)
  Twin.all[play] = Twin.list()
  Twin.all[play][key(v.hash)] = {sold = v.id, copy = v.twin.id, paid = v.twin.paid}
  vh.store.set("twins", Twin.all)
end
-- One gun: bought in one go, or one of them is the copy of a gun that was sold and then bought again.
function Twin.ofOne(hash, a, b)
  local pair = Twin.list()[key(hash)]
  return Twin.together(a, b) or pair ~= nil and (pair.copy == a or pair.copy == b)
end
-- With the gun bought again before the partner was played, he or she keeps the copy. Its mods were paid for with the first
-- sale, so they don't count again, unless a save from before that sale was loaded.
function Twin.markPaid(inv, hash, id, parts)
  local pair, ids = Twin.list()[key(hash)], {}
  if pair and pair.copy == id and stillThere(inv, key(hash), {pair.sold}) == false then
    for _, old in ipairs(pair.paid or {}) do ids[old] = true end
  end
  local all = {}
  for _, p in ipairs(parts) do
    p.paid = ids[p.id]
    if p.bought then all[#all + 1] = p.id end
  end
  return all
end
-- Has this copy to go: its twin was sold, and the partner has none now. One that's back is an older save's, or a new one.
function Twin.due(theirs, hash, id)
  local pair = Twin.list()[key(hash)]
  return theirs ~= nil and pair ~= nil and pair.copy == id and theirs[hash] == nil
end

-- Tells the plugin which sold guns to hide, once a second.
local nextHide, hiding, hideAgain, nextPlay = 0, "", 0, 0
local function keepHidden(now)
  if now < nextHide then return end
  nextHide = now + 1000
  local me = player()
  local inv = me and inventoryOf(me)
  if not inv then return end
  if now >= nextPlay then nextPlay = now + 10000 usePlay(inv) end
  if not next(sold) and hiding == "" then return end
  local list = {}
  for hash, ids in pairs(sold) do
    local here = stillThere(inv, hash, ids)
    if here == nil then return end
    if not here and not (Twin.again or {})[hash] then list[#list + 1] = hash end
  end
  table.sort(list)
  local text = table.concat(list, " ")
  if text == hiding and now < hideAgain then return end
  if text ~= hiding then trace("hiding from the loadout: " .. (text == "" and "nothing" or text)) end
  hiding, hideAgain = text, now + 30000       -- again now and then, in case the plugin was reloaded
  vh.emit("sell_guns:hide", {id = 1, hashes = text})
end
vh.on("sell_guns:hiding", function(_, v)
  if type(v) == "table" then
    if not Twin.hooked then nextPlay = 0 end
    Twin.hooked = tonumber(v.hooks) == 3
    traceChange("plugin hides", tostring(v.guns) .. " guns, " .. tostring(v.hooks) .. " of 3 hooks on")
  end
end)

-- Which version of an entry the game has equipped (the one it hands out), or nil when that isn't clear. The record has it
-- at 0x28: 1 on one version of each entry, and it moved from the regular K17 to the San4San when that was taken out (seen
-- Dec 2026). The game's own two "is equipped" checks don't help: one says yes to every version, the other always no.
local function equippedVersion(inv, g, versions)
  local found, n = nil, 0
  for _, v in ipairs(versions) do
    local o = item(inv, v.guid)
    if o and o.equipped then found, n = v, n + 1 end
  end
  if n ~= 1 then found = nil end
  traceChange("equipped in " .. g.id, found and found.name or "not clear (" .. n .. ")")
  return found
end

-- Has the game equip another version of an entry, so the one it has equipped can be sold. True once its record says so.
local function switchTo(inv, g, versions, other)
  local slot = item(inv, other.guid)
  for _, last in ipairs{0, slot and slot.slot or 0} do     -- what the last argument means isn't certain: a reason or the slot
    local called, r = call("INVENTORY::_INVENTORY_EQUIP_ITEM_WITH_GUID", inv, other.guid, true, last)
    trace(string.format("switch to %s, 0x%08X: %s, result %s", other.name, last, tostring(called), tostring(r)))
    for i = 1, 10 do
      pause(100)
      local now = equippedVersion(inv, g, versions)
      if now and now.id == other.id then trace("switched after " .. i * 100 .. " ms") return true end
    end
  end
  return false
end
-- The version to switch to when V is sold: the regular one if there is one, never a copy of a sold gun.
local function otherThan(v, versions)
  local best
  for _, o in ipairs(versions) do
    if o.id ~= v.id and not o.back and (not best or best.unique and not o.unique) then best = o end
  end
  return best
end

-- The gun he has in use: in hand, or the last one he had there. The wheel glows pink on that one.
local lastHeld = nil
local function activeGun(me)
  local held = u32(value("WEAPON::_GET_PED_CURRENT_HELD_WEAPON", me)) or 0
  traceChange("in use", string.format("held 0x%08X, last in hand 0x%08X", held, lastHeld or 0))
  if held ~= 0 and held ~= 0x5595784F then return held end
  return lastHeld
end

local function listForSale(me)
  local inv = inventoryOf(me)
  if inv then usePlay(inv) end
  local guns, why = readGuns(inv)
  if not guns then log("inventory can't be read: " .. tostring(why)) return nil, why end
  local theirs = Twin.theirs(inv)
  traceChange("partner's guns", theirs and "can be read" or "can't be read")
  local rows = {}
  for _, g in ipairs(guns) do
    local info = Guns[g.hash]
    local name = info and (itemName(g.hash) or info.name) or string.format("0x%08X", g.hash)
    -- A picked up gun moves to this slot when it goes in the trunk, and back when it's taken out (seen Dec 2026 with a
    -- launcher). Guns of the player's own stay in their slot wherever they are.
    local trunk = g.slot == SLOT_TRUNK
    local picked = trunk or g.slot == SLOT_PICKED_UP
    local versions, no
    if g.slot ~= SLOT_OWNED and not picked then no = string.format("not counted as yours (slot 0x%08X)", g.slot)
    elseif refused[g.id] then no = "the game refused to remove it earlier"
    else versions, no = appraise(inv, g, info, picked) end
    local stored = trunk or not yes("WEAPON::HAS_PED_GOT_WEAPON", me, g.hash, 0, false)
    trace(string.format("gun %s hash 0x%08X slot 0x%08X x%d id %s %s%s%s", name, g.hash, g.slot, g.count, g.id,
      trunk and "in the trunk" or stored and "stored" or "carried", picked and " picked up" or "", versions and "" or ": " .. no))
    local held = activeGun(me)
    -- One gun for sale. only: it shares its entry with others that stay. list: what goes with it (copies that pay nothing).
    local function row(list, one, only, equipped)
      local new = {id = only and one.id or g.id, guid = only and one.guid or g.guid, hash = only and one.hash or g.hash, picture = g.hash, model = buildOf(g.hash, one),
                   kind = itemText(g.hash, {0x6226C767}), maker = name,       -- what the store calls such a gun: "MILITARY PISTOL"
                   items = {g.hash, one.guid and one.hash or nil, parts = one.guid and (one.parts or partsOf(inv, one.guid)) or {}},
                   entry = g, only = only, all = versions, name = one.name, count = g.count, pay = 0, lines = {}, mods = 0, guns = list,
                   twin = one.twin, picked = picked, stored = stored, trunk = trunk, type = info.kind, place = info.place}
      for _, v in ipairs(list) do
        new.pay, new.mods, new.unique = new.pay + v.pay, new.mods + v.mods, new.unique or v.unique and not v.back
        for _, l in ipairs(v.lines) do new.lines[#new.lines + 1] = l end
      end
      new.equipped = not stored and (not only or one == equipped)
      new.active = new.equipped and held == g.hash
      if new.pay > 0 then rows[#rows + 1] = new end
    end
    for _, v in ipairs(versions or {}) do
      local twin = theirs and not picked and not v.unique and v.guid and v.id:sub(25) ~= play and theirs[v.hash]
      if twin and Twin.ofOne(v.hash, v.id, twin.id) then
        v.twin = twin
        local parts = partsOf(twin.inv, twin.guid)
        twin.paid = Twin.markPaid(inv, v.hash, twin.id, parts)
        for _, b in ipairs(modsOf(parts)) do
          local percent = rate("rate")
          local pay = math.floor(b.sum * percent / 100)
          v.pay = v.pay + pay
          v.lines[#v.lines + 1] = {what = twin.who .. "'s " .. b.name, detail = percent .. "% of ", base = b.sum, pay = pay, mod = true}
        end
      end
      local shown = {}
      for _, l in ipairs(v.lines) do shown[#shown + 1] = l.what .. " $" .. l.pay end
      if v.unique and wasSold(inv, v.hash) and not Twin.boughtAgain(v.hash, v.id) or not v.unique and not picked and Twin.due(theirs, v.hash, v.id) then v.pay, v.lines, v.back = 0, {}, true end
      trace("    " .. (v.back and "SOLD BEFORE, not paid again: " or "") .. v.name .. (v.unique and " UNIQUE" or "") .. " id " .. v.id .. (v.twin and ", " .. v.twin.who .. "'s " .. v.twin.id or "") .. ": $" .. v.pay .. " = " .. table.concat(shown, " + "))
    end
    if versions then
      local real = {}
      for _, v in ipairs(versions) do if not v.back then real[#real + 1] = v end end
      if #real == 1 or picked then row(versions, real[1] or versions[1], false)
      else     -- one gun out of several; when it's the one the game has equipped, another is equipped first
        local equipped = equippedVersion(inv, g, versions)
        for _, v in ipairs(real) do row({v}, v, true, equipped) end
      end
    end
  end
  table.sort(rows, function(a, b)
    if a.equipped ~= b.equipped then return a.equipped end
    if a.picked ~= b.picked then return b.picked end
    if a.pay ~= b.pay then return a.pay > b.pay end
    if a.name ~= b.name then return a.name < b.name end
    return a.id < b.id
  end)
  log(string.format("%d guns read, %d for sale, regular %d%%, picked up %d%%, unique %d%%", #guns, #rows,
    rate("rate"), rate("pickup_rate"), rate("unique_rate")))
  return rows
end

-- ---- money, through SellGunsPay.asi -------------------------------------------------------------------------------

local nextId = math.random(1000000, 900000000)
local answers = {}

local function answered(event, v)
  if type(v) ~= "table" or not answers[v.id] then return end
  trace("plugin: " .. tostring(event) .. " ok=" .. tostring(v.ok) .. " account=" .. tostring(v.account) .. " landed=" ..
    tostring(v.landed) .. " cash=" .. tostring(v.cash) .. " buckme=" .. tostring(v.buckme))
  answers[v.id] = v
end
vh.on("sell_guns:balance_is", answered)
vh.on("sell_guns:paid", answered)

-- Only inside vh.after. The plugin's answer, or nil when none came in time.
local function ask(event, data, seconds)
  nextId = nextId + 1
  local id = nextId
  data.id, answers[id] = id, "waiting"
  vh.emit(event, data)
  for _ = 1, seconds * 20 do
    pause(50)
    if answers[id] ~= "waiting" then break end
  end
  local v = answers[id]
  answers[id] = nil
  if v == "waiting" then log("no answer from SellGunsPay.asi to " .. event) return nil end
  return v
end
local function balances() return ask("sell_guns:balance", {}, 3) end
local function total(b) return math.max(0, tonumber(b.cash) or 0) + math.max(0, tonumber(b.buckme) or 0) end

local function owed() return math.floor(tonumber(vh.store.get("owed", 0)) or 0) end
local function setOwed(n) vh.store.set("owed", n) log("owed to the player: $" .. n) end

-- Pays: "paid", "unseen" (the game took the payment but the balance hasn't moved) or "failed", and the plugin's answer.
local function pay(amount, before)
  local v = ask("sell_guns:pay", {amount = math.floor(amount)}, 12)
  if v then return not v.ok and "failed" or v.landed and "paid" or "unseen", v end
  local now = balances()     -- no answer: look at the money itself, so nothing is paid twice
  if now and before and total(now) - total(before) >= amount then return "paid", now end
  return "failed", now
end
local function accountName(v) return v and v.account == "buckme" and "BuckMe" or v and v.account == "cash" and "cash" or "your account" end

local function money(n)
  local s = tostring(math.floor(n or 0)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return "$" .. (s:gsub("^,", ""))
end

-- ---- selling ------------------------------------------------------------------------------------------------------

-- Takes one away, wherever it is. True only when the game no longer has it, or has one fewer of a stack.
local function remove(me, inv, row)
  local start = item(inv, row.guid)
  if not start or start.hash ~= row.hash then return false, "it was already gone" end
  local called, r = call("WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID", me, row.guid, REASON_SOLD)
  trace("remove call: " .. tostring(called) .. ", result " .. tostring(r))
  if not called then return false, "the remove call failed" end
  for i = 1, 20 do
    pause(150)
    local o, bad = item(inv, row.guid)
    if bad then return false, "the inventory stopped answering" end
    if not o or o.hash ~= row.hash then trace("gone after " .. i * 150 .. " ms") return true end
    if o.count < start.count then trace("one fewer after " .. i * 150 .. " ms") return true end
  end
  return false, "the game kept it"
end

-- The ids of the guns an entry holds now, as a set, and how many; an empty set when the entry is gone, nil when the
-- inventory doesn't answer.
local function versionsNow(inv, g)
  local o, bad = item(inv, g.guid)
  if bad then return nil end
  local set, n = {}, 0
  if not o or o.hash ~= g.hash then return set, 0 end
  for i = 0, 29 do
    local vg = child(inv, g.guid, i)
    if not vg then break end
    set[guidText(vg)], n = true, n + 1
  end
  return set, n
end

-- What's in the player's hand, by hash.
local UNARMED = 0x5595784F
local function inHand(me)
  local out = vh.buffer(16)
  call("WEAPON::GET_CURRENT_PED_WEAPON", me, out, 0, false)
  return out:u32(0)
end
-- Empties the hand when it holds this gun: selling the very gun in hand is what left it holding nothing in 0.5.0.
local function putAway(me, hash)
  if inHand(me) ~= hash then return true end
  call("WEAPON::SET_CURRENT_PED_WEAPON", me, UNARMED, true, 0, false, false, 0)
  for i = 1, 30 do
    pause(100)
    if inHand(me) ~= hash then trace("out of the hand after " .. i * 100 .. " ms") pause(150) return true end
  end
  return false
end
-- For the log: which version the gun on his body is, against what the inventory says.
local function onBody(me, versions, when)
  local seen = {}
  for at = 0, 12 do
    local object = value("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", me, at)
    for _, v in ipairs(object and versions or {}) do
      if yes("version_on_object", object, v.hash) then seen[#seen + 1] = at .. ": " .. v.name end
    end
  end
  trace("on the body " .. when .. ": " .. (#seen > 0 and table.concat(seen, ", ") or "none seen") .. string.format(", in hand 0x%08X", inHand(me)))
end

-- The store locker's own two calls, each with the entry's id (traced Dec 2026): one puts a gun he's carrying in storage,
-- the other takes it out. Both give the number of a transaction, or 0 when the game refuses.
local function locker(me, g, inv, out)
  local id = vh.buffer(32)
  for at = 0, 12, 4 do id:set_u32(at, g.guid:u32(at)) end
  local what = out and "taken out" or "stored"
  local called, r = call(out and "take_gun" or "store_gun", inv, id)
  trace((out and "take out: " or "to storage: ") .. tostring(called) .. ", result " .. tostring(r))
  if not called or r == 0 then return false end
  for i = 1, 30 do
    pause(100)
    if yes("WEAPON::HAS_PED_GOT_WEAPON", me, g.hash, 0, false) == out then
      trace(what .. " after " .. i * 100 .. " ms")
      pause(100)
      return true
    end
  end
  trace("not " .. what .. " after 3 s")
  return false
end

-- Takes one gun out of an entry that holds several. Everything is checked again first. Goes by what's really gone
-- afterwards: gives the list of guns the player no longer has (empty when the game kept them all), or nil and why.
local function removeStored(me, inv, row)
  local g = row.entry
  local equipped = equippedVersion(inv, g, row.all)
  if not equipped then return nil, "can't tell which one is equipped" end
  if equipped.id == row.id then
    local other = otherThan(row.guns[1], row.all)
    if not other or not switchTo(inv, g, row.all, other) then return nil, "it's equipped, so switch to another one first" end
    equipped = other
  end
  local before, count = versionsNow(inv, g)
  if not before then return nil, "the inventory stopped answering" end
  if not before[row.id] then return nil, "it was already gone" end
  local called, r = call("WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID", me, row.guid, REASON_SOLD)
  trace("remove one of " .. count .. ": " .. tostring(called) .. ", result " .. tostring(r) .. ", equipped is " .. equipped.name)
  for i = 1, 20 do
    pause(150)
    local now, n = versionsNow(inv, g)
    if now and n ~= count then trace(count .. " guns became " .. n .. " after " .. i * 150 .. " ms") break end
  end
  pause(200)          -- let the game finish, then look once more
  local now
  for _ = 1, 10 do
    now = versionsNow(inv, g)
    if now then break end
    pause(150)
  end
  if not now then return nil, "the inventory stopped answering" end
  local gone, list = {}, {}
  for _, v in ipairs(row.all) do
    if before[v.id] and not now[v.id] then gone[#gone + 1], list[#list + 1] = v, v.name end
  end
  log("asked for " .. row.name .. ", gone: " .. (#list > 0 and table.concat(list, ", ") or "nothing"))
  if #gone == 0 then return nil, "the game kept it" end
  return gone
end

-- The same for a gun that may be on him: that goes in storage first, and what's left of it comes back out afterwards.
local function removeOne(me, inv, row)
  local g = row.entry
  if not yes("WEAPON::HAS_PED_GOT_WEAPON", me, g.hash, 0, false) then return removeStored(me, inv, row) end
  if not equippedVersion(inv, g, row.all) then return nil, "can't tell which one is equipped" end
  onBody(me, row.all, "before")
  if not putAway(me, g.hash) then return nil, "it wouldn't leave your hand, so put it in the locker first" end
  if not locker(me, g, inv, false) then return nil, "it wouldn't go in storage, so put it in the locker first" end
  onBody(me, row.all, "in storage")
  local gone, why = removeStored(me, inv, row)
  local left, n = versionsNow(inv, g)
  if left and n > 0 then locker(me, g, inv, true) end
  onBody(me, row.all, "at the end")
  return gone, why
end

-- The open menu: {clerk, lists, tab, cat, level, at, top, confirm, money, note}. Level 1 is the store's list of categories,
-- level 2 the guns of one of them.
local ui = nil
local busy = false
-- The store menu's own sounds, played by SellGunsPay.asi: enter, exit, nav, up, down, tab, select, back, purchase.
local SOUNDS = tonumber(vh.config.get("sell", "sounds", 1)) ~= 0
local function sound(name)
  if SOUNDS then vh.emit("sell_guns:sound", {id = 1, hashes = name}) end
end
local TILES = 3        -- guns side by side

-- The gun in 3D, in front of the store's own dark background: SellGunsPay.asi does it (GunView.h) while it's told, again
-- and again, that the menu is up. Without its yes the background is black and the guns are flat pictures.
local MODELS_ON = tonumber(vh.config.get("sell", "models", 1)) ~= 0
local view = {on = false, nextWord = 0, asked = nil, count = 0, failed = {}, prompts = {}}
do      -- its own block: Lua allows 200 names at a time
-- Where the store's own camera stands in each shop: right in front of its lamp for guns, so ours are lit like the store's.
-- {x, y, z, turned}. The first is Griffin Range; the others are learned when the store's own menu is opened there.
local SPOTS = {{-2323.4290, 1247.4938, 6.8784, 0.8030}}
local learned = vh.store.get("spots", {})
function view.spotNear(p)
  local best, near = nil, 10
  for _, list in ipairs{SPOTS, learned} do
    for _, s in ipairs(list) do
      local d = p and distance(p, {x = s[1], y = s[2], z = s[3]}) or math.huge
      if d < near then best, near = s, d end
    end
    if best then return best end
  end
end
vh.on("sell_guns:spot_is", function(_, v)
  local n = {}
  for w in tostring(type(v) == "table" and v.spot or ""):gmatch("%S+") do n[#n + 1] = tonumber(w) end
  local here = position(player())
  if #n ~= 4 or not here or distance(here, {x = n[1], y = n[2], z = n[3]}) > 10 then return end
  for i = #learned, 1, -1 do if distance({x = learned[i][1], y = learned[i][2], z = learned[i][3]}, {x = n[1], y = n[2], z = n[3]}) < 10 then table.remove(learned, i) end end
  learned[#learned + 1] = n
  vh.store.set("spots", learned)
  trace("the store's camera in this shop: " .. v.spot)
end)
end
local function viewWord(now)
  local x = ui.level == 1 and 1500 or 1225        -- where the gun's middle goes: beside the list, or between tiles and prices
  if MODELS_ON and not view.no and (now >= view.nextWord or x ~= view.x) then
    view.nextWord, view.x = now + 500, x
    if not view.spot then
      local s = view.spotNear(position(player()))
      view.spot = s and string.format("%.4f %.4f %.4f %.4f", s[1], s[2], s[3], s[4]) or "none"
    end
    vh.emit("sell_guns:view", {id = 1, x = x, hashes = view.spot})
  end
end
local function viewEnd()
  if MODELS_ON then vh.emit("sell_guns:view", {id = 0}) end
  view.on, view.no, view.nextWord, view.asked, view.spot = false, false, 0, nil, nil
end
vh.on("sell_guns:view_is", function(_, v)
  view.on = ui ~= nil and type(v) == "table" and v.on == true
  view.no = type(v) == "table" and v.on == false       -- it can't: not asked again until the menu is opened anew
  view.asked = nil
end)
vh.on("sell_guns:model_is", function(_, v)
  if type(v) ~= "table" or tonumber(v.id) ~= view.count or not view.asked then return end
  if v.ok ~= true then view.failed[view.asked] = true log("no 3D model for " .. view.asked .. ", so a flat picture") end
end)
local ZOOM = {{19, 19, 19}, {34, 40, 40, 40, 40, 40, 40}, {26, 24}}        -- by tab and category, lower is nearer; under 20: nearer than the store has it, as he likes his handguns
-- Has row R shown in 3D (nil: nothing). False when it can't be.
local function show3D(r)
  if not view.on then return false end
  local model = r and r.model
  if model and view.failed[model] then model = nil end
  local want = model or ""
  if want ~= view.asked then
    view.asked, view.count = want, view.count + 1
    view.shows = model ~= nil
    if model then trace("3D: " .. r.name .. ": " .. want) end
    vh.emit("sell_guns:model", {id = view.count, zoom = r and ZOOM[r.place[1]][r.place[2]] or 28, hashes = want})
  end
  return model ~= nil
end

local function rowsOf(tab, cat) return ui.lists[tab] and ui.lists[tab][cat] or {} end
local function rowsNow() return rowsOf(ui.tab, ui.cat) end
-- The nearest category with guns, going up or down from FROM; nil when there's none that way.
local function nextCat(from, step)
  local cat = from + step
  while cat >= 1 and cat <= #TABS[ui.tab] do
    if #rowsOf(ui.tab, cat) > 0 then return cat end
    cat = cat + step
  end
end
local function clamp()
  local n = #rowsNow()
  ui.at = math.max(1, math.min(ui.at, n))
  -- the row stays where it is until the chosen gun would leave it, as in the store
  ui.top = math.max(ui.at - TILES + 1, math.min(ui.top, ui.at))
  ui.top = math.max(1, math.min(ui.top, n - TILES + 1))
end
-- Moves of the row and of the white outline: from standing still to fast to standing still again.
local SLIDE_MS = 110
local function eased(since, now)
  local p = since and math.max(0, math.min(1, (now - since) / SLIDE_MS)) or 1
  return p * p * (3 - 2 * p)
end
-- Where the row is now: the number of the gun at its left, in between two while it slides.
local function rowAt(now) return ui.slideFrom and ui.slideFrom + (ui.top - ui.slideFrom) * eased(ui.slideAt, now) or ui.top end
local function step(by, now)
  local was, from = ui.at, rowAt(now)
  local top = ui.top
  ui.at = ui.at + by
  clamp()
  if ui.at ~= was then ui.was, ui.movedAt = was, now sound("nav") end
  if ui.top ~= top then ui.slideFrom, ui.slideAt = from, now end
end
local function stand() ui.slideFrom, ui.slideAt, ui.was, ui.movedAt = nil, nil, nil, nil end
local function openTab(tab)
  ui.tab, ui.level, ui.cat, ui.at = tab, 1, 0, 1
  ui.cat = nextCat(0, 1) or 0
end
-- Sorts the guns into the store's categories. FIRST: the menu has just opened.
local function arrange(rows, first)
  ui.lists = {}
  for t in ipairs(TABS) do ui.lists[t] = {} for c in ipairs(TABS[t]) do ui.lists[t][c] = {} end end
  for _, r in ipairs(rows) do table.insert(ui.lists[r.place[1]][r.place[2]], r) end
  if first then
    openTab(1)
    for t in ipairs(TABS) do if ui.cat == 0 then openTab(t) end end
    if ui.cat == 0 then openTab(1) end
  elseif #rowsNow() == 0 then       -- the last one of its kind was sold: back to the categories
    ui.level, ui.at = 1, 1
    ui.cat = nextCat(ui.cat, 1) or nextCat(ui.cat, -1) or 0
  end
  stand()
  clamp()
end

local letGo = false     -- after closing: keep the keys from the game until they are up
local function close(why)
  if ui then ui = nil letGo = true viewEnd() sound("exit") log("menu closed: " .. why) end
end

-- Runs f where waiting is allowed, one at a time. A mistake in f is logged and the mod goes on.
local function run(what, f)
  if busy then return end
  busy = true
  vh.after(0, function()
    local ok, err = pcall(f)
    busy = false
    if not ok then
      log("ERROR in " .. what .. ": " .. tostring(err))
      writeSteps()
      close("error")
      say("Sell guns hit an error. It's in mod.log.")
    end
  end)
end

local function openMenu(clerk)
  run("opening", function()
    log("opening, clerk " .. modelText(clerk.model) .. " (" .. clerk.why .. ")")
    local me = player()
    if yes("mission_inventory") then say("You can't sell guns during this mission.") return end
    ui = {clerk = clerk.ped, lists = {}, tab = 1, cat = 0, level = 1, at = 1, top = 1, note = "Looking at your guns..."}
    sound("enter")
    local b = balances()
    if not ui then return end
    if not b then
      close("payment plugin silent")
      say("SellGunsPay.asi isn't answering, so nothing can be paid. Is it in your mods folder?", 10)
      return
    end
    local due, note = owed(), nil
    if due > 0 then
      setOwed(0)             -- cleared first: better to log a debt than to pay it twice
      local how, v = pay(due, b)
      if how == "failed" then setOwed(due) else note = "Paid the " .. money(due) .. " you were still owed." end
      b = v or b
    end
    local rows, why = listForSale(me)
    if not ui then return end
    ui.money = b
    ui.note = not rows and "Can't read your guns: " .. tostring(why) or note
    arrange(rows or {}, true)
  end)
end

local function sell(row)
  run("selling", function()
    local me = player()
    local inv = inventoryOf(me)
    log("SALE " .. (row.unique and "UNIQUE " or "") .. (row.stored and "stored " or "carried ") .. (row.picked and "picked up " or "") ..
      row.name .. " id " .. row.id .. " for $" .. row.pay)
    ui.note = "Selling..."
    local note, gone, why
    local before = balances()
    if yes("mission_inventory") then note = "Not during this mission."
    elseif not before then note = "The payment plugin isn't answering. Nothing sold."
    else
      local due, what = row.pay, row.name
      if row.only then
        gone, why = removeOne(me, inv, row)
        local list = {}
        due = 0
        for _, v in ipairs(gone or {}) do due, list[#list + 1] = due + v.pay, v.name end
        if #list > 0 then what = table.concat(list, " and ") end
      else
        gone, why = remove(me, inv, row)
        if gone then gone = row.guns else refused[row.id] = true end
      end
      for _, v in ipairs(gone or {}) do 
        if v.back then      -- a copy: already remembered
        elseif v.unique then rememberSold(v)
        elseif v.twin then Twin.remember(v) end
      end
      if not gone then note = "Not sold: " .. tostring(why) .. "."
      else
        local how, v = pay(due, before)
        if ui and v then ui.money = v end
        if how ~= "failed" then sound("purchase") end
        if how == "paid" then note = "Sold " .. what .. ". " .. money(due) .. " paid into " .. accountName(v) .. "."
        elseif how == "unseen" then note = "Sold. The game took the payment, but your " .. accountName(v) .. " balance hasn't moved yet."
        else
          setOwed(owed() + due)
          note = "Sold, but not paid yet. You'll get " .. money(due) .. " next time."
        end
      end
    end
    log(note)
    if not note:find("^Sold .* paid into") then writeSteps() end
    steps = {}
    if not ui then say(note) return end
    local rows = listForSale(me) or {}
    if not ui then say(note) return end
    ui.confirm, ui.note = nil, note
    arrange(rows)
  end)
end

function view.anyMods(r)
  for _, l in ipairs(r.lines) do if l.mod then return true end end
  return false
end
-- The other one's copies of sold guns, taken away with the calls a sale uses: at once when the partner is near, even out of
-- the hands (tried in the game, Dec 30, 2026: he drew another), or else when that character is played. A bought gun's
-- copy is known by its id, noted at the sale. A unique one's counts only when it was made together with the sold gun. And only when both inventories can be read, are of the same playthrough, and
-- neither has the sold gun itself any more. Anything else stays where it is.
view.cleared = {}         -- what the game wouldn't take: once a session is enough
function view.copies(inv, ours)      -- in this inventory. ours: of the one who's played
  local mine, theirs = readGuns(inv), Twin.theirs(inv)
  if not theirs or playOf(mine) ~= play then return {} end
  local rows = {}
  for _, g in ipairs(mine) do
    if g.slot == SLOT_OWNED then
      local all, back = {}, {}
      for i = 0, 29 do
        local vg = child(inv, g.guid, i)
        if not vg then break end
        local o = item(inv, vg)
        if o then
          local v = {guid = vg, id = guidText(vg), hash = o.hash, name = nameOf(o.hash) or key(o.hash)}
          if Twin.due(theirs, o.hash, v.id) then v.name = itemName(g.hash) or v.name end
          all[#all + 1] = v
          if not view.cleared[(ours and "own " or "partner ") .. v.id] and Twin.due(theirs, o.hash, v.id) then
            v.back = true
            back[#back + 1] = v
          elseif Twin.ofSold(o.hash, v.id)
            and not view.cleared[(ours and "own " or "partner ") .. v.id] and wasSold(inv, o.hash) and isUnique(inv, vg, o.hash, 1) then
            v.back = true
            back[#back + 1] = v
          end
        end
      end
      if #back > 0 and #back == #all then rows[#rows + 1] = {id = g.id, guid = g.guid, hash = g.hash, name = back[1].name, entry = g, all = all, guns = back}
      elseif #back > 0 then rows[#rows + 1] = {id = back[1].id, guid = back[1].guid, hash = back[1].hash, name = back[1].name, entry = g, all = all, guns = {back[1]}, only = true} end
    end
  end
  table.sort(rows, function(a, b) if a.only ~= b.only then return not a.only end return a.id < b.id end)
  return rows
end
function view.clearFrom(ped, inv, ours)       -- how many went
  local n, me = 0, player()
  local whose = ours and "own" or "partner's"
  for _ = 1, 60 do
    local row = view.copies(inv, ours)[1]
    local s = vh.game_state()
    if not row or player() ~= me or not (s and s.free) or yes("ENTITY::IS_ENTITY_DEAD", ped) then break end
    if not ours and view.waits(ped, row) then break end
    local gone, why
    if not row.only then
      if ours and not putAway(ped, row.hash) then why = "it wouldn't leave the hand"
      else gone, why = remove(ped, inv, row) end
    else gone, why = removeOne(ped, inv, row) end
    for _, v in ipairs(row.guns) do
      log(whose .. " copy of a sold gun, " .. v.name .. " id " .. v.id .. ": " .. (gone and "gone" or "stays, " .. tostring(why)))
      if gone then n = n + 1 else view.cleared[(ours and "own " or "partner ") .. v.id] = true end
    end
  end
  return n
end
-- One gun out of several goes by way of the locker, and what's left of it comes back out. Not in the middle of a fight.
function view.waits(ped, row)
  return row.only and yes("WEAPON::HAS_PED_GOT_WEAPON", ped, row.entry.hash, 0, false) and yes("PED::IS_PED_IN_COMBAT", ped, nil)
end
-- The partner, when near enough to be real, on foot, and with the inventory that belongs to the other character.
function view.partnersCopies(me, inv)
  local pos, other = position(me), partnersInventory(inv)
  local ok, all = pcall(vh.nearby, "ped", pos or {x = 0, y = 0, z = 0}, 30)
  for _, p in ipairs(pos and other and ok and all or {}) do
    local named, name = pcall(vh.model_name, modelOf(p))
    if p ~= me and named and type(name) == "string" and name:find("^player_story") and not yes("PED::IS_PED_A_PLAYER", p) then
      if yes("ENTITY::IS_ENTITY_DEAD", p) or yes("PED::IS_PED_IN_ANY_VEHICLE", p, false, false, false) or inventoryOf(p) ~= other then return end
      local row = view.copies(other)[1]
      if row and not view.waits(p, row) then return p, other end
      return
    end
  end
end
function view.clearCopies(now, state)
  if not (next(sold) or next(Twin.list())) or not (state and state.free) then return end
  if now < (view.nextClear or 0) then return end
  view.nextClear = now + 5000
  local me = player()
  local inv = me and inventoryOf(me)
  if not inv or yes("mission_inventory") then return end
  if #view.copies(inv, true) > 0 then
    run("clearing", function()
      local n = view.clearFrom(me, inv, true)
      if n > 0 then say(n == 1 and "A gun your partner sold is gone from your guns too." or n .. " guns your partner sold are gone from your guns too.") end
    end)
    return
  end
  local he, his = view.partnersCopies(me, inv)
  if he then run("clearing", function() view.clearFrom(he, his, false) end) end
end

-- ---- drawing, after the store's own menu --------------------------------------------------------------------------
-- Places are in pixels of a 2560x1440 screen, from the left or the right edge, and scaled to the real one.

local KEY = tostring(vh.config.get("sell", "key", "K")):upper()
if not pcall(vh.key_down, KEY) then log("unknown key " .. KEY .. " in config.ini, using K") KEY = "K" end

local WHITE, SOFT, GREY, DARK, PINK = 0xFFFFFFFF, 0xE6E6E6FF, 0x9A9AA2FF, 0x16161CFF, 0xFF7AB8FF
local NARROW, PLAIN = 2, 0          -- Bahnschrift bold narrow is close to the store's headings
local unit = 1 / 2560               -- the width of one such pixel

local function setScale()
  local w, h = vh.screen()
  unit = w and h and w > 0 and h / w / 1440 or 1 / 2560
end
local function L(p) return p * unit end
local function R(p) return 1 - (2560 - p) * unit end
local function Y(p) return p / 1440 end

local function heightOf(text, size, font)
  local ok, h = pcall(vh.text_height, text, size, font)
  return ok and type(h) == "number" and h > 0 and h or size * 1.25
end
-- The store's own two fonts, from the player's game files (ViceHook's atlas of the game's fonts). Which of them they are
-- shows in the distances between the same letters in screenshots of the store at 2560x1440: text between them, pixels,
-- height of its capitals there. The font whose advances give all of those is the one; that also gives its size and spacing.
do
local CAP = 0.714                       -- capitals, for each unit of a label's size (as in the Windows font used until then)
local SEEN = {[NARROW] = {{"KLOSE ", 109, 33.5}, {"STOL", 105, 44.8}, {"SERVICE PI", 128, 24.2}, {"ERVIC", 69, 24.2}, {"ICE P", 61, 24.2},
  {"NDLI", 55, 24.2}, {"AM", 34, 24.2}, {"ACCUR", 80, 24.2}, {"CURA", 65, 24.2}, {"SIDEARM", 140, 33.6},
    {"ACKSON FIRE", 209, 33.6}, {"SON FIREARM", 213, 33.6}, {"REA", 61, 33.6}, {"MO & EQUIP", 140, 24.2}, {"EQUIPM", 90, 24.2}, {"SIDEARM", 103, 24.2}},
  [PLAIN] = {{"ubmachine G", 217, 23.6}, {"ne Gu", 97, 23.6}, {"evolv", 82, 23.6}, {"vol", 46, 23.6}, {"stol", 60, 23.6}, {"ealabl", 95, 23.6}, {"lab", 48, 23.6},
    {"e s", 47, 23.6}, {"mi-auto", 124, 23.6}, {"toma", 86, 23.6}, {"ndgu", 83, 23.6}, {"utomatic handg", 259, 23.6}, {"semi-automatic handgun", 404, 23.6}}}
local KNOWN = {[NARROW] = "gta_art_deco_condensed_bold", [PLAIN] = "gta_art_deco_regular"}    -- in build 1.0.2.1; it may be further off
local faceAt, sought, styles = 0, nil, {}
view.faces = {}
local function advances(font, em)
  local known = {}
  return function(char)
    if known[char] == nil then
      local ok, p = pcall(vh.game_atlas_glyph, font, char)
      known[char] = ok and type(p) == "table" and p.advance and p.advance / em or false
    end
    return known[char]
  end
end
local function total(advance, text)     -- in ems, and how many letters; nil when it lacks one
  local sum, n = 0, 0
  if not utf8.len(text) then return nil end
  for _, code in utf8.codes(text) do
    local a = advance(utf8.char(code))
    if not a then return nil end
    sum, n = sum + a, n + 1
  end
  return sum, n
end
-- Distance = em * advances * height of the capitals + n * spacing: least squares. The spacing is as many pixels at any size.
local function measure(advance, seen)
  local xx, xn, nn, xd, nd, rows = 0, 0, 0, 0, 0, {}
  for i, m in ipairs(seen) do
    local x, n = total(advance, m[1])
    if not x then return nil end
    local d = m[2]
    x = x * m[3]
    rows[i] = {x, n, d}
    xx, xn, nn, xd, nd = xx + x * x, xn + x * n, nn + n * n, xd + x * d, nd + n * d
  end
  local det = xx * nn - xn * xn
  if math.abs(det) < 1e-9 then return nil end
  local em, space, off = (xd * nn - nd * xn) / det, (nd * xx - xd * xn) / det, 0
  for _, q in ipairs(rows) do off = off + (em * q[1] + space * q[2] - q[3]) ^ 2 end
  return em, space, math.sqrt(off / #rows)
end
function view.findFace(now)
  if view.facesDone or now < faceAt then return end
  faceAt = now + 1000
  local function give(why) view.facesDone = true log("the store's fonts: " .. tostring(why) .. ", so Windows fonts it is") end
  if not (vh.game_atlas and vh.game_atlas_sdf and vh.game_atlas_glyph and vh.text_style and vh.draw.game_text) then return give("this ViceHook has none") end
  if not sought then
    local ok, atlas, why = pcall(vh.game_atlas)
    if not ok then return give(atlas) end
    if not atlas then if why ~= "making" then give(why) end return end
    sought = {}
    for font, seen in pairs(SEEN) do
      for _, f in ipairs(atlas.fonts or {}) do
        local advance = advances(f.name, atlas.em)
        local em, space, off = measure(advance, seen)
        trace(string.format("%s, game font %s: ascent %.3f, %s", font == NARROW and "heads" or "text", f.name, f.ascent / atlas.em,
          em and string.format("em %.3f, spacing %.2f px, off by %.2f px", em, space, off) or "lacks letters"))
        -- capitals are 0.57 to 0.91 of an em in any font
        -- of two with the same spacing (one has other signs for a gamepad's buttons) the plain one, with the shorter name
        local isKnown = f.name == KNOWN[font]
        local rank = em and (isKnown and -1 or off + #f.name / 1000)
        if em and off < (isKnown and 2.5 or 1.2) and em > 1.1 and em < 1.75 and math.abs(space) < 4 and (not sought[font] or rank < sought[font].rank) then
          sought[font] = {name = f.name, em = em, space = space, off = off, rank = rank, ascent = f.ascent / atlas.em, advance = advance}
        end
      end
      if not sought[font] then log("the store's font for " .. (font == NARROW and "heads" or "text") .. ": none of the game's fits, so a Windows font it is") end
    end
  end
  local left = false
  for font, face in pairs(sought) do
    if not view.faces[font] then
      local ok, made, why = pcall(vh.game_atlas_sdf, face.name)
      if ok and made then
        view.faces[font] = face
        log(string.format("the store's font for %s is %s: em %.3f, spacing %.2f px, off by %.2f px", font == NARROW and "heads" or "text", face.name, face.em, face.space, face.off))
      elseif ok and why == "making" then left = true
      else log("game font " .. face.name .. ": " .. tostring(ok and why or made)) end
    end
  end
  view.facesDone = not left
end
-- How wide, as a part of the window; SIZE is a label's
function view.faceWidth(text, size, font)
  local f = view.faces[font]
  if not f then return nil end
  local sum, n = total(f.advance, text)
  return sum and (sum * f.em * size * CAP * 1440 + math.max(0, n - 1) * f.space) * unit
end
-- EDGE: how many pixels of outline, in EDGECOLOR. Gives how wide it is, or nil when this font can't do it.
function view.faceDraw(font, text, x, cy, size, color, align, edge, edgeColor)
  local wide = view.faceWidth(text, size / 1440, font)
  if not wide then return nil end
  local f, cap = view.faces[font], size * CAP
  local key = font .. " " .. size .. " " .. color .. " " .. (edge or 0) .. " " .. (edgeColor or 0)
  local style = styles[key]
  if style == nil then
    style = vh.text_style{size = cap * f.em / 1440, color = color, tracking = f.space / (cap * f.em), kerning = false, fit = "line",
      outline = (edge or 0) / 1440, outline_color = edgeColor or 0x000000FF} or false
    styles[key] = style
  end
  if not style then return nil end
  if align == 1 then x = x - wide / 2 elseif align == 2 then x = x - wide end
  vh.draw.game_text(f.name, text, x, (cy + 0.5 + cap / 2 - f.ascent * cap * f.em) / 1440, 0, 0, style)
  return wide
end
end

local function widthOf(text, size, font) return view.faceWidth(text, size, font or PLAIN) or vh.text_width(text, size, font) end
-- Text with its middle at the height cy (in pixels). align: 0 left, 1 middle, 2 right
local function label(text, x, cy, size, color, align, font, edge, edgeColor)
  if view.faceDraw(font or PLAIN, text, x, cy, size, color, align or 0, edge, edgeColor) then return end
  size = Y(size)
  vh.draw.text(text, x, Y(cy) - heightOf(text, size, font or PLAIN) / 2, size, color, align or 0, font or PLAIN)
end

-- Whole pixels of the real screen, so that nothing is smeared over two of them.
local function screenNow()
  local w, h = vh.screen()
  if not w or not h or w <= 0 or h <= 0 then return 2560, 1440 end
  return w, h
end
local function round(v) return math.floor(v + 0.5) end

local EDGE = {{2, 1}, {2, -1}, {-2, 1}, {-2, -1}, {1, 2}, {1, -2}, {-1, 2}, {-1, -2}}
-- White capitals with the game's black edge, their end at x and their middle at the height cy. Gives where they start.
local PROMPT, SPREAD = 34, 1.5      -- Bahnschrift: the size with capitals as high as the game's, and pixels between letters
local function prompt(text, x, cy)
  local wide = view.faceDraw(NARROW, text, x, cy, PROMPT, 0xF9F9F9FF, 2, 1.7)
  if wide then return x - wide end
  local W, H = screenNow()
  local s = H / 1440
  local edge = math.max(1, s)
  local size = PROMPT / 1440
  local key = text .. H .. " " .. W .. " " .. tostring(NARROW)
  local kept = view.prompts[key]
  local letters, total, tall = kept and kept[1] or {}, kept and kept[2] or 0, kept and kept[3] or heightOf(text, size, NARROW)
  local py = round((cy - 1) * s - tall * H / 2)
  for i = 1, kept and 0 or #text do
    letters[i] = {c = text:sub(i, i), at = total}
    -- up to and with the next letter, less that one: so a space counts, and so does kerning
    local upTo = i < #text and widthOf(text:sub(i, i + 1), size, NARROW) - widthOf(text:sub(i + 1, i + 1), size, NARROW) or widthOf(text:sub(i, i), size, NARROW)
    total = total + upTo * W + (i < #text and SPREAD * s or 0)
  end
  if not kept then view.prompts[key] = {letters, total, tall} end
  local start = x * W - total
  local function pass(color, dx, dy)
    for _, l in ipairs(letters) do
      if l.c ~= " " then vh.draw.text(l.c, (round(start + l.at) + dx) / W, (py + dy) / H, size, color, 0, NARROW) end
    end
  end
  for _, d in ipairs(EDGE) do pass(0x000000FF, round(d[1] * edge), round(d[2] * edge)) end
  pass(0xF9F9F9FF, 0, 0)
  return x - total / W
end

-- "SELL" at the counter stands right above the game's own prompts, so it's drawn in their letters: outlines taken from
-- screenshots at 2560x1440 (Dec 28, 2026), in pixels from the letter's left and the capitals' top. ViceHook can draw the
-- game's font too, but from pictures, which come out smeared. AT: where each letter starts, then where the word ends.
local SHAPES = {
  S = {
    letter = {6.93, 24.53, 3.99, 24.32, 2.88, 23.84, 1.47, 22.98, 0.25, 21.08, 0.00, 18.34, 0.07, 17.06, 4.90, 16.75, 4.87, 17.85, 5.20, 20.29, 7.48, 20.68, 8.41, 19.00, 8.37, 16.57, 7.73, 15.51, 6.10, 14.49, 2.80, 12.77, 1.20, 11.20, 0.51, 8.84, 0.34, 5.89, 0.63, 3.61, 1.30, 1.74, 3.46, 0.11, 4.65, -0.13, 6.71, -0.40, 9.52, -0.04, 11.51, 1.22, 12.74, 3.11, 13.17, 7.50, 12.97, 7.00, 11.57, 7.24, 8.47, 7.48, 7.76, 3.85, 5.55, 3.81, 5.24, 6.23, 5.56, 8.28, 10.35, 10.87, 11.35, 11.45, 12.46, 12.91, 13.07, 14.56, 13.17, 17.32, 13.36, 17.23, 12.94, 21.12, 11.80, 22.91, 9.46, 24.25},
    edge = {1.81, 14.74, -0.59, 14.96, -1.07, 15.18, -1.48, 15.50, -1.81, 15.92, -2.03, 16.41, -2.19, 18.54, -1.83, 21.79, -1.60, 22.27, -0.06, 24.56, 1.74, 25.72, 3.12, 26.34, 3.83, 26.52, 7.17, 26.72, 10.15, 26.34, 12.90, 24.82, 13.33, 24.50, 13.66, 24.08, 15.01, 21.85, 15.55, 17.47, 15.54, 16.90, 15.33, 16.27, 15.27, 14.48, 15.13, 13.78, 14.52, 12.14, 14.21, 11.58, 13.10, 10.12, 12.47, 9.56, 12.86, 9.67, 13.43, 9.68, 13.98, 9.54, 14.48, 9.27, 14.89, 8.88, 15.18, 8.39, 15.35, 7.85, 15.36, 7.28, 14.93, 2.90, 14.82, 2.39, 14.59, 1.91, 13.06, -0.34, 10.69, -1.90, 9.79, -2.22, 6.98, -2.58, 4.37, -2.31, 3.02, -2.04, 2.13, -1.64, -0.03, -0.01, -0.47, 0.44, -0.77, 0.99, -1.56, 3.34, -1.84, 5.62, -1.60, 9.46, -0.68, 12.33, 1.25, 14.34},
  },
  E = {
    letter = {0.00, 0.00, 11.70, 0.00, 11.70, 4.60, 5.05, 4.60, 5.05, 8.52, 11.38, 8.52, 11.38, 13.14, 5.05, 13.14, 5.05, 19.74, 11.70, 19.74, 11.70, 24.28, 0.00, 24.28},
    edge = {0.00, -2.20, -0.57, -2.13, -1.10, -1.91, -1.56, -1.56, -1.91, -1.10, -2.13, -0.57, -2.20, 0.00, -2.20, 24.28, -2.13, 24.85, -1.91, 25.38, -1.56, 25.84, -1.10, 26.19, -0.57, 26.41, 0.00, 26.48, 11.70, 26.48, 12.27, 26.41, 12.80, 26.19, 13.26, 25.84, 13.61, 25.38, 13.83, 24.85, 13.90, 24.28, 13.90, 19.74, 13.83, 19.17, 13.61, 18.64, 13.26, 18.18, 12.80, 17.83, 12.27, 17.61, 11.70, 17.54, 7.25, 17.54, 7.25, 15.34, 11.38, 15.34, 11.95, 15.27, 12.48, 15.05, 12.94, 14.70, 13.29, 14.24, 13.51, 13.71, 13.58, 13.14, 13.58, 8.52, 13.51, 7.95, 13.29, 7.42, 12.94, 6.96, 12.50, 6.63, 12.80, 6.51, 13.26, 6.16, 13.61, 5.70, 13.83, 5.17, 13.90, 4.60, 13.90, 0.00, 13.83, -0.57, 13.61, -1.10, 13.26, -1.56, 12.80, -1.91, 12.27, -2.13, 11.70, -2.20},
  },
  L = {
    letter = {0.00, 0.00, 5.05, 0.00, 5.05, 19.74, 10.60, 19.74, 10.60, 24.28, 0.00, 24.28},
    edge = {0.00, -2.20, -0.57, -2.13, -1.10, -1.91, -1.56, -1.56, -1.91, -1.10, -2.13, -0.57, -2.20, 0.00, -2.20, 24.28, -2.13, 24.85, -1.91, 25.38, -1.56, 25.84, -1.10, 26.19, -0.57, 26.41, 0.00, 26.48, 10.60, 26.48, 11.17, 26.41, 11.70, 26.19, 12.16, 25.84, 12.51, 25.38, 12.73, 24.85, 12.80, 24.28, 12.80, 19.74, 12.73, 19.17, 12.51, 18.64, 12.16, 18.18, 11.70, 17.83, 11.17, 17.61, 10.60, 17.54, 7.25, 17.54, 7.25, 0.00, 7.18, -0.57, 6.96, -1.10, 6.61, -1.56, 6.15, -1.91, 5.62, -2.13, 5.05, -2.20},
  },
}
local WORD, AT, WORD_WIDTH = {"S", "E", "L", "L"}, {0, 16.0, 31.2, 44.3}, 54.9
local function faded(color, fade) return color & 0xFFFFFF00 | round((color & 255) * fade) end
local function drawSell(x, cy, fade)
  local W, H = screenNow()
  local s = H / 1440
  local left, top = x * W - WORD_WIDTH * s, (cy - 12) * s
  local function pass(part, color)
    for i, name in ipairs(WORD) do
      local points = {}
      for j, v in ipairs(SHAPES[name][part]) do
        points[j] = j % 2 == 1 and (left + (AT[i] + v) * s) / W or (top + v * s) / H
      end
      vh.draw.poly(points, faded(color, fade))
    end
  end
  pass("edge", 0x000000FF)
  pass("letter", 0xF9F9F9FF)
end

local okBold, BOLD = pcall(vh.font, "Segoe UI", 700)
BOLD = okBold and BOLD or 0
-- A key like the game draws, with its right edge at x. Gives the x of its left edge.
view.capSizes = {}                      -- a word fills 25 of the key's 37 pixels, a letter is as high as it gets
local function keyCap(name, right, cy, fade, big)
  local W, H = screenNow()
  local s = H / 1440
  local side, white = round((big and 40 or 37) * s), faded(big and 0xFFFFFFFF or 0xF9F9F9FF, fade or 1)
  local x, y = round(right * W) - side, round(cy * s - side / 2)
  vh.draw.gradient(x / W, y / H, side / W, side / H, white, white, false, 6 / 1440)
  if not view.capSizes[name] then
    local w = #name > 1 and vh.text_width(name, 40 / 1440, BOLD) / unit or 0
    view.capSizes[name] = w > 0 and math.min(27.5, 40 * 25 / w) or nil
  end
  local size = (big and 30 or #name == 1 and 27.5 or view.capSizes[name] or 10.5) * s
  -- the middle of Segoe UI's capitals is 0.729 of the size below the top of its line
  vh.draw.text(name, (x + side / 2) / W, round(y + side / 2 - 0.729 * size) / H, size / H, faded(0x000000FF, fade or 1), 1, BOLD)
  return x / W
end
-- "SELL [Space]", with the key's right edge at x. Gives the x where the next one to the left ends.
local function action(text, key, right, cy)
  return prompt(text, keyCap(key, right, cy) - L(17), cy) - L(26)
end

local pictures = require("pictures")
local loaded, askAt = {}, 0
local shapes = {}                -- picture: its width for each height
local cleaned = {}               -- hash: when it was asked for, or false once SellGunsPay.asi has answered or didn't
vh.on("sell_guns:picture_is", function(_, v)
  local hash = type(v) == "table" and math.tointeger(tonumber(v.id))
  if not hash or cleaned[hash] == nil then return end
  cleaned[hash] = false
  local id, w, h = math.tointeger(tonumber(v.texture)), tonumber(v.w) or 0, tonumber(v.h) or 0
  trace(string.format("picture for 0x%08X: %s, %dx%d", hash, tostring(id), w, h))
  if id and id >= 0 and w > 0 and h > 0 then loaded[hash], shapes[id] = id, w / h end
end)
-- The store's picture of a gun: from SellGunsPay.asi, without the pink rim, or else as the game has it.
local function pictureOf(hash, now)
  local p = loaded[hash]
  if p ~= nil then return p or nil end
  if not pictures[hash] then loaded[hash] = false return nil end
  if now < askAt then return nil end
  if cleaned[hash] == nil then
    askAt = now + 30
    cleaned[hash] = now
    vh.emit("sell_guns:picture", {id = hash, hashes = pictures[hash]})
    return nil
  elseif cleaned[hash] and now - cleaned[hash] < 2000 then return nil end
  askAt = now + 100
  local ok, id, why = pcall(vh.texture, "game-picture:#" .. pictures[hash])
  if ok and id then loaded[hash] = id return id end
  if not ok or why ~= "pending" then loaded[hash] = false trace("no picture for " .. string.format("0x%08X", hash) .. ": " .. tostring(why or id)) end
  return nil
end

local drawMenu
do      -- its own block: Lua allows 200 names at a time
-- A picture with its middle at cx, cy (screen, pixels), as big as fits in w by h pixels.
local function drawPicture(hash, cx, cy, w, h, now)
  local p = pictureOf(hash, now)
  if not p then return end
  local shape = shapes[p] or 2
  local wide = math.min(w, h * shape)
  vh.draw.image(p, cx - L(wide / 2), Y(cy - wide / shape / 2), L(wide), Y(wide / shape))
end

local function whereIs(r)
  if r.equipped then return "Equipped" .. (r.picked and ", picked up" or "") end
  if r.trunk then return "In your trunk, picked up" end
  return r.stored and "Owned, in storage" or "Owned"
end

-- The text, cut off with dots where it gets wider than ROOM.
local function fit(text, size, room, font)
  if widthOf(text, Y(size), font) <= room then return text end
  while #text > 1 and widthOf(text .. "...", Y(size), font) > room do text = text:sub(1, -2) end
  return text .. "..."
end

-- The store's DAMAGE, ACCURACY, HANDLING and RANGE. Every item has a list of effects, each {id, which stat, how much}: the
-- gun's own are 0 to 100, its mods' a few up or down, and the store shows their sum divided by 10 (from recordings of its
-- menu, build 1.0.2.1; checked against four guns with and without mods). Reads only.
do
local STATS = {{"DAMAGE", 0x274FD2E4}, {"ACCURACY", 0x923A16FE}, {"HANDLING", 0x0E0EA75B}, {"RANGE", 0x1D7F9A9E}}
local effects = {}
local function effectsOf(hash)
  local known = effects[hash]
  if known then return known end
  known = {}
  effects[hash] = known
  pcall(function()
    local out = vh.buffer(64)
    if not yes("ITEMDATABASE::_ITEMDATABASE_FILLOUT_ITEM_EFFECT_IDS", hash, out, 0) then return end
    local at = out:i64(0)               -- a list of the game's: its kind, how many, 24 more bytes, then the ids
    local n = readAs(at + 8, "<I4", 4) or 0
    if n < 1 or n > 32 then return end
    local ids = vh.mem_read(at + 40, n * 4)
    for i = 0, ids and #ids // 4 - 1 or -1 do
      local info = vh.buffer(128)
      if yes("ITEMDATABASE::ITEMDATABASE_FILLOUT_ITEM_EFFECT_ID_INFO", (string.unpack("<I4", ids, i * 4 + 1)), info, 0) then
        local which = info:u32(4)
        known[which] = (known[which] or 0) + info:i32(8)
      end
    end
  end)
  return known
end
-- {{name, now, without mods}, ...}, or false when the game has none for it (knives, grenades)
function view.statsOf(r)
  if r.stats == nil then
    r.stats = {}
    for i, s in ipairs(STATS) do
      local own = effectsOf(r.items[1])[s[2]]
      if not own then r.stats = false break end
      local sum = own
      if r.items[2] and r.items[2] ~= r.items[1] then sum = sum + (effectsOf(r.items[2])[s[2]] or 0) end
      for _, p in ipairs(r.items.parts) do sum = sum + (effectsOf(p.hash)[s[2]] or 0) end
      r.stats[i] = {s[1], math.max(0, math.min(100, sum)) / 10, math.max(0, math.min(100, own)) / 10}
    end
    if r.stats then
      local t = {}
      for i, s in ipairs(r.stats) do t[i] = string.format("%s %.1f (%.1f)", s[1], s[2], s[3]) end
      trace("stats of " .. r.name .. ": " .. table.concat(t, ", "))
    end
  end
  return r.stats
end
-- The card's head and foot get lighter to the right; the maker's logo lies behind the head, cut off by it. The logos are
-- in the game's own files: SellGunsPay.asi finds the first of the names that's there.
local TWO = {hawk = true, deever = true, vom = true, zhang = true, fortune = true, mason = true}
local logos = {}
function view.band(left, y, right, h) vh.draw.gradient(left, Y(y), right - left, Y(h), 0x16161FFF, 0x21212DFF, true) end
function view.head(r, left, top, right, now)
  view.band(left, top, right, 96)
  local id = logos[r.maker]
  if id == nil then
    id = false
    local w = {}
    for part in r.maker:lower():gmatch("%w+") do w[#w + 1] = part end
    if r.place[1] ~= 3 and w[1] then
      local a, b, names = w[1], w[2], nil
      if TWO[a] and b then names = {a .. "_" .. b, a .. b, a .. "_and_" .. b, a .. "and" .. b, a .. "_n_" .. b, a .. "n" .. b, a, a:sub(1, 1) .. b:sub(1, 1)}
      else names = {a} end
      for i, n in ipairs(names) do names[i] = "wpn_make_" .. n end
      id = vh.joaat(names[1])
      pictures[id] = table.concat(names, " ")
    end
    logos[r.maker] = id
  end
  local p = id and pictureOf(id, now)
  if p then
    local w, h = 192 * math.min(1, shapes[p] or 1), 192 / math.max(1, shapes[p] or 1)
    vh.draw.clip(left, Y(top), right - left, Y(96))
    vh.draw.image(p, R(2412) - L(w / 2), Y(top + 48 - h / 2), L(w), Y(h), 0.12)
    vh.draw.clip()
  end
  label(fit(r.name:upper(), 34, right - left - L(34), NARROW), left + L(17), top + 29, 34, 0xF9F9F9FF, 0, NARROW)
  label((r.kind or r.type):upper(), left + L(17), top + 67, 34, 0xABABABFF, 0, NARROW)
end
-- As the store's own card, in the same place and colours (measured in screenshots of it)
function view.drawStats(r, now)
  local left, right, x0, x1 = R(1960), R(2517), R(1977), R(2499)
  local TEXT = 0xE6E6E6FF
  view.head(r, left, 814, right, now)
  vh.draw.rect(left, Y(910), right - left, Y(344), 0x1B1B1BFF)
  view.band(left, 1254, right, 68)
  for i, s in ipairs(r.stats) do
    local y = 950 + (i - 1) * 82
    label(s[1], x0, y, 34, TEXT, 0, NARROW, 1.8, 0x20202CFF)
    vh.draw.rect(R(2452), Y(y - 21), R(2500) - R(2452), Y(43), 0x20202CFF)
    label(string.format("%.1f", s[2]), R(2495), y, 34, TEXT, 2, NARROW)
    vh.draw.rect(x0, Y(y + 22), x1 - x0, Y(13), 0x5C5C5CFF)
    vh.draw.rect(x0, Y(y + 22), (x1 - x0) * s[2] / 10, Y(13), 0xF9F9F9FF)
    if s[2] < 10 then vh.draw.rect(x0 + (x1 - x0) * s[2] / 10, Y(y + 22), L(2), Y(13), 0x0F0F0FFF) end
    local mark = x0 + (x1 - x0) * s[3] / 10             -- without its mods
    vh.draw.rect(mark - L(4), Y(y + 14), L(8), Y(29), 0x000000FF)
    vh.draw.rect(mark - L(2), Y(y + 16), L(4), Y(25), 0xF9F9F9FF)
  end
  local mods = r.mods > 0 and not r.picked and not r.unique
  label(mods and "MODS" or "STATUS", x0, 1288, mods and 34 or 28, mods and TEXT or 0xABABABFF, 0, NARROW)
  label(mods and tostring(r.mods) or whereIs(r):upper(), R(2495), 1288, mods and 34 or 28, TEXT, 2, NARROW)
end
function view.dots(top)                 -- which of the two pages, and the key, above the card
  keyCap("C", R(2516), top - 32, nil, true)
  for i = 1, 2 do
    local on, points = (i == 2) == (view.page == "stats"), {}
    for k = 0, 23 do
      local a, d = math.pi * k / 12, on and 9 or 6.5
      points[#points + 1] = R(2418 + (i - 1) * 28) + L(d * math.cos(a))
      points[#points + 1] = Y(top - 30 + d * math.sin(a))
    end
    vh.draw.poly(points, on and 0xE6E6E6FF or 0xABABABFF)
  end
end
end

-- On the right: what the price is made of. Mods get small lines, smaller still when there are many.
local function drawCard(r, now)
  local stats = view.statsOf(r)
  if stats and view.page == "stats" then view.drawStats(r, now) view.dots(814) return end
  local big, mods = {}, {}
  for _, l in ipairs(r.lines) do table.insert(l.mod and mods or big, l) end
  local only = r.unique and #big == 1 and #mods == 0 and table.remove(big)      -- a unique one: its rate goes under YOU GET
  local left, right, bottom = R(1900), R(2517), 1322
  local head, total, gun, title, last = 96, 78, 66, #mods > 0 and 44 or 0, 56
  local small = #mods > 0 and math.min(40, (bottom - (stats and 210 or 180) - head - total - gun * #big - title - last) / #mods) or 0
  local top = bottom - head - total - gun * #big - title - small * #mods - last
  if stats then view.dots(top) end
  local x0, x1 = left + L(17), right - L(17)
  local function rule(y) vh.draw.rect(x0, Y(y), x1 - x0, Y(2), 0x3A3A40FF) end
  vh.draw.rect(left, Y(top + head), right - left, Y(bottom - top - head - last), 0x1B1B1BFF)
  view.band(left, bottom - last, right, last)
  view.head(r, left, top, right, now)
  local y = top + head
  label("YOU GET", x0, y + total / 2 - (only and 11 or 0), 36, SOFT, 0, NARROW)
  if only then label(only.detail:upper() .. money(only.base), x0, y + total / 2 + 20, 22, GREY, 0, NARROW) end
  label(money(r.pay) .. (r.count > 1 and " EACH" or ""), x1, y + total / 2, 42, WHITE, 2, NARROW)
  y = y + total
  for _, l in ipairs(big) do
    rule(y)
    label(fit(l.what:upper(), 31, (x1 - x0) * 0.7, NARROW), x0, y + gun / 2 - 12, 31, SOFT, 0, NARROW)
    label(l.detail:upper() .. money(l.base), x0, y + gun / 2 + 17, 22, GREY, 0, NARROW)
    label(money(l.pay), x1, y + gun / 2, 34, WHITE, 2, NARROW)
    y = y + gun
  end
  if #mods > 0 then
    rule(y)
    label("MODS", x0, y + title / 2 + 2, 26, GREY, 0, NARROW)
    label(mods[1].detail:upper() .. "SHOP PRICE", x1, y + title / 2 + 2, 22, GREY, 2, NARROW)
    y = y + title
    local size = math.min(25, small * 0.72)
    for _, l in ipairs(mods) do
      label(fit(l.what, size, (x1 - x0) * 0.76, 0), x0, y + small / 2, size, SOFT)
      label(money(l.pay), x1, y + small / 2, size + 2, WHITE, 2, NARROW)
      y = y + small
    end
  end
  label("STATUS", x0, bottom - last / 2, 28, GREY, 0, NARROW)
  label(whereIs(r):upper(), x1, bottom - last / 2, 28, SOFT, 2, NARROW)
end

-- The weapon wheel's glow at the top (UP) or bottom edge of a box, in pixels: a wide low dome, brightest in the middle of
-- the edge. Colours and fall-off from a screenshot of the wheel.
local PINK_GLOW, OWNED_GLOW, UNIQUE_GLOW = 0xF073A000, 0x2FDFC400, 0xEBC15C00
local glow
do
local GLOW_RINGS, GLOW_POINTS = 30, 20
local arcs, glowAlpha = {}, {}
do
  local before = 0
  for k = 0, GLOW_POINTS do arcs[k] = {-math.cos(math.pi * k / GLOW_POINTS) * 0.6, math.sin(math.pi * k / GLOW_POINTS) * 0.27} end
  for i = 1, GLOW_RINGS do
    local reach = 0.8 * i / GLOW_RINGS
    glowAlpha[i] = round((1 - (1 - reach) / (1 - before)) * 255)      -- on top of the rings under it, so that they add up to REACH
    before = reach
  end
end
local glowsDone, glowsKept = {}, 0      -- the shapes, kept: they only change while the row slides
function glow(x, y, w, h, up, color)
  local key = string.format("%.2f %.2f %.1f %.1f %s %.9f", x, y, w, h, up and 1 or 0, unit)
  local rings = glowsDone[key]
  if not rings then
    if glowsKept >= 60 then glowsDone, glowsKept = {}, 0 end
    rings = {}
    local cx, edge, tall = x + w / 2, up and y or y + h, up and h or -h
    for i = 1, GLOW_RINGS do
      local part = 1 - (i - 1) / GLOW_RINGS
      local wide, high, points, n = w * part * unit, tall * part / 1440, {}, 0
      local left, line = cx * unit, edge / 1440
      for k = 0, GLOW_POINTS do
        local a = arcs[k]
        points[n + 1], points[n + 2] = left + a[1] * wide, line + a[2] * high
        n = n + 2
      end
      rings[i] = points
    end
    glowsDone[key], glowsKept = rings, glowsKept + 1
  end
  for i = 1, GLOW_RINGS do vh.draw.poly(rings[i], color | glowAlpha[i]) end
end
end

local function check(cx, cy)      -- the store's round tick
  local function disc(radius, color)
    local points = {}
    for k = 0, 27 do
      points[#points + 1] = cx + L(radius * math.cos(math.pi * k / 14))
      points[#points + 1] = Y(cy + radius * math.sin(math.pi * k / 14))
    end
    vh.draw.poly(points, color)
  end
  disc(22, 0x000000FF)
  disc(19.5, 0xF9F9F9FF)
  local p = {-10.5, -0.5, -7.5, -3.5, -3, 1, 7.5, -9.5, 10.5, -6.5, -3, 7}
  for i = 1, #p, 2 do p[i], p[i + 1] = cx + L(p[i]), Y(cy + p[i + 1]) end
  vh.draw.poly(p, 0x000000FF)
end

-- One gun in the row at the bottom, X pixels from the left.
local function drawTile(r, x, lit, now)          -- lit: how much of the white outline shows, 0 to 1
  local y, w, h = 1151, 306, 147
  vh.draw.rect(L(x), Y(y), L(w), Y(h), 0x868686FF)
  if lit > 0 then vh.draw.rect(L(x - 4), Y(y - 4), L(w + 8), Y(h + 8), 0xF9F9F900 | round(lit * 255)) end
  local inset = lit > 0.5 and 0 or 2
  vh.draw.rect(L(x + inset), Y(y + inset), L(w - 2 * inset), Y(h - 2 * inset), 0x525252FF)
  vh.draw.clip(L(x + inset), Y(y + inset), L(w - 2 * inset), Y(h - 2 * inset))
  if r.active then glow(x, y, w, h, true, PINK_GLOW) end
  if r.unique then glow(x, y, w, h, false, UNIQUE_GLOW) elseif not r.picked then glow(x, y, w, h, false, OWNED_GLOW) end
  drawPicture(r.picture, L(x + w / 2), y + h / 2, w - 10, h - 6, now)
  vh.draw.clip()
  if r.count > 1 then label("x" .. r.count, L(x + 14), y + 22, 28, WHITE, 0, NARROW) end
  if r.equipped then check(L(x + 279), y + 120) end
end

-- The way to the other menu, like the other keys at the bottom, in the middle: there the store's menu has nothing on any of
-- its pages. The key is in the same place in both menus (his choice, Dec 30, 2026: the store's own row can't be read).
function view.other(name) action(name, KEY, L(1425), 1383) end
-- What the mouse does to the gun, until he has done it; again after the game is restarted
view.tips = {{"pan", "Click and drag to move the gun"}, {"reset", "Double-click to reset the view"}}
vh.on("sell_guns:did", function(_, v)
  for i = #view.tips, 1, -1 do if type(v) == "table" and view.tips[i][1] == v.what then table.remove(view.tips, i) end end
end)
function view.drawTips()
  local text = {}
  for i, t in ipairs(view.tips) do text[i] = t[2] end
  if #text > 0 then label(table.concat(text, "    |    "), L(1447), 1318, 24, 0xB4B4B8FF, 1) end
end
local function drawTabs()
  label("SELL GUNS", L(45), 61, 47, 0xF9F9F9FF, 0, NARROW)
  keyCap("Q", L(84), 125, nil, true)
  local x = L(107)
  for i, tab in ipairs(TABS) do
    local w = widthOf(tab.name, Y(34), NARROW) + L(43)
    local slant, on = L(3), i == ui.tab
    local a, b = i > 1 and slant or 0, i < #TABS and slant or 0
    local function shape(d, color)        -- d: pixels in from the edge
      vh.draw.poly({x + a + L(d), Y(102 + d), x + w + b - L(d), Y(102 + d), x + w - b - L(d), Y(149 - d), x - a + L(d), Y(149 - d)}, color)
    end
    shape(0, on and 0xF9F9F9FF or 0x59595FFF)
    if not on then shape(1.5, 0x353540FF) end
    label(tab.name, x + w / 2, 124.5, 34, on and 0x111111FF or 0xF9F9F9FF, 1, NARROW)
    x = x + w + L(8)
  end
  keyCap("E", x + L(54), 125, nil, true)
end

local function drawCategories(now)
  local left, width = L(43), L(650)
  for i, name in ipairs(TABS[ui.tab]) do
    local cy, on, any = 252.5 + (i - 1) * 83.4, i == ui.cat, #rowsOf(ui.tab, i) > 0
    if on then
      -- white, darker to the right from a slanted line on, in strips of 4 pixels. All on whole pixels, or the seams show.
      local top = math.floor(cy - 42)
      for k = 0, 20 do
        local from = round(392 - k * 2.64)
        local to = math.min(692, from + 326)
        local last = round(249 - 158 * (to - from) / 326)
        local color = last << 24 | last << 16 | last + 4 << 8 | 0xFF
        vh.draw.rect(left, Y(top + k * 4), L(from - 43), Y(4), 0xF9F9F9FF)
        vh.draw.gradient(L(from), Y(top + k * 4), L(to - from), Y(4), 0xF9F9F9FF, color, true)
        if to < 692 then vh.draw.rect(L(to), Y(top + k * 4), L(692 - to), Y(4), color) end
      end
      vh.draw.gradient(left, Y(top), width, Y(1), 0xA4A4A4FF, 0x7A7A7EFF, true)
      vh.draw.gradient(left, Y(top + 84), width, Y(1), 0xB4B4B4FF, 0x7A7A7EFF, true)
      vh.draw.rect(L(692), Y(top), L(1), Y(85), 0x828286FF)
    else vh.draw.gradient(left, Y(cy + 41), width, Y(2), 0x55555CFF, 0x55555C00, true) end
    label(name, L(66), cy, 33, on and 0x20202CFF or any and SOFT or 0x57575EFF)
  end
  local rows = rowsNow()
  if not show3D(rows[1]) and rows[1] then drawPicture(rows[1].picture, 0.5, 620, 900, 560, now) end
end

local function drawGuns(now)
  local rows = rowsNow()
  local r = rows[ui.at]
  if not r then return end
  label(TABS[ui.tab].name .. " /", L(45), 62, 47, 0x86868CFF, 0, NARROW)
  label(TABS[ui.tab][ui.cat]:upper(), L(45), 117, 62.7, SOFT, 0, NARROW)
  if not show3D(r) then drawPicture(r.picture, L(1225), 600, 900, 560, now) end
  label(money(r.pay) .. (r.count > 1 and " EACH" or ""), L(45), 1033, 62, 0xF9F9F9FF, 0, NARROW, 1.7)
  label(fit(r.name:upper(), 47, L(780), NARROW), L(45), 1098, 47, 0xF9F9F9FF, 0, NARROW, 1.7)
  label(tostring(#rows), L(992), 1110, 34, GREY, 2)
  label("/", L(941), 1110, 34, GREY, 1)
  label(tostring(ui.at), L(911), 1110, 34, SOFT, 2)
  local first, moved = rowAt(now), eased(ui.movedAt, now)
  vh.draw.clip(L(43), Y(1146), L(954), Y(157))
  for i = math.floor(first), math.ceil(first) + TILES - 1 do
    if rows[i] then drawTile(rows[i], round(47 + (i - first) * 320), i == ui.at and moved or i == ui.was and 1 - moved or 0, now) end
  end
  vh.draw.clip()
  local function arrow(x, way)
    vh.draw.poly({L(x - 4 * way), Y(1217), L(x + 4 * way), Y(1225), L(x - 4 * way), Y(1233), L(x - 1 * way), Y(1225)}, 0xF9F9F9FF)
  end
  if ui.top > 1 then arrow(31, -1) end
  if ui.top + TILES - 1 < #rows then arrow(1008, 1) end
  if #rows > TILES then
    local all = 953
    vh.draw.gradient(L(43 + all * (first - 1) / #rows), Y(1317), L(all * TILES / #rows), Y(8), 0x5A5A60FF, 0x5A5A60FF, false, 4 / 1440)
  end
  drawCard(r, now)
end

-- The left side's shade, and dark patches with soft edges over what the game still shows: compass and minimap.
local function coverHud()
  vh.draw.gradient(0, 0, 0.42, 1, 0x20202EF0, 0x0A0A1000, true)
  local DARK_, CLEAR = 0x0B0B0CFF, 0x0B0B0C00
  local function patch(x0, x1, x, y0, y1, soft)         -- x: turns a pixel into a place; soft edges at the sides and below
    vh.draw.rect(x(x0), Y(y0), x(x1) - x(x0), Y(y1 - y0), DARK_)
    vh.draw.gradient(x(x0 - soft), Y(y0), L(soft), Y(y1 - y0), CLEAR, DARK_, true)
    vh.draw.gradient(x(x1), Y(y0), L(soft), Y(y1 - y0), DARK_, CLEAR, true)
    vh.draw.gradient(x(x0), Y(y1), x(x1) - x(x0), Y(soft), DARK_, CLEAR, false)
    for i = 0, 4 do                     -- the two corners, each strip fainter than the one before
      local c = CLEAR | round(255 * (1 - (i + 0.5) / 5))
      vh.draw.gradient(x(x1 + soft * i / 5), Y(y1), L(soft / 5), Y(soft), c, CLEAR, false)
      vh.draw.gradient(x(x0 - soft * (i + 1) / 5), Y(y1), L(soft / 5), Y(soft), c, CLEAR, false)
    end
  end
  patch(890, 1670, function(p) return 0.5 + (p - 1280) * unit end, 0, 92, 50)
  local strips = 12
  for i = 0, strips do                  -- in the shade's own colours, from the left edge to past the minimap
    local t = (i + 0.5) * 40 / 1075
    local a = 0.94 * (1 - t)
    local function mix(from, to, back) return round((from + (to - from) * t) * a + back * (1 - a)) end
    local c = mix(0x20, 0x0A, 0x0B) << 24 | mix(0x20, 0x0A, 0x0B) << 16 | mix(0x2E, 0x10, 0x0C) << 8
    local last = i == strips
    vh.draw.gradient(L(i * 40), Y(1110), L(last and 60 or 40), Y(60), c, last and c | 0x80 or c | 0xFF, false)
    vh.draw.gradient(L(i * 40), Y(1170), L(last and 60 or 40), Y(270), c | 0xFF, last and c or c | 0xFF, true)
  end
end

function drawMenu(now)
  if view.on then coverHud()            -- the game has darkened the shop
  else
    vh.draw.rect(0, 0, 1, 1, 0x000000FF)
    vh.draw.gradient(0, 0, 0.42, 1, 0x20202EFF, 0x000000FF, true)
  end
  if ui.money and not view.on then            -- with the shop behind the menu the game shows them itself
    local function balance(n, what, cy)
      n = tonumber(n)
      if n and n >= 0 then
        label(what, R(2515), cy, 24, GREY, 2, NARROW)
        prompt(money(n), R(2430), cy)
      end
    end
    balance(ui.money.buckme, "BUCKME", 60)
    balance(ui.money.cash, "CASH", 110)
  end

  local rows = rowsNow()
  local r = ui.level == 2 and rows[ui.at] or nil
  local note = ui.note
  if ui.level == 1 then
    drawTabs()
    drawCategories(now)
    if not note and rows[1] then
      local worth, n = 0, 0
      for _, g in ipairs(rows) do worth, n = worth + g.pay * g.count, n + g.count end
      note = (rows[1].place[1] == 3 and (n == 1 and "1 item" or n .. " items") or n == 1 and "1 gun" or n .. " guns") .. " to sell, worth " .. money(worth) .. "."
    elseif not note and not busy then note = "Nothing here to sell." end
  else
    drawGuns(now)
    vh.draw.gradient(L(43), Y(1336), L(980), Y(2), 0x55555CFF, 0x55555C00, true)
  end
  local at = L(45)
  if ui.confirm then
    local c = ui.confirm
    note = "Are you sure?" .. (c.unique and " It's gone for good, for both of you." or c.twin and " " .. c.twin.who .. "'s copy goes too" .. (view.anyMods(c) and ", and the mods on both." or ".") or c.mods > 0 and not c.picked and " Its mods go with it." or "")
  elseif not note and r then
    note = whereIs(r) .. (r.unique and ". Unique" or "")
    if r.equipped then check(L(64), 1380) at = L(97) end
  end
  if note then label(note, at, 1378, 33, SOFT) end
  if view.on and view.shows then view.drawTips() end
  if busy then return end
  if ui.confirm then
    action("SELL FOR " .. money(ui.confirm.pay), "Space", action("NO", "Ctrl", R(2506), 1383), 1383)
  else
    local left = action(ui.level == 1 and "EXIT" or "BACK", "Ctrl", R(2506), 1383)
    if r then left = action("SELL", "Space", left, 1383) elseif rows[1] then left = action("SELECT", "Space", left, 1383) end
    view.other("SWITCH TO BUYING")
  end
end
end

-- ---- keys ---------------------------------------------------------------------------------------------------------

local near = nil            -- the clerk in front of the player
local nextScan = 0
local shown, lastFrame = 0, 0           -- how much of the prompt shows, 0 to 1
local coming, since = false, nil        -- which way it goes, and when he took or lost focus
-- Milliseconds, tuned by eye against the game's own prompts in slow motion (Dec 28, 2026).
local WAIT_IN, FADE_IN, WAIT_OUT, FADE_OUT = 60, 140, 110, 120
-- Once a frame: waits, then fades in while he's focused; waits, then fades out after he lets go.
local function fadePrompt(now, focused)
  local step = math.min(math.max(now - lastFrame, 0), 100)
  lastFrame = now
  if focused ~= coming then coming, since = focused, now end
  if not since or now - since < (focused and WAIT_IN or WAIT_OUT) then return end
  shown = focused and math.min(1, shown + step / FADE_IN) or math.max(0, shown - step / FADE_OUT)
end
local function hidePrompt() shown, coming, since = 0, false, nil end
local storeMenu = false     -- the store's own menu is up
local sawPlayerCam = false  -- the player's camera was on at a counter at least once

local MENU_KEYS = {"UP", "DOWN", "LEFT", "RIGHT", "W", "A", "S", "D", "Q", "E", "SPACE", "ENTER", "CTRL", "BACK", "ESCAPE", "C", KEY}
local function pressed(...)
  local hit = false
  for _, k in ipairs({...}) do if vh.key_pressed(k) then hit = true end end
  return hit
end
local function block()
  vh.block_input("keyboard")
  vh.block_input("mouse")
  vh.block_input("pad")
end

local function menuFrame(now)
  block()
  viewWord(now)
  local up, down = pressed("UP", "W"), pressed("DOWN", "S")
  local q, e, a, d, left, right = pressed("Q"), pressed("E"), pressed("A"), pressed("D"), pressed("LEFT"), pressed("RIGHT")
  local yesKey, back, leave = pressed("SPACE", "ENTER"), pressed("CTRL", "BACK"), pressed("ESCAPE")
  if not busy then
    if now >= nextScan then
      nextScan = now + SCAN_MS
      local me = player()
      local far = distance(position(me), position(ui.clerk))
      if yes("ENTITY::IS_ENTITY_DEAD", me) or far > CLOSE_DISTANCE then return close(string.format("clerk %.1f m away or player dead", far)) end
    end
    if leave then return close("closed by the player") end        -- all the way out, from anywhere
    if pressed(KEY) then
      local ped = ui.clerk
      close("on to the buy menu")
      return view.turnTo("buy", {ped = ped}, now)
    end
    if back then
      if ui.confirm then ui.confirm = nil sound("back")
      elseif ui.level == 2 then sound("back") ui.level, ui.at, ui.note = 1, 1, nil
      else return close("closed by the player") end
    elseif ui.confirm then
      if yesKey then sell(ui.confirm) end
    elseif ui.level == 1 then           -- Q and E: the tabs, W and S: the categories that have guns
      local prev, next = q or left, e or right
      if yesKey and #rowsNow() > 0 then
        sound("select")
        ui.level, ui.at, ui.top, ui.note = 2, 1, 1, nil
        stand()
        clamp()
      elseif prev ~= next then
        ui.note = nil
        sound("tab")
        openTab((ui.tab - 1 + (next and 1 or -1)) % #TABS + 1)
      elseif up ~= down then
        local was = ui.cat
        ui.cat, ui.note = nextCat(ui.cat, down and 1 or -1) or down and nextCat(0, 1) or up and nextCat(#TABS[ui.tab] + 1, -1) or ui.cat, nil
        if ui.cat ~= was then sound(down and "down" or "up") end
      end
    else                                -- A and D: the guns
      local prev, next, rows = a or left, d or right, rowsNow()
      if yesKey and rows[ui.at] then ui.confirm, ui.note = rows[ui.at], nil sound("select")
      elseif pressed("C") then
        if rows[ui.at] and view.statsOf(rows[ui.at]) then view.page = view.page ~= "stats" and "stats" or nil sound("nav") end
      elseif prev ~= next then
        ui.note = nil
        step(next and 1 or -1, now)
      end
    end
  end
  drawMenu(now)
end

-- From one menu to the other with the same key. The game has no call for "open the store's menu", so it's done as a player
-- does: right mouse button on the clerk, E, and Ctrl to get out (recording of Dec 28, 2026). Behind black, as it takes a second or two.
;(function()      -- its own function: Lua allows 200 names in one
local RIGHT_MOUSE, CTRL, E = 2, 17, 69
local STORE_EFFECT = 0x6F9D18D6         -- the dark, blurred shop behind the store's menu, and behind this one
local turn, coverGone
local function press(key, ms) vh.emit("sell_guns:press", {id = key, amount = ms}) end
function view.storeUp() return yes("effect_playing", STORE_EFFECT) end
function view.turnTo(to, clerk, now)
  log("K: on to the " .. to .. " menu")
  turn, coverGone = {to = to, clerk = clerk, at = now, tries = 0}, nil
end
local function finish(now, problem)
  press(RIGHT_MOUSE, 0)
  press(CTRL, 0)
  if problem then log("K: " .. problem) say("Couldn't switch to the " .. turn.to .. " menu. Try the clerk as usual.")
  else trace("K: there after " .. now - turn.at .. " ms") end
  turn, coverGone = nil, now
end
local function cover(a)
  local c = faded(0x000000FF, a)
  vh.draw.gradient(0, 0, 1, 1, c, c, false)
  -- a ring that turns twice a second, light at its head and darker behind
  local W, H = screenNow()
  local px, cx, cy = H / 1440, W - 118 * H / 1440, H - 118 * H / 1440
  local head, n = vh.ticks() % 500 / 500 * 2 * math.pi, 60
  for i = 0, n - 1 do
    local from, to = head - (i + 1) / n * 2 * math.pi, head - i / n * 2 * math.pi + (i > 0 and 0.02 or 0)        -- a hair over the one before
    local grey = round(0xFA - (0xFA - 0x50) * i / (n - 1))
    local points = {}
    for j, q in ipairs{{from, 44}, {to, 44}, {to, 30.4}, {from, 30.4}} do
      points[2 * j - 1], points[2 * j] = (cx + math.sin(q[1]) * q[2] * px) / W, (cy - math.cos(q[1]) * q[2] * px) / H
    end
    vh.draw.poly(points, faded(grey << 24 | grey << 16 | grey << 8 | 255, a))
  end
end
-- True while it's at it: nothing else to do in this frame.
function view.turning(now)
  if not turn then
    if coverGone then
      local a = 1 - (now - coverGone) / 250
      if a > 0 then cover(a) else coverGone = nil end
    end
    return false
  end
  cover(math.min(1, (now - turn.at) / 120))
  if turn.to == "sell" then
    if turn.opened then
      if ui or now - turn.opened > 1500 then finish(now) end
    elseif view.storeUp() then
      turn.gone = nil
      if now >= (turn.next or turn.at + 130) then
        if turn.tries >= 6 then finish(now, "the buy menu stays open") return true end
        turn.tries, turn.next = turn.tries + 1, now + 1150      -- "EXIT" has a ring around its key: it has to be held
        press(CTRL, 1000)
      end
    else
      if not turn.gone then turn.gone = now press(CTRL, 0) end
      if now - turn.gone >= 350 and not busy then
        turn.opened, view.scripted = now, false
        openMenu(turn.clerk)
      end
    end
    return true
  end
  if turn.asked then
    if view.storeUp() then finish(now)
    elseif now - turn.asked > 2600 then
      if turn.tries >= 2 then finish(now, "the buy menu didn't open") else turn.asked, turn.aim, turn.focus = nil, nil, nil end
    end
  elseif not turn.aim then
    if now - turn.at >= 450 and now >= (turn.again or 0) and not vh.key_down(KEY) then turn.aim, turn.clicks = now, (turn.clicks or 0) + 1 press(RIGHT_MOUSE, 5000) end
  elseif focusedOn(turn.clerk.ped) then
    turn.focus = turn.focus or now
    if now - turn.focus >= 250 then turn.asked, turn.tries = now, turn.tries + 1 press(E, 80) end
  else
    turn.focus = nil
    if now - turn.aim > 900 then
      if turn.clicks >= 4 then return finish(now, "he doesn't focus on the clerk") or true end
      press(RIGHT_MOUSE, 0)     -- let go and click again
      turn.aim, turn.again = nil, now + 200
    end
  end
  return true
end
end)()

-- With the partner close by, the game puts "Jason's weapons & mods" above its own two choices, where "SELL" would be: also with
-- him waiting in the car outside. He measured it on Dec 30, 2026: there at 81 feet from the store's front door, gone at 82, the
-- same at both clerks. That's 25 m, from the door. The door is where the player was when he came in from outside.
view.NEAR, view.doors = 25, {}
function view.watchDoor(now)
  if now < (view.doorNext or 0) then return end
  view.doorNext = now + 100
  local me = player()
  local pos = me and position(me)
  if not pos then view.doorPos = nil return end
  local inside = interiorOf(me)
  if inside ~= 0 and view.doorIn == 0 and view.doorPos and distance(pos, view.doorPos) < 3 and not view.doors[inside] then view.doors[inside] = pos end
  view.doorIn, view.doorPos = inside, pos
end
function view.partnerHere(me, now)
  if now < (view.partnerNext or 0) then return view.partner end
  view.partnerNext = now + 500
  local pos, he = position(me), nil
  local ok, all = pcall(vh.nearby, "ped", pos or {x = 0, y = 0, z = 0}, 400)
  for _, p in ipairs(pos and ok and all or {}) do
    if p ~= me then
      local m = modelOf(p)
      local named, name = pcall(vh.model_name, m)
      if m and named and type(name) == "string" and name:find("^player_story") and not yes("PED::IS_PED_A_PLAYER", p) and not yes("ENTITY::IS_ENTITY_DEAD", p) then he = p break end
    end
  end
  local door = view.doors[interiorOf(me)]                        -- unknown when the game was loaded in the store: then from the player
  view.partnerPed = he
  view.partnerFar = he and distance(door or pos, position(he)) or nil
  view.partner = view.partnerFar ~= nil and view.partnerFar <= view.NEAR + (door and 0 or 5)
  if he then
    local far = distance(pos, position(he))
    traceChange("partner", (far < 15 and "close" or far < 40 and "15 to 40 m away" or far < 100 and "40 to 100 m away" or "over 100 m away")
      .. (interiorOf(he) == interiorOf(me) and ", in the store" or ", outside") .. (yes("PED::IS_PED_IN_ANY_VEHICLE", he, false, false, false) and ", in a car" or "")
      .. (yes("PED::IS_PED_IN_GROUP", he, false) and ", in a group" or ", in no group"))
  else traceChange("partner", "nowhere around") end
  return view.partner
end

-- "The staff here won't provide services right now": the store's own rule, as its scripts ask for it (recorded Dec 30, 2026).
-- No service while one of the two is wanted, in a fight, or looked into by the police (that starts before the first star), or for ten seconds after any of three events, 45 of which a shot
-- sets off. What 37 and 152 are isn't known; the store asks for them the same way.
view.TROUBLE, view.nobody = {37, 45, 152}, nil
function view.refuses(me, now)
  if now < (view.refusesNext or 0) then return view.refused end
  view.refusesNext = now + 200
  local why
  for _, who in ipairs{me, view.partnerPed} do
    if yes("PLAYER::IS_PLAYER_WANTED_LEVEL_GREATER", who, 0) then why = "wanted"
    elseif yes("LAW::IS_LAW_INCIDENT_ACTIVE", who, 0, false) then why = "the police are on to something"
    elseif yes("PED::IS_PED_IN_COMBAT", who, view.nobody) then why = "in a fight" end
    for _, event in ipairs(why and {} or view.TROUBLE) do
      if yes("PED::VI_HAS_PED_RECEIVED_EVENT_RECENTLY", who, event, 10000) then why = "event " .. event .. " in the last 10 s" break end
    end
    if why then break end
  end
  view.refused = why ~= nil
  traceChange("service", why and "none: " .. why or "yes")
  return view.refused
end

vh.on_frame(function()
  local now = vh.ticks()
  setScale()
  view.findFace(now)
  view.watchDoor(now)
  if now >= (view.detailsAt or 0) then view.detailsAt = now + 10000 vh.emit("sell_guns:details", {id = details and 1 or 0}) end
  if (ui or near or view.scripted) and now >= (view.sharpAt or 0) then view.sharpAt = now + 1000 vh.emit("sell_guns:sharp", {id = 1}) end
  local down, hit = vh.key_down(KEY), vh.key_pressed(KEY)
  if ui then
    hidePrompt()
    view.scripted, view.nextLook = false, now + 700
    menuFrame(now)
    view.turning(now)
    return
  end
  if view.turning(now) and not letGo then return hidePrompt() end
  if letGo then
    letGo = false
    for _, k in ipairs(MENU_KEYS) do if vh.key_down(k) then letGo = true end end
    if letGo then return block() end
  end

  local state = vh.game_state()
  -- With the store's menu up the player may not face the clerk any more, so having just been at one is enough.
  -- The game counts that menu as one, so this comes before the ways out below.
  if near then view.clerkAt, view.clerk = now, near end
  if now >= (view.nextLook or 0) then
    view.nextLook = now + 250
    view.scripted = view.clerkAt ~= nil and (view.scripted or now - view.clerkAt < 90000) and view.storeUp()
  end
  local learn = MODELS_ON and view.scripted == true
  if learn ~= view.learning then view.learning = learn vh.emit("sell_guns:learn", {id = learn and 1 or 0}) end
  if view.scripted and not busy and not (state and (state.pause_menu or state.loading or state.dead)) then        -- the store's own menu, with one more key
    near = nil
    hidePrompt()
    vh.block_input(KEY)
    view.other("SWITCH TO SELLING")
    if hit then view.turnTo("sell", view.clerk, now) end
    return
  end
  if not busy and not (state and (state.loading or state.dead)) then keepHidden(now) end     -- the storage screen counts as a menu
  if state and state.loading then nextPlay = 0 end      -- it may be another playthrough
  if not busy then view.clearCopies(now, state) end
  if state and (state.menu or state.phone or state.cutscene or state.dead or state.loading) then
    near = nil
    hidePrompt()
    if hit then log("key ignored, game state " .. tostring(state.reason)) end
    return
  end
  if busy then return hidePrompt() end
  if now >= nextScan then
    nextScan = now + SCAN_MS
    local me = player()
    local hand = me and inHand(me) or 0
    if hand ~= 0 and hand ~= UNARMED then lastHeld = hand end
    near = me and findClerk(me) or nil
    if near then
      local shop, cam = state and state.shop_menu, yes("CAM::IS_GAMEPLAY_CAM_RENDERING")
      sawPlayerCam = sawPlayerCam or cam
      storeMenu = shop == true or sawPlayerCam and not cam
      traceChange("at the counter", "store menu " .. tostring(shop) .. ", player camera " .. tostring(cam) .. ", state " .. tostring(state and state.reason))
    end
  end

  -- held while focused on someone who isn't known as a clerk: from now on he is
  if near or not down then view.heldAt = nil
  else
    view.heldAt = view.heldAt or now
    if view.heldAt > 0 and now - view.heldAt >= 1500 then
      view.heldAt = -1                                  -- once for each time it's held
      local me = player()
      if me and teach(me, true) then nextScan, letGo = now, true return end
    end
  end

  if near and storeMenu then hidePrompt() return end
  local focused = near ~= nil and focusedOn(near.ped)
  local partner = near ~= nil and view.partnerHere(player(), now)
  if focused and view.refuses(player(), now) then focused = false end      -- no "SELL" while the store won't serve him
  fadePrompt(now, focused)
  if shown <= 0 then return end
  if near then view.sellAt = partner and 1084 or 1153 end
  local cy = view.sellAt or 1153                        -- one line above the game's own "Weapons & mods", or the partner's
  drawSell(keyCap(KEY, R(2506), cy, shown) - L(17), cy, shown)
  if near then
    vh.block_input(KEY)
    if hit and focused then openMenu(near) end
  end
end)

-- ---- the page in ViceMenu (Kerosene shows none, and none of it is needed) ------------------------------------------

local page = vh.page("Sell guns")
page:action("The person in front of me is the clerk", function() teach(player()) end)
page:action("Forget the clerks I taught", function()
  taught = {}
  vh.store.set("taught", taught)
  say("Forgotten.")
end)
page:action("Write a report to mod.log", function() report(player()) vh.notify("Written to mod.log") end)

log("==== Sell guns 1.18.3 started, ViceHook " .. vh.version() .. ", key " .. KEY .. " ====")
if owed() > 0 then log("still owed to the player: $" .. owed()) end
