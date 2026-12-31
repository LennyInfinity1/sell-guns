local MOD="../scripts/sell-guns"
local OWN,PICK,GONE,CASE=0x7A78C04D,0x1D2757A5,0x12345678,0x5FF915FB
local W
GREN=0x82ACE2D4
local function b64(n) return string.pack("<i8i8",0x80000000,n) end
local function put(b,o,s) b.bytes=b.bytes:sub(1,o)..s..b.bytes:sub(o+#s+1) end
local DETAILS=(function() local f=io.open(MOD.."/config.ini") local s=f:read("a"):gsub("details = 0","details = 1") f:close() return s end)()
local function setup(o)
  fake.files["config.ini"]=QUIET and DETAILS:gsub("details = 1","details = 0") or DETAILS
  o=o or {}
  W={cash=66,bm=1000,pays=0,log={},guns=o.guns or {
    {id=11,h=0x5875B5DC,slot=OWN,n=1},      -- K17 975
    {id=12,h=0x362C337E,slot=PICK,n=1},     -- ES9 700
    {id=13,h=0x63701876,slot=GONE,n=1},     -- not yours
    {id=14,h=0xA0F6D6A7,slot=OWN,n=1,car=true},  -- not on him
    {id=15,h=0x58A6DAA2,slot=OWN,n=1,uniq=true},
    {id=16,h=0x796A1F2A,slot=OWN,n=1},      -- special
  },hand=nil}
  
  local me=fake.player
  local clerk=o.noclerk and nil or {} 
  local function find(id) for i,g in ipairs(W.guns) do if g.id==id then return g,i end end end
  local function gid(b) return (select(2,string.unpack("<i8i8",b.bytes))) end
  W.find=find
  local n=fake.natives
  n["PED::IS_PED_HUMAN"]=function() return true end
  n["PED::IS_PED_A_PLAYER"]=function(e) return e==me end
  n["PED::IS_PED_FACING_PED"]=function() return true end
  n["PED::IS_PED_IN_ANY_VEHICLE"]=function() return false end
  n["PLAYER::_IS_PLAYER_FREE_FOCUSING"]=function() return W.focus~=false end
  n["PLAYER::GET_PLAYER_INTERACTION_TARGET_ENTITY"]=function(p,out) local t=W.target or W.clerk if not t then return false end out:set_entity(0,t) return true end
  n["INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED"]=function() return 5 end
  fake.natives_by_id[0x3A4F8A203A40DC55]=function(inv,b) put(b,0,b64(1)) end
  n["INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_CHILD"]=function(inv,p,i,out)
    local id=gid(p)
    if id==1 then if i==0 then put(out,0,b64(2)) return true elseif i==1 then put(out,0,b64(3)) return true end
    elseif id==3 then local g=W.guns[i+1] if g then put(out,0,b64(g.id)) return true end end
    return false end
  n["INVENTORY::INVENTORY_GET_INVENTORY_ITEM"]=function(inv,b,out)
    local id=gid(b)
    local h,s,c
    if id==2 then h,s,c=1,2,1 elseif id==3 then h,s,c=1,CASE,1 else local g=find(id) if not g then return false end h,s,c=g.h,g.slot,g.n end
    put(out,16,string.pack("<I4",h)) put(out,36,string.pack("<I4",s)) put(out,48,string.pack("<I4",c)) return true end
  n["ITEMDATABASE::_ITEMDATABASE_DOES_ITEM_HAVE_TAG"]=function(h) for _,g in ipairs(W.guns) do if g.h==h and g.uniq then return true end end return false end
  n["WEAPON::HAS_PED_GOT_WEAPON"]=function(_,h) for _,g in ipairs(W.guns) do if g.h==h then return not g.car end end return false end
  n["WEAPON::VI_GET_CURRENT_PED_WEAPON_GUID"]=function(_,b) if not W.hand then return false end put(b,0,b64(W.hand)) return true end
  n["WEAPON::SET_CURRENT_PED_WEAPON_BY_GUID"]=function(_,b) if not o.dropped then W.hand=gid(b) end end
  n["WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID"]=function(_,b,r)
    W.reason=r if o.kept then return 0 end
    local g,i=find(gid(b)) if g.n>1 then g.n=g.n-1 else table.remove(W.guns,i) end return 1 end
  if o.mission then fake.natives_by_id[0xFDF92E7C584EED5A]=function() return 1 end end
end
local function frames(n) for _=1,n do
  fake.frame(1)
  for _,e in ipairs(fake.emitted) do if not e.done then e.done=true
    local id=tonumber(e.json:match('"id":%s*(%d+)'))
    if W.silent then
    elseif e.name=="sell_guns:balance" then fake.event("sell_guns:balance_is",('{"id":%d,"cash":%d,"buckme":%d}'):format(id,W.cash,W.bm))
    elseif e.name=="sell_guns:picture" then W.asked=(W.asked or 0)+1 if W.clean then fake.event("sell_guns:picture_is",('{"id":%d,"texture":%d,"w":%d,"h":%d}'):format(id,W.clean[1],W.clean[2],W.clean[3])) end
    elseif e.name=="sell_guns:view" then if W.view3d and id==1 and not W.viewUp then W.viewUp=true fake.event("sell_guns:view_is",'{"on":true}') elseif id==0 then W.viewUp=false W.model=nil end
    elseif e.name=="sell_guns:model" then W.model=e.json:match('"hashes":%s*"([^"]*)"') W.models=(W.models or 0)+1 W.zoom=tonumber(e.json:match('"zoom":%s*(%d+)')) if W.model~="" then fake.event("sell_guns:model_is",('{"id":%d,"ok":%s}'):format(id,tostring(not W.nomodel))) end
    elseif e.name=="sell_guns:pay" then W.pays=W.pays+1
      if W.payfail then fake.event("sell_guns:paid",('{"id":%d,"ok":false,"account":"none","landed":false,"cash":%d,"buckme":%d}'):format(id,W.cash,W.bm))
      else W.bm=W.bm+tonumber(e.json:match('"amount":%s*(%d+)'))
        if not W.payquiet then fake.event("sell_guns:paid",('{"id":%d,"ok":true,"account":"buckme","landed":%s,"cash":%d,"buckme":%d}'):format(id,tostring(not W.unseen),W.cash,W.bm)) end end
    end end end end end
local function tap(k) fake.key(k,true) frames(2) fake.key(k,false) frames(2) end
local function logs() return table.concat(fake.file_logs,"\n") end
local function drawn(t) local l={} for _,d in ipairs(fake.draws) do if d.text and #d.text==1 and d.color and d.color&255>0 and d.color>>8==0xF9F9F9 then l[#l+1]=d.text end end if table.concat(l):find((t:gsub(" ","")),1,true) then return true end
  for _,d in ipairs(fake.draws) do if d.text and tostring(d.text):find(t,1,true) then return true end end return false end
local function load(model,o)
  setup(o)
  if ATLAS then fake.atlas=ATLAS fake.atlas_sdf=ATLAS_SDF end
  fake.load(MOD)
  local vh=fake.mod_vh
  W.clerk=TEST_PED(model)
  frames(40)
end
function TEST_PED(model)
  -- as ViceHook 0.34.0: an atlas made at a size has no list of fonts unless the first one was made too
  local ga,asked=fake.mod_vh.game_atlas,false fake.mod_vh.game_atlas=function(f,z) local a,why=ga(f,z) if z==nil then asked=true elseif a and not asked then a.fonts={} end return a,why end
  local vh=fake.mod_vh
  local e=fake.vehicle("clerk")           -- any entity object of the stand-in
  local real=vh.nearby
  vh.nearby=function(kind,pos,r) return {fake.player,e} end
  local mk=vh.model_key
  W.clerk=e
  vh.model_key=function(x) if x==e then return model end return 1 end
  return e
end
local CITY=0x4FA07D230E619966
function prompted() local n=0 for _,d in ipairs(fake.draws) do if d.kind=="poly" and d.color==0xF9F9F9FF then n=n+1 end end return n==4 end
local function shot(n) if not os.getenv("SHOT") then return end
  local f=io.open("/tmp/shot_"..n..".lua","w")
  for _,d in ipairs(fake.draws) do local s={} for k,v in pairs(d) do
    if type(v)=="table" then v="["..table.concat(v,",").."]" elseif type(v)=="string" then v=("%q"):format(v) elseif type(v)=="boolean" then v=v and "true" or "false" end
    s[#s+1]=('"%s":%s'):format(k,v) end f:write("{"..table.concat(s,",").."}\n") end f:close() end
local function open_() frames(20) tap("K") frames(60) end
local function shows(s) for _,d in ipairs(fake.draws) do if d.text==s then return true end end return false end
function counts(a,b) for k,d in ipairs(fake.draws) do if d.text=="/" then return fake.draws[k-1].text==tostring(b) and fake.draws[k+1].text==tostring(a) end end return false end
local function shut() for _=1,4 do if drawn("EXIT") or drawn("BACK") or drawn("NO") then tap("CTRL") frames(2) end end end
-- walks the menu as the player does: tabs with E, categories with S, guns with D, until the gun NAME is chosen
function pick(name)
  for _=1,3 do if drawn("BACK") then tap("CTRL") frames(2) end end
  for _=1,3 do
    local seen={}
    for _=1,8 do
      if not drawn("SELECT") then break end
      tap("SPACE") frames(2) local cat for _,d in ipairs(fake.draws) do if d.text and d.text:find(" /",1,true) then cat=d.text end end
      local n=0 for k,d in ipairs(fake.draws) do if d.text=="/" then n=tonumber(fake.draws[k-1].text) end end
      for i=1,n do if shows(name:upper()) then return end tap("D") frames(2) end
      tap("CTRL") frames(2) tap("S") frames(2)
    end
    tap("E") frames(2)
  end
  error("no gun "..name.."\n"..logs()) end
local function offered(name) local ok1=pcall(pick,name) for _=1,3 do if drawn("BACK") then tap("CTRL") frames(2) end end return ok1 end
local function buy() tap("SPACE") tap("SPACE") frames(300) end
fake_pics=true
test("categories, greyed ones skipped, price, status; sells and pays once",function()
  fake.screen={2560,1440} load(CITY) ok(prompted(),"hint\n"..logs()) shot("prompt")
  open_() shot("cats") ok(shows("SIDEARMS") and shows("LONGARMS") and shows("EQUIPMENT") and shows("Pistols") and shows("Revolvers") and drawn("EXIT") and drawn("SELECT"))
  ok(not shows("ALL") and not shows("ON YOU") and not shows("STORED")) ok(drawn("4 guns to sell"),"4")
  local function color(n) for _,d in ipairs(fake.draws) do if d.text==n then return d.color end end end
  eq(color("Pistols"),0x20202CFF) eq(color("Revolvers"),0x57575EFF) tap("S") eq(color("Pistols"),0x20202CFF) tap("W") eq(color("Pistols"),0x20202CFF)
  tap("E") frames(2) ok(shows("Shotguns") and shows("Launchers") and drawn("Nothing here to sell") and not drawn("SELECT")) tap("SPACE") frames(2) ok(drawn("EXIT"),"stays") tap("E") frames(2) ok(shows("Melee Weapons") and shows("Explosives")) tap("E") frames(2) ok(shows("Pistols"))
  tap("SPACE") frames(2) shot("guns") ok(shows("SIDEARMS /") and shows("PISTOLS") and counts(1,4) and drawn("BACK"))
  pick("Girardi ES9 Pistol") ok(shows("$140"),"20% picked up") pick("Klose K17 Pistol") ok(shows("$731")) ok(shows("Equipped"))
  pick("Scorpio Nipper .38") ok(shows("Owned, in storage")) ok(not offered("Duke 1922 Pistol") and not offered("Hawk & Little Morgan"),"others hidden")
  pick("Klose K17 MCD Pistol") ok(shows("$2,550")) tap("SPACE") frames(2) ok(drawn("SELL FOR $2,550") and drawn("Are you sure? It's gone for good, for both of you."),"confirm") shot("confirm") eq(W.pays,0)
  tap("CTRL") frames(2) ok(drawn("SELL") and not drawn("SELL FOR")) pick("Klose K17 Pistol") buy() shot("sold")
  eq(W.pays,1) eq(W.bm,1731) ok(not W.find(11)) ok(W.find(15)) ok(drawn("paid into BuckMe")) ok(drawn("$1,731"))
  tap("CTRL") frames(2) ok(drawn("EXIT")) tap("CTRL") frames(2) ok(not drawn("EXIT") and not drawn("BACK"),"closed")
end)
test("a stored gun sells without touching the hands; the last of its kind goes back to the categories",function() load(CITY,{guns={{id=14,h=0xA0F6D6A7,slot=OWN,n=1,car=true}}}) open_() pick("Scorpio Nipper .38")
  buy() eq(W.pays,1) ok(not W.find(14)) eq(W.bm,1412) eq(W.hand,nil) ok(drawn("EXIT") and not drawn("SELECT")) ok(drawn("paid into BuckMe")) end)
test("no pay when the game keeps the gun",function() load(CITY,{kept=true}) open_() pick("Klose K17 MCD Pistol") buy() eq(W.pays,0) ok(W.find(15)) ok(logs():find("Not sold",1,true)) end)
test("silent plugin sells nothing",function() load(CITY) W.silent=true tap("K") frames(400) ok(not drawn("EXIT")) eq(#W.guns,6) end)
test("plugin silent at the sale: nothing is taken",function() load(CITY) open_() pick("Klose K17 MCD Pistol") W.silent=true buy() eq(#W.guns,6) eq(W.pays,0) end)
test("refused payment is owed and paid next time",function() load(CITY) open_() pick("Klose K17 MCD Pistol") W.payfail=true buy()
  eq(W.bm,1000) ok(drawn("not paid yet"),logs()) W.payfail=false shut() open_() frames(60) eq(W.bm,3550) ok(logs():find("owed to the player: $0",1,true)) end)
test("payment that lands with no answer isn't paid twice",function() load(CITY) open_() pick("Klose K17 MCD Pistol") W.payquiet=true tap("SPACE") tap("SPACE") frames(1500) eq(W.bm,3550) eq(W.pays,1) ok(not logs():find("owed",1,true)) end)
test("payment taken but not seen isn't owed",function() load(CITY) open_() pick("Klose K17 MCD Pistol") W.unseen=true buy() eq(W.pays,1) ok(not logs():find("owed",1,true)) ok(drawn("hasn't moved yet")) end)
test("mission",function() load(CITY,{mission=true}) tap("K") frames(60) ok(not drawn("EXIT")) end)
test("grenades sell one at a time",function() load(CITY,{guns={{id=9,h=GREN,slot=OWN,n=3}}}) open_() ok(drawn("3 items to sell")) ok(shows("Explosives")) tap("SPACE") frames(2) ok(drawn("x3") and drawn("EACH"),logs()) buy() eq(W.guns[1].n,2) eq(W.pays,1) ok(drawn("x2")) end)
test("the row slides only at its ends, smoothly, bar and all; the outline fades over",function() local g={} for i=1,8 do g[i]={id=100+i,h=0x5875B5DC,slot=OWN,n=1} end fake.screen={2560,1440} load(CITY,{guns=g}) open_() tap("SPACE") frames(20)
  local function look() local out,bar,xs=nil,nil,{} for _,d in ipairs(fake.draws) do if d.kind=="rect" and d.color==0xF9F9F9FF and math.abs(d.h*1440-155)<1 then out=math.floor(d.x*2560+.5) end if d.kind=="gradient" and math.abs(d.y*1440-1317)<1 then bar=d.x*2560 end if d.kind=="rect" and d.color==0x868686FF then xs[#xs+1]=math.floor(d.x*2560+.5) end end return out,bar,xs end
  local function press(k) tap(k) frames(20) return look() end
  local o,b,x=look() eq(o,43) eq(b,43) eq(#x,3) o,b=press("D") eq(o,363) eq(b,43) o,b=press("D") eq(o,683) eq(b,43)
  fake.key("D",true) local last,seen,steps=43,0,{} for i=1,14 do frames(1) local _,nb,nx=look() ok(nb>=last-.01) steps[#steps+1]=nb-last if nb>last+.01 then seen=seen+1 end last=nb end fake.key("D",false) frames(3) ok(seen>=4,"frames moving "..seen) ok(math.abs(last-(43+953/8))<.5)
  local most,at=0,0 for i,v in ipairs(steps) do if v>most then most,at=v,i end end local f,l for i,v in ipairs(steps) do if v>.01 then f=f or i l=i end end ok(steps[f]<most and steps[l]<most,"slow, fast, slow")
  o,b=press("A") eq(o,363) ok(math.abs(b-(43+953/8))<.5) o,b=press("A") eq(o,43) ok(math.abs(b-(43+953/8))<.5) o,b=press("A") eq(o,43) eq(b,43) for i=1,12 do press("D") end o,b,x=look() eq(o,683) ok(math.abs(b-(43+953*5/8))<.5) ok(not logs():find("ERROR",1,true),logs()) end)
test("a long row scrolls",function() local g={} for i=1,20 do g[i]={id=100+i,h=0x5875B5DC,slot=OWN,n=1} end load(CITY,{guns=g}) open_() tap("SPACE") frames(2) ok(counts(1,20)) tap("A") ok(counts(1,20)) for i=1,25 do tap("D") end ok(counts(20,20)) buy() eq(#W.guns,19) ok(counts(19,19)) end)
test("hidden while the store's own menu is up",function() fake.natives["CAM::IS_GAMEPLAY_CAM_RENDERING"]=function() return W.cam~=false end load(CITY) ok(prompted()) W.cam=false frames(40) ok(not prompted()) tap("K") frames(40) ok(not drawn("EXIT")) W.cam=true frames(40) ok(prompted()) end)
test("unknown clerk: the key does nothing, the page teaches",function() load(0x1234) ok(not drawn("SELL")) tap("K") frames(5) ok(not logs():find("shown:",1,true)) ok(not drawn("EXIT")) end)
test("other staff inside a gun store buy nothing",function() setup() fake.natives["INTERIOR::GET_INTERIOR_FROM_ENTITY"]=function() return 7 end fake.natives["INTERIOR::GET_INTERIOR_AT_COORDS"]=function() return 7 end
  fake.natives_by_id[0x19AE747E17A5C889]=function() return 44 end fake.natives_by_id[0x2DA75B0B6ABD5FFE]=function() return true end fake.natives_by_id[0x46672075B8E14E2E]=function() return {x=0,y=0,z=0} end fake.natives_by_id[0x21C0E8FEBFE08354]=function() return 3 end
  (function() if ATLAS then fake.atlas=ATLAS fake.atlas_sdf=ATLAS_SDF end end)() fake.load(MOD) TEST_PED(0x99) frames(40) ok(not prompted(),logs()) end)
test("shooting range worker buys nothing, and can't be taught",function() load(0x32B8FA7FAEF12B7C) ok(not prompted()) fake.key("K",true) frames(100) fake.key("K",false) frames(40) ok(not prompted()) ok(not logs():find("taught clerk",1,true)) end)
local function level() local a for _,d in ipairs(fake.draws) do if d.kind=="gradient" then a=(d.from or 0)&255 end end return a or 0 end
test("fades in with the focus, lingers, fades out; the key works only while it shows",function() load(CITY) eq(level(),255) W.focus=false frames(100) eq(level(),0) tap("K") frames(60) ok(not drawn("EXIT"),"hidden: no key")
  W.focus=true local t0=fake.mod_vh.ticks() local prev=0 while level()<255 do frames(1) ok(level()>=prev) prev=level() ok(fake.mod_vh.ticks()-t0<400,"in") end ok(fake.mod_vh.ticks()-t0>=170,"not at once")
  W.focus=false t0=fake.mod_vh.ticks() while level()==255 do frames(1) end local gone=fake.mod_vh.ticks()-t0 ok(gone>=90 and gone<=170,"lingers "..gone) while level()>0 do frames(1) end gone=fake.mod_vh.ticks()-t0 ok(gone>=200 and gone<=290,"gone "..gone)
  W.focus=true W.target=fake.player frames(60) eq(level(),0) W.target=nil frames(60) eq(level(),255) tap("K") frames(60) ok(drawn("EXIT")) end)
test("details = 0: only sales, and the steps after a problem",function() QUIET=true load(CITY,{kept=true}) QUIET=nil ok(not logs():find("people within",1,true),logs()) open_() pick("Klose K17 MCD Pistol") buy() local l=logs() ok(l:find("Not sold",1,true)) ok(l:find("steps before this",1,true),l) ok(l:find("remove call",1,true)) end)
test("a failing native doesn't kill the mod",function() setup() fake.natives["PED::IS_PED_FACING_PED"]=function() error("faulted") end (function() if ATLAS then fake.atlas=ATLAS fake.atlas_sdf=ATLAS_SDF end end)() fake.load(MOD) TEST_PED(CITY) frames(40) ok(logs():find("CALL FAILED PED::IS_PED_FACING_PED",1,true)) end)
test("plugin has no clean picture: the game's own",function() load(CITY,{guns={{id=11,h=0x5875B5DC,slot=OWN,n=1}}}) W.clean={-1,0,0} local n=0 fake.mod_vh.texture=function(k) eq(k,"game-picture:#d4088950dc370e89") n=n+1 if n<3 then return nil,"pending" end return 77 end open_() local hit for _,d in ipairs(fake.draws) do if d.kind=="image" and d.id==77 then hit=true end end ok(hit,"picture\n"..logs()) shot("menu") end)
test("menu sounds",function()
  load(CITY,{guns={{id=11,h=0x5875B5DC,slot=OWN,n=1}}}) open_()
  tap("SPACE") frames(3) tap("D") frames(3) tap("SPACE") frames(3) tap("CTRL") frames(3) tap("CTRL") frames(3) tap("CTRL") frames(20)
  local s={} for _,e in ipairs(fake.emitted) do if e.name=="sell_guns:sound" then s[#s+1]=e.json:match('"hashes":%s*"(%w+)"') end end
  eq(table.concat(s," "),"enter select select back back exit") end)
test("plugin never answers: the game's own",function() load(CITY,{guns={{id=11,h=0x5875B5DC,slot=OWN,n=1}}}) local n=0 fake.mod_vh.texture=function(k) eq(k,"game-picture:#d4088950dc370e89") n=n+1 if n<3 then return nil,"pending" end return 77 end open_() frames(400) local hit for _,d in ipairs(fake.draws) do if d.kind=="image" and d.id==77 then hit=true end end ok(hit,"picture\n"..logs()) shot("menu") end)


-- the player's own save, from prices.txt: every gun, version and part, with the game's price table laid out in memory
local function real(guns)
  local S=dofile("realsave.lua")
  setup()
  fake.game_base=0x140000000 local mgr,base,vars,lists=0x5000000,0x6000000,0x7000000,0x8000000
  local M=fake.memory
  M[fake.game_base+0xABB9AA8]=string.pack("<i8",mgr) M[mgr+0x30]=string.pack("<i8",base) M[mgr+0x38]=string.pack("<I2",#S.prices)
  M[mgr+0x48]=string.pack("<i8",base) M[mgr+0x50]=string.pack("<I2",0)
  for i,p in ipairs(S.prices) do local at=base+(i-1)*0x28
    M[at]=string.pack("<I4",p[1]) M[at+0x18]=string.pack("<i8",vars) M[at+0x20]=string.pack("<I2",#p[2])
    for _,v in ipairs(p[2]) do
      M[vars]=string.pack("<I4I4I4I4i8I2I2I4i8i8",0xC96FEC6B,1,0x537EE473,0,#v>0 and lists or 0,#v,#v,0,0,0)
      local l="" for _,c in ipairs(v) do l=l..string.pack("<I4I4",0x7C407083,c) end if #v>0 then M[lists]=l end
      vars=vars+0x30 lists=lists+0x100 end end
  for h,n in pairs(S.names) do fake.game_text[h]=n end
  local ids=dofile("realids.lua") local nodes,next={},100
  local function reg(n) next=next+1 n.id=(#n.c==0 and ids[n.h]) or next<<32|0x77 nodes[n.id]=n for _,c in ipairs(n.c) do reg(c) end end
  local root={h=1,s=0,c={{h=1,s=CASE,c={}}}} local case=root.c[1]
  for _,g in ipairs(S.guns) do if not guns or guns[g.h] then case.c[#case.c+1]=g end end reg(root)
  W.case=case W.nodes=nodes
  local function gid(b) return (select(2,string.unpack("<i8i8",b.bytes))) end
  fake.natives_by_id[0x3A4F8A203A40DC55]=function(_,b) put(b,0,b64(root.id)) end
  local n=fake.natives
  n["INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_CHILD"]=function(_,p,i,out) local c=nodes[gid(p)].c[i+1] if c then put(out,0,b64(c.id)) return true end return false end
  n["INVENTORY::INVENTORY_GET_INVENTORY_ITEM"]=function(_,b,out) local o=nodes[gid(b)] if not o then return false end put(out,16,string.pack("<I4",o.h)) put(out,36,string.pack("<I4",o.s)) for _,g in ipairs(W.allentries or {}) do for _,v in ipairs(g.c or {}) do if v==o then put(out,20,b64(g.id)) end end end put(out,48,string.pack("<I4",1)) put(out,40,string.pack("<I4",(W.eq and W.eq==o.h) and 1 or 0)) return true end
  local plain={[0xC4EEF685]=1,[0x99B2B52E]=1,[0xB5704D02]=1,[0xD7979509]=1,[0x8926A49B]=1,[0xC3885855]=1,[0xD01BFE8C]=1}
  local uniq={} for _,g in ipairs(S.guns) do for _,v in ipairs(g.c) do if not plain[v.h] then uniq[v.h]=true end end end
  n["ITEMDATABASE::_ITEMDATABASE_DOES_ITEM_HAVE_TAG"]=function(h) return uniq[h]==true end
  n["WEAPON::HAS_PED_GOT_WEAPON"]=function(_,h) return h==0x241C85A2 end
  n["WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID"]=function(_,b) for i,g in ipairs(case.c) do if g.id==gid(b) then table.remove(case.c,i) nodes[g.id]=nil for _,v in ipairs(g.c or {}) do nodes[v.id]=nil end return 1 end end end
  (function() if ATLAS then fake.atlas=ATLAS fake.atlas_sdf=ATLAS_SDF end end)() fake.load(MOD) TEST_PED(CITY) frames(40)
end
local REMOVE="WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID"
local function has(t) ok(logs():find(t,1,true),t.."\n"..logs()) end
-- how the game takes one version out: "one" only that one, "all" the whole entry, "none", "second" only through the inventory call
local function taking(mode)
  local function take(b,whole) local id=(select(2,string.unpack("<i8i8",b.bytes)))
    for i,g in ipairs(W.case.c) do if g.id==id then table.remove(W.case.c,i) W.nodes[g.id]=nil if not W.orphans then for _,v in ipairs(g.c or {}) do W.nodes[v.id]=nil end end return 1 end
      for k,v in ipairs(g.c) do if v.id==id then if whole then table.remove(W.case.c,i) W.nodes[g.id]=nil else table.remove(g.c,k) W.nodes[v.id]=nil end return 1 end end end return 0 end
  local whole=fake.natives[REMOVE]
  local function version(b) local id=(select(2,string.unpack("<i8i8",b.bytes))) for _,g in ipairs(W.case.c) do if g.id==id then return false end end return true end
  fake.natives[REMOVE]=function(_,b) if version(b) and (mode=="none" or mode=="second") then return 0 end return take(b,mode=="all") end
  fake.natives_by_id[0x3785B81DE362C478]=function(_,b) if mode=="second" then return take(b,false) end return 0 end
end
local K17={[0x5875B5DC]=true}
test("the real save: every gun on its own line, mods, the trunk",function()
  real() open_() if os.getenv("SHOW") then print(logs()) end
  has("$2445 = Gun $618 + Mod 1 $112") has("Dark palette $723") has("$1562 = Gun $525 + Mod 1 $671") has("$2038 = Gun $337")
  has("PTT Youngin$ K17 UNIQUE") has("San4San K17 UNIQUE") has("Klose K17 id") has("$2376 = Gun $712 + Riser Wood $138") has("Hunter's Laird 350 $1425")
  has("$1650 = Kingfishers W-22 $1650") has("in the trunk picked up") has("$3200 = Gun $3200") ok(not logs():find("ERROR",1,true),logs()) end)
-- which version hash the game has equipped
local function equip(h) W.eq=h end
local PTT,SAN,REG=0x97E22C2F,0xC8DB537A,0x8926A49B
test("nothing says which is equipped: each is listed, none is sold",function() real(K17) taking("one") open_() ok(drawn("3 guns")) pick("San4San K17") tap("SPACE") tap("SPACE") frames(500) eq(W.pays,0) eq(#W.case.c[1].c,3) ok(logs():find("can't tell which one is equipped",1,true)) end)
test("one gun that isn't equipped is sold by itself, and no way to sell them all at once",function() real(K17) taking("one") equip(PTT) open_() pick("PTT Youngin$ K17") shot("menu") ok(counts(1,3)) ok(not drawn("ALL 3") and not drawn("All of them"))
  pick("San4San K17") tap("SPACE") frames(2) ok(drawn("Are you sure? It's gone for good, for both of you.") and not drawn("You keep")) tap("SPACE") frames(500) eq(W.bm,2462) eq(#W.case.c[1].c,2) eq(W.pays,1) ok(not logs():find("ERROR",1,true),logs()) ok(counts(2,2)) end)
local EQ="INVENTORY::_INVENTORY_EQUIP_ITEM_WITH_GUID"
local function switching(needs) W.switches={} fake.natives[EQ]=function(_,b,on,last) W.switches[#W.switches+1]=last local n=W.nodes[(select(2,string.unpack("<i8i8",b.bytes)))]
  if on and (needs==nil or needs==(last~=0)) then W.eq=n.h end return 1 end end
test("the equipped one: another is equipped first, then it's sold",function() real(K17) taking("one") equip(SAN) switching() open_() pick("San4San K17") tap("SPACE") tap("SPACE") frames(800) eq(W.eq,REG) eq(#W.switches,1) eq(W.bm,2462) eq(#W.case.c[1].c,2) ok(not logs():find("ERROR",1,true),logs()) end)
test("the equipped regular one too, with the other last argument",function() real(K17) taking("one") equip(REG) switching(true) open_() pick("Klose K17") tap("SPACE") frames(2) ok(drawn("Are you sure?") and not drawn("keep"),logs()) tap("SPACE") frames(900) eq(#W.switches,2) eq(W.bm,1731) eq(#W.case.c[1].c,2) ok(W.eq~=REG) end)
test("the game won't switch: nothing is sold",function() real(K17) taking("one") equip(SAN) fake.natives[EQ]=function() return 0 end open_() pick("San4San K17") tap("SPACE") tap("SPACE") frames(900) eq(W.pays,0) eq(#W.case.c[1].c,3) ok(logs():find("switch to another one first",1,true),logs()) end)
local function onhim(hand) W.hand=hand W.on=true fake.natives["WEAPON::HAS_PED_GOT_WEAPON"]=function() return W.on end
  local function id(b) eq((select(2,string.unpack("<i8i8",b.bytes))),W.case.c[1].id) end
  -- like the game: each refuses with 0 when the gun is already where it was asked to go
  fake.natives_by_id[0x462AB879AFF3BBB1]=function(_,b) id(b) ok(W.hand~=0x5875B5DC) if not W.on or W.nostore then return 0 end W.on=false return 1376256 end
  fake.natives_by_id[0xD7510256C5C1AE15]=function(_,b) id(b) if W.on then return 0 end W.on=true W.outs=(W.outs or 0)+1 return 1507328 end
  fake.natives["WEAPON::GET_CURRENT_PED_WEAPON"]=function(_,b) b:set_u32(0,W.hand) return true end
  fake.natives["WEAPON::SET_CURRENT_PED_WEAPON"]=function(_,h) if not W.stuck then W.hand=h end end
  local take=fake.natives[REMOVE] fake.natives[REMOVE]=function(p,b,x) local n=W.nodes[(select(2,string.unpack("<i8i8",b.bytes)))] ok(not W.on,"sold while on him") ok(n.h~=W.eq,"sold while equipped") return take(p,b,x) end end
test("in his hand and equipped: stored, switched, sold",function() real(K17) taking("one") equip(SAN) switching() onhim(0x5875B5DC) open_() pick("San4San K17") tap("SPACE") tap("SPACE") frames(900) eq(W.bm,2462) eq(W.eq,REG) eq(W.hand,0x5595784F) eq(#W.case.c[1].c,2) eq(W.on,true) eq(W.outs,1) ok(not logs():find("ERROR",1,true),logs()) ok(not logs():find("CALL FAILED",1,true),logs()) end)
test("on him, another version: no switch needed",function() real(K17) taking("one") equip(REG) switching() onhim(0x5595784F) open_() pick("San4San K17") tap("SPACE") tap("SPACE") frames(900) eq(W.bm,2462) eq(#W.switches,0) eq(W.on,true) end)
test("it won't leave the hand: nothing sold",function() real(K17) taking("one") equip(SAN) switching() onhim(0x5875B5DC) W.stuck=true open_() pick("San4San K17") tap("SPACE") tap("SPACE") frames(900) eq(W.pays,0) eq(#W.case.c[1].c,3) ok(logs():find("put it in the locker first",1,true)) end)
test("on him, the switch fails: nothing sold, gun back on him",function() real(K17) taking("one") equip(SAN) onhim(0x5595784F) open_() pick("San4San K17") tap("SPACE") tap("SPACE") frames(1500) eq(W.pays,0) eq(#W.case.c[1].c,3) eq(W.on,true) eq(W.outs,1) ok(logs():find("Not sold",1,true)) end)
test("it won't go in storage: nothing sold",function() real(K17) taking("one") equip(REG) switching() onhim(0x5595784F) W.nostore=true open_() pick("San4San K17") tap("SPACE") tap("SPACE") frames(900) eq(W.pays,0) eq(#W.case.c[1].c,3) ok(logs():find("put it in the locker first",1,true)) end)
test("a regular gun bought again next to a unique is paid again",function() real(K17) taking("one") equip(PTT) open_() pick("Klose K17") tap("SPACE") tap("SPACE") frames(500) eq(W.bm,1731) shut()
  local c={h=REG,s=0,c={},id=0x7664<<32|5} W.case.c[1].c[3]=c W.nodes[c.id]=c open_() ok(not logs():find("SOLD BEFORE",1,true)) pick("Klose K17") ok(shows("$731")) end)
test("a sold unique that comes back isn't paid twice; an older save is fine",function() real(K17) taking("one") equip(PTT) open_() pick("San4San K17") tap("SPACE") tap("SPACE") frames(500) eq(W.bm,2462) shut()
  local e=W.case.c[1] local c={h=SAN,s=0,c={},id=0x7664<<32|5} e.c[3]=c W.nodes[c.id]=c open_() has("SOLD BEFORE") ok(not offered("San4San K17")) shut()
  W.nodes[c.id]=nil c.id=nil for id in pairs(W.nodes) do end local old=tonumber(logs():match("San4San K17 UNIQUE id %x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x(%x+)"),16) c.id=old W.nodes[old]=c open_() ok(offered("San4San K17"),logs()) end)
test("the game takes all three: all are paid",function() real(K17) taking("all") equip(PTT) open_() pick("San4San K17") tap("SPACE") tap("SPACE") frames(600) eq(W.pays,1) eq(W.bm,1000+3655) end)
test("a trunk gun sells",function() real({[0x1FEF3CBD]=true}) taking("one") open_() pick("Hauners H-AT") ok(drawn("IN YOUR TRUNK, PICKED UP")) buy() eq(W.bm,4200) end)
test("mods on the W-10",function() fake.screen={2560,1440} real({[0x241C85A2]=true}) open_() ok(shows("Submachine Guns")) pick("Wortham W-10") shot("w10") ok(drawn("Tactical") and drawn("Dark palette"),logs()) tap("SPACE") frames(2) ok(drawn("Are you sure? Its mods go with it.")) tap("SPACE") frames(300) eq(W.bm,1000+2445) end)
test("mods get the store's names from the game's table",function() if os.getenv("SHOT") then fake.screen={2560,1440} end real({[0x241C85A2]=true,[0x5875B5DC]=true,[0x362C337E]=true}) equip(REG) W.active=0x5875B5DC fake.natives["WEAPON::_GET_PED_CURRENT_HELD_WEAPON"]=function() return W.active end
  fake.natives["WEAPON::HAS_PED_GOT_WEAPON"]=function(_,h) return h==0x5875B5DC end
  local M,mgr,at,pool=fake.memory,0x9000000,0x9100000,0x9200000 M[fake.game_base+0xABB75A0]=string.pack("<i8",mgr) M[mgr+0x110]=string.pack("<i8",at)
  local list={{0x3D6BDF66,"Threaded Barrel"},{0xABE5BE21,"Suppressor"},{0xC883EE49,"Extended Magazine"},{0xEC6A13AD,"Reflex Sight"},{0x50C0E27C,"Suppressor"},{0x5987EB56,"Match Trigger"}} table.sort(list,function(a,b) return a[1]<b[1] end) M[mgr+0x118]=string.pack("<I2",#list)
  for i,e in ipairs(list) do local a,l=at+(i-1)*0x30,pool+i*0x100 M[a]=string.pack("<I4",e[1]) M[a+0x10]=string.pack("<i8",l) M[a+0x18]=string.pack("<I2",2)
    M[l]=string.pack("<I4",0x1E32A1BB) M[l+8]=string.pack("<i8",l+0x80) M[l+0x18]=string.pack("<I4",0x73186832) M[l+0x20]=string.pack("<i8",l+0x90) M[l+0x80]=string.pack("<I4",777) M[l+0x90]=string.pack("<I4",i) fake.game_text[i]=e[2] end
  fake.mod_vh.texture=function() error("the game's own isn't needed") end W.clean={77,300,100} open_() shot("cats") pick("Wortham W-10") shot("w10") for _,e in ipairs(list) do if e[1]~=0x50C0E27C and e[1]~=0x5987EB56 then ok(shows(e[2]),e[2].."\n"..logs()) end end ok(shows("Tactical") and shows("Dark palette"))
  pick("Klose K17") frames(2) shot("guns") ok(shows("Equipped")) local pink,teal,gold=0,0,0 for _,d in ipairs(fake.draws) do local c=d.kind=="poly" and d.color>>8 if c==0xF073A0 then pink=pink+1 elseif c==0x2FDFC4 then teal=teal+1 elseif c==0xEBC15C then gold=gold+1 end end
  eq(pink,30) ok(teal>=30 and gold>=30,teal.." "..gold)
  local img=0 for _,d in ipairs(fake.draws) do if d.kind=="image" and d.opacity==1 then img=img+1 ok(math.abs(d.w*2560/(d.h*1440)-3)<0.01) end end eq(img,4) tap("SPACE") frames(2) shot("confirm") ok(not logs():find("ERROR",1,true),logs()) end)
test("a W-10 fresh from the shop has no mods",function() real({[0x241C85A2]=true}) local v=W.case.c[1].c[1] while #v.c>7 do table.remove(v.c) end open_() has("$618 = Gun $618") pick("Wortham W-10") ok(not drawn("MODS") and shows("GUN") and shows("75% OF $825")) end)

test("two marked as equipped: none is sold",function() real(K17) taking("one") equip(REG) W.nodes[W.case.c[1].c[1].id].h=REG open_() has("not clear (2)") end)
local function hides() local last for _,e in ipairs(fake.emitted) do if e.name=="sell_guns:hide" then last=e.json:match('"hashes":%s*"([^"]*)"') end end return last end
local function traces() local n,last=0 for _,e in ipairs(fake.emitted) do if e.name=="sell_guns:trace" then n=n+1 last=e.json end end return n,last end
test("a sold unique is hidden from the loadout, and shown again with an older save",function() real(K17) taking("one") equip(REG) open_() eq(hides(),nil) pick("San4San K17") tap("SPACE") tap("SPACE") frames(500)
  eq((traces()),0) shut() frames(200) eq(hides(),"C8DB537A")
  ok(fake.files["store.json"]:find("C8DB537A"),fake.files["store.json"])
  local old=tonumber(logs():match("San4San K17 UNIQUE id %x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x(%x+)"),16) local c={h=SAN,s=0,c={},id=old} W.case.c[1].c[3]=c W.nodes[old]=c frames(200) eq(hides(),"")
  W.nodes[old]=nil table.remove(W.case.c[1].c) frames(200) eq(hides(),"C8DB537A") ok(not logs():find("ERROR",1,true),logs()) end)
test("all three sold: both uniques are hidden, the regular one isn't",function() real(K17) taking("one") equip(REG) open_() for _,n in ipairs{"San4San K17","PTT Youngin$ K17","Klose K17"} do pick(n) tap("SPACE") tap("SPACE") frames(900) end eq(W.pays,3) eq(W.bm,1000+3655) shut() frames(200) eq(hides(),"97E22C2F C8DB537A") end)
test("a regular gun sold: nothing hidden, no trace",function() real({[0x362C337E]=true}) open_() tap("SPACE") tap("SPACE") tap("SPACE") frames(500) shut() frames(200) eq(hides(),nil) eq((traces()),0) end)
test("the same when the game leaves the guns of a sold entry lying around",function() real(K17) taking("one") equip(REG) W.orphans=true W.allentries={W.case.c[1]} open_() for _,n in ipairs{"San4San K17","PTT Youngin$ K17","Klose K17"} do pick(n) tap("SPACE") tap("SPACE") frames(900) end eq(W.pays,3) eq(W.bm,1000+3655) shut() frames(200) eq(hides(),"97E22C2F C8DB537A") end)

local function images() local n=0 for _,d in ipairs(fake.drawn or {}) do if d[1]=="image" or d.kind=="image" then n=n+1 end end return n end
test("3D: a unique gun is its model and its own version, a modded one has its parts and loses the factory ones",function()
  fake.screen={2560,1440} real(K17) W.view3d=true taking("one") open_() frames(3) ok(W.viewUp,"the view is up")
  local seen={} for i=1,6 do if W.model then seen[W.model]=true end tap("SPACE") frames(2) if W.model then seen[W.model]=true end break end
  for i=1,4 do tap("D") frames(2) seen[W.model]=true end
  ok(seen["25DF60B3 +C8DB537A"],"San4San") ok(seen["25DF60B3 +97E22C2F"],"PTT") eq(W.zoom,19)
  tap("ESCAPE") frames(2) ok(not W.viewUp,"the view is down") end)
test("3D: the W-10 with its mods",function() fake.screen={2560,1440} real({[0x241C85A2]=true}) W.view3d=true open_() frames(3)
  ok(W.model and W.model:find("^09C23E69 %+%x+ "),"model: "..tostring(W.model)) ok(W.model:find("+EC6A13AD",1,true),"a bought part: "..W.model)
  ok(W.model:find("-136B939B",1,true) and W.model:find("-1878BE48",1,true) and not W.model:find("06CACFFE"),"off: the two whose places are taken") ok(#W.model<700,"fits") local n=W.models frames(20) eq(W.models,n) print("   "..W.model) shot("viewcats") tap("SPACE") frames(3) shot("view") end)
test("3D fails: said once, a flat picture instead",function() fake.screen={2560,1440} real({[0x241C85A2]=true}) W.view3d=true W.nomodel=true open_() frames(4) eq(W.model,"") local n=W.models frames(20) eq(W.models,n) end)

test("the store's camera spot: asked for while its menu is up, kept, used next time",function() fake.screen={2560,1440} real({[0x241C85A2]=true}) W.view3d=true
  local function last(n) local l for _,e in ipairs(fake.emitted) do if e.name==n then l=e.json end end return l or "" end
  open_() frames(3) ok(W.viewUp) local first=last("sell_guns:view") tap("ESCAPE") frames(4)
  local p=fake.natives["ENTITY::GET_ENTITY_COORDS"] print("   "..first)
  fake.event("sell_guns:spot_is",'{"spot":"900000.0 1.0 1.0 0.5"}') open_() frames(3) ok(not last("sell_guns:view"):find("900000",1,true),"a spot far away isn't taken") end)

-- a stand-in store: E with the focus opens it, Ctrl closes a level, half a second later
local function store(levels)
  local S={up=false,levels=levels or 1,keys={}}
  fake.natives_by_id[0x651F95D81107C58A]=function(h) return (S.up or (S.closing or 0)>0) and 1 or 0 end
  function S.run(n,noopen) for _=1,n do frames(1)
    if (S.closing or 0)>0 then S.closing=S.closing-1 end
    if S.opening then S.opening=S.opening-1 if S.opening<=0 then S.opening=nil S.up=true end end
    for _,e in ipairs(fake.emitted) do if e.name=="sell_guns:press" and not e.seen then e.seen=true
      local id,ms=tonumber(e.json:match('"id":%s*(%d+)')),tonumber(e.json:match('"amount":%s*(%d+)')) S.keys[#S.keys+1]=id..(ms==0 and "up" or "")
      if id==2 then W.focus=ms>0 and not S.nofocus
      elseif id==17 and S.up and ms>0 then S.at=S.at or S.levels if S.at>1 then S.at=S.at-1 elseif ms>=500 then S.up,S.closing,S.at=false,30,nil end
      elseif id==69 and W.focus and not noopen then S.opening=60 end end end end end
  function S.text() return table.concat(S.keys," ") end
  return S end
local function capK() for _,d in ipairs(fake.draws) do if d.text=="K" then return true end end return false end
test("K: from the store's menu to selling, from two levels down",function() load(CITY) local S=store(2) S.run(40) S.up=true S.run(40) ok(capK(),"SELL K in the store's menu")
  tap("K") S.run(200) ok(drawn("EXIT"),"ours is up") eq(S.text(),"17 17 17up 2up 17up") ok(not S.up) ok(not logs():find("ERROR",1,true),logs()) end)
test("K: from selling to the store's menu and out again",function() load(CITY) local S=store() S.run(40) W.focus=true S.run(30) tap("K") S.run(10) ok(drawn("EXIT")) ok(drawn("SWITCH TO BUYING"))
  W.focus=false tap("K") S.run(200) ok(S.up,"the store's is up") eq(S.text(),"2 69 2up 17up") ok(not drawn("EXIT")) ok(capK()) ok(not logs():find("ERROR",1,true),logs())
  tap("ESCAPE") S.up=false S.run(60) ok(not drawn("EXIT")) end)
test("K: the clerk can't be focused: given up, button let go, no E",function() load(CITY) local S=store() S.nofocus=true S.run(40) W.focus=true S.run(30) tap("K") S.run(10) W.focus=false tap("K") S.run(500) eq(S.text(),"2 2up 2 2up 2 2up 2 2up 17up") ok(not S.up) W.focus=true S.run(60) ok(prompted()) end)
test("K: the store's menu never comes: E twice, then given up",function() load(CITY) local S=store() S.run(40) W.focus=true S.run(30) tap("K") S.run(10) tap("K") S.run(700,true) eq(S.text(),"2 69 2 69 2up 17up") ok(logs():find("didn't open",1,true)) end)
test("ESC closes ours and nothing else opens",function() load(CITY) local S=store() S.run(40) W.focus=true S.run(30) tap("K") S.run(10) tap("ESCAPE") S.run(200) eq(S.text(),"") ok(not drawn("EXIT")) end)
test("C: the store's stats, the gun's own plus its mods', and back to the price",function() fake.screen={2560,1440} real({[0x362C337E]=true}) W.view3d=true
  local own={[0x274FD2E4]=42,[0x923A16FE]=52,[0x0E0EA75B]=84,[0x1D7F9A9E]=44} local ids,asked={},{} for k in pairs(own) do ids[#ids+1]=k end
  local mods={[0x50C0E27C]={{0x923A16FE,2},{0x0E0EA75B,-3},{0x1D7F9A9E,-3}},[0x78DCC30C]={{0x923A16FE,2},{0x0E0EA75B,-2}},[0x5F5BC59F]={{0x0E0EA75B,-4}},[0x5987EB56]={{0x0E0EA75B,1}},[0xD9E83DC4]={{0x923A16FE,3}}}
  local mem,info={},{} local vh=fake.mod_vh local rd=vh.mem_read vh.mem_read=function(at,n) if at>=0x7000000000 and at<0x7100000000 then local b=mem[at&~0xFFF] return b and b:sub((at&0xFFF)+1,(at&0xFFF)+n) end return rd(at,n) end
  local next_=0x7000000000
  fake.natives["ITEMDATABASE::_ITEMDATABASE_FILLOUT_ITEM_EFFECT_IDS"]=function(h,out) asked[#asked+1]=h local l=h==0x362C337E and {} or mods[h] or {} if h==0x362C337E then for k,v in pairs(own) do l[#l+1]={k,v} end end
    local s="" for _,e in ipairs(l) do local id=#info+1 info[id]=e s=s..string.pack("<I4",id) end next_=next_+0x1000 mem[next_]=string.pack("<i8I4I4i8i8i8",1,#l,#l,4,0x21,0)..s put(out,0,string.pack("<i8",next_)) return true end
  fake.natives["ITEMDATABASE::ITEMDATABASE_FILLOUT_ITEM_EFFECT_ID_INFO"]=function(id,out) put(out,0,string.pack("<I4I4i4",id,info[id][1],info[id][2])) return true end
  open_() pick("Girardi ES9") ok(shows("YOU GET")) ok(not shows("DAMAGE")) shot("price") eq(W.models~=nil,true) ok(drawn("Click and drag to move the gun    |    Double-click"),"tips")
  local logo for _,e in ipairs(fake.emitted) do if e.name=="sell_guns:picture" and e.json:find("wpn_make_") then logo=e.json end end print("   "..tostring(logo)) ok(logo and logo:find("wpn_make_girardi",1,true))
  tap("C") frames(2) shot("stats") ok(shows("DAMAGE") and shows("HANDLING") and not shows("YOU GET"),logs()) ok(shows("4.2")) print("   "..(logs():match("stats of[^\n]*") or "none"))
  fake.event("sell_guns:did",'{"what":"pan"}') frames(2) ok(not drawn("Click and drag")) ok(shows("Double-click to reset the view")) fake.event("sell_guns:did",'{"what":"reset"}') frames(2) ok(not drawn("Double-click"))
  tap("C") frames(2) ok(shows("YOU GET") and not shows("DAMAGE")) ok(not logs():find("ERROR",1,true),logs()) end)

test("the store's own fonts: found by their spacing among others, and drawn with",function() fake.screen={2560,1440} ATLAS,ATLAS_SDF=dofile("tests/atlas.lua"),{} local a=ATLAS real(K17) ATLAS=nil W.view3d=true open_() frames(5) ok(not logs():find("font for heads is",1,true)) ok(shows("Pistols"))
  for _,f in ipairs(a.fonts) do fake.atlas_sdf[f.name]={width=100,height=100,em=48,spread=6,glyphs=a.glyphs,places={}} end
  frames(200) print("   "..(logs():match("font for heads is[^\n]*") or logs())) print("   "..(logs():match("font for text is[^\n]*") or "no text font"))
  ok(logs():find("heads is heads_right",1,true)) ok(logs():find("text is text_right",1,true))
  local n,w=0,0 for _,d in ipairs(fake.draws) do if d.kind=="game_text" then n=n+1 elseif d.kind=="text" then w=w+1 print("   still Windows: "..d.text) end end print("   drawn with it: "..n..", without: "..w) ok(n>8)
  tap("SPACE") frames(20) tap("C") frames(3) for _,d in ipairs(fake.draws) do if d.kind=="game_text" and (d.text=="DAMAGE" or d.text=="BACK" or d.text=="SIDEARMS /") then print(string.format("   %s x %.1f y %.1f",d.text,d.x*2560,d.y*1440)) end end
  ok(not logs():find("ERROR",1,true),logs()) print("   styles "..#fake.text_styles) end)
test("a pawn shop's man at a gun counter buys guns",function() load(0xA6FCB79C76D2293D) ok(prompted(),logs()) end)
test("K held while focused on somebody unknown makes him a clerk, a tap or no focus doesn't",function() load(0x99) frames(40) ok(not prompted()) tap("K") frames(100) ok(not logs():find("taught clerk",1,true)) ok(not prompted())
  W.focus=false fake.key("K",true) frames(150) fake.key("K",false) frames(10) ok(not logs():find("taught clerk",1,true)) W.focus=true frames(30)
  fake.key("K",true) frames(150) ok(logs():find("taught clerk",1,true),logs()) ok(not shows("SELL GUNS")) fake.key("K",false) frames(40) ok(prompted(),logs()) end)
local function sellTop() local top for _,d in ipairs(fake.draws) do if d.kind=="poly" and d.color==0xF9F9F9FF then for i=2,#d.points,2 do local y=d.points[i]*1440 if not top or y<top then top=y end end end end return top and math.floor(top+.5) end
local function withPartner() local vh=fake.mod_vh local pal=fake.vehicle("partner") W.palHere=true
  local nb,mk,mn=vh.nearby,vh.model_key,vh.model_name
  vh.nearby=function(k,p,r) local l=nb(k,p,r) if W.palHere and r>=30 then l[#l+1]=pal end return l end
  vh.model_key=function(x) if x==pal then return 0xFBF1DAE41545B75D end return mk(x) end
  vh.model_name=function(m) if m==0xFBF1DAE41545B75D then return "player_story000_01" end return mn and mn(m) or nil end return pal end
test("SELL goes one line up with the partner in the store, and back down without",function() fake.screen={2560,1440} load(CITY) frames(40) local low=sellTop() ok(low,logs())
  withPartner() frames(80) local high=sellTop() ok(high==low-69,tostring(low).." "..tostring(high).."\n"..logs()) W.palHere=false frames(80) ok(sellTop()==low,tostring(sellTop())) end)
test("SELL stays put with the partner parked far off",function() fake.screen={2560,1440} load(CITY) frames(40) local low=sellTop() local pal=withPartner()
  local home=pal.pos pal.pos={x=home.x+120,y=home.y,z=home.z} frames(80) ok(sellTop()==low,tostring(low).." "..tostring(sellTop()).."\n"..logs())
  pal.pos=home frames(80) ok(sellTop()==low-69,tostring(sellTop())) end)
test("the partner's 25 m count from the door he came in by",function() fake.screen={2560,1440} load(CITY) frames(40) local low=sellTop() local pal=withPartner() local vh=fake.mod_vh
  local me=fake.player ok(me,"no player") local home={x=me.pos.x,y=me.pos.y,z=me.pos.z}
  local inn=0 fake.natives["INTERIOR::GET_INTERIOR_FROM_ENTITY"]=function() return inn end frames(20) inn=7 frames(20)
  me.pos={x=home.x+1.5,y=home.y,z=home.z}
  pal.pos={x=home.x-24.5,y=home.y,z=home.z} frames(80) ok(sellTop()==low-69,"24.5 m\n"..logs())
  pal.pos={x=home.x-25.5,y=home.y,z=home.z} frames(80) ok(sellTop()==low,"25.5 m\n"..logs()) end)
local function switchEnd() local right for _,d in ipairs(fake.draws) do if d.kind=="gradient" and d.y and d.y*1440>1355 and d.y*1440<1375 and d.x*2560<1500 then right=(d.x+d.w)*2560 end end return right and math.floor(right+.5) end
test("the switch key is in the same middle spot in both menus",function() fake.screen={2560,1440} load(CITY) tap("K") frames(60) ok(drawn("SWITCH TO BUYING"),logs()) eq(switchEnd(),1425) end)
test("the switch key in the store's menu",function() fake.screen={2560,1440} load(CITY) ok(prompted()) fake.natives_by_id[0x651F95D81107C58A]=function() return true end frames(60) ok(drawn("SWITCH TO SELLING"),logs()) eq(switchEnd(),1425) end)
test("no SELL while the store refuses service",function() local n,fired,fight,stars=fake.natives or {},false,false,false load(CITY) n=fake.natives
  n["PED::VI_HAS_PED_RECEIVED_EVENT_RECENTLY"]=function(_,e,ms) eq(ms,10000) return fired and e==45 end local law=false n["LAW::IS_LAW_INCIDENT_ACTIVE"]=function() return law end n["PED::IS_PED_IN_COMBAT"]=function() return fight end n["PLAYER::IS_PLAYER_WANTED_LEVEL_GREATER"]=function() return stars end
  ok(prompted(),logs()) fired=true frames(60) ok(not prompted()) tap("K") frames(20) ok(not drawn("EXIT")) ok(logs():find("none: event 45",1,true),logs())
  fired=false frames(60) ok(prompted()) fight=true frames(60) ok(not prompted()) fight=false frames(60) ok(prompted()) stars=true frames(60) ok(not prompted()) stars=false frames(60) ok(prompted())
  law=true frames(60) ok(not prompted()) ok(logs():find("none: the police",1,true),logs()) law=false frames(60) ok(prompted())
  tap("K") frames(40) ok(drawn("EXIT")) fired=true frames(60) ok(drawn("EXIT"),"menu stays open") ok(not logs():find("CALL FAILED",1,true),logs()) end)
test("a gun at half price in the first chapter: what the store asks now counts",function() local chapter=1
  local function go() real({[0x241C85A2]=true})
    fake.missions={{node=0x11,kind="Story",chapter=1,title="",id="",order=1},{node=0x22,kind="Story",chapter=2,title="",id="",order=2},{node=0x33,kind="Contact",chapter=3,title="",id="",order=3}}
    fake.flow=chapter and {active=chapter==1 and {0x11,0x33} or {0x99}} or nil fake.flow_answer=function() return true,chapter==2 and "00000011 00000022" or "none" end
    local M=fake.memory local base,at=0x6000000 for i=0,2000 do local r=M[base+i*0x28] if r and string.unpack("<I4",r)==0x241C85A2 then at=base+i*0x28 end end ok(at,"no record")
    M[at+0x18]=string.pack("<i8",0x9000000) M[at+0x20]=string.pack("<I2",3)
    local function price(i,cost,id) M[0x9000000+i*0x30]=string.pack("<I4I4I4I4i8I2I2I4i8I2I2I4",id,1,0,0,0x9100000+i*0x100,1,1,0,0,0,0,0)
      M[0x9100000+i*0x100]=string.pack("<I4I4",0x7C407083,cost) end
    price(0,400,0x04867D25) price(1,800,0xC96FEC6B) price(2,900,0x82F1E033) open_() end
  go() ok(logs():find("Gun $300",1,true),logs())
  chapter=2 go() ok(logs():find("story: chapter 2",1,true),logs()) ok(logs():find("Gun $600",1,true),logs())
  chapter=nil go() ok(logs():find("Gun $300",1,true),logs()) end)

-- both characters: each has an inventory of its own, with copies of the same unique guns (ids from a log of Dec 30, 2026)
local LUCIA,JASON=0xC0000002-(1<<32),0xC0000003-(1<<32)
local function both(o) o=o or {}
  real({[0]=true}) local n,nodes=fake.natives,W.nodes for k in pairs(nodes) do nodes[k]=nil end
  local G,L,D,V=0x5875B5DC,0x3DB03763,0x5595784F,0x5EA6E528 local SM,VA=0xF2ABAE5D,0x2734929A
  local function id(c,s) return c<<32|s end
  local function tree(inv,rid,list) local root={h=1,s=0,c={{h=1,s=CASE,c=list}},id=rid} root.c[1].id=rid+1
    local function reg(x) x.inv=inv nodes[x.id]=x for _,c in ipairs(x.c or {}) do reg(c) end end reg(root) return root end
  local P,P2=0xC336B7F2,o.otherplay or 0xC336B7F2
  local lucia=tree(LUCIA,0x1001,{{h=D,s=OWN,id=id(0x739A2A32,P),c={}},
    {h=G,s=OWN,id=id(0x903B2AFC,0x94743BC8),c={{h=PTT,s=0,c={},id=id(0x903B2AFD,0x94743BC8)},{h=REG,s=0,c={},id=id(0xE1121E77,0x1AFFC99D)},{h=SAN,s=0,c={},id=id(0x34EC4330,0x512AD863)}}},
    {h=L,s=OWN,id=id(0x3331DECC,0x512AD863),c={{h=SM,s=0,c={},id=id(0x3331DECD,0x512AD863)}}}})
  local jason=tree(JASON,0x2001,{{h=D,s=OWN,id=id(0x739A2A3C,P2),c={}},
    {h=G,s=OWN,id=id(0x903B2AFA,0x94743BC8),c={{h=PTT,s=0,c={},id=id(0x903B2AFB,0x94743BC8)},{h=REG,s=0,c={},id=id(0xE1122022,0x1AFFC99D)},{h=SAN,s=0,c={},id=id(0x34EC432F,o.sanstamp or 0x512AD863)}}},
    {h=L,s=OWN,id=id(0x3331DECA,0x512AD863),c={{h=SM,s=0,c={},id=id(0x3331DECB,0x512AD863)}}}})
  W.roots={[LUCIA]=lucia,[JASON]=jason} W.play=LUCIA W.toasts=nil
  local function gid(b) return (select(2,string.unpack("<i8i8",b.bytes))) end
  local function at(inv,b) local x=nodes[gid(b)] return x and x.inv==inv and not (o.unreadable and inv~=W.play) and x or nil end
  n["INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED"]=function() return W.play end
  fake.natives_by_id[0x3A4F8A203A40DC55]=function(inv,b) local r=W.roots[inv] put(b,0,b64(r and not (o.unreadable and inv~=W.play) and r.id or 0)) end
  n["INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_CHILD"]=function(inv,p,i,out) local x=at(inv,p) local c=x and x.c and x.c[i+1] if c then put(out,0,b64(c.id)) return true end return false end
  local function parent(x) for _,r in pairs(W.roots) do for _,g in ipairs(r.c[1].c) do for _,v in ipairs(g.c) do if v==x then return g end end end end end
  n["INVENTORY::INVENTORY_GET_INVENTORY_ITEM"]=function(inv,b,out) local x=at(inv,b) if not x then return false end put(out,16,string.pack("<I4",x.h)) put(out,36,string.pack("<I4",x.s)) put(out,48,string.pack("<I4",1)) local g=parent(x) put(out,20,b64(g and g.id or 0)) put(out,40,string.pack("<I4",g and (g.eq or g.c[1].id)==x.id and 1 or 0)) return true end
  n["ITEMDATABASE::_ITEMDATABASE_DOES_ITEM_HAVE_TAG"]=function(h) return h==PTT or h==SAN or h==SM or h==VA end
  n["WEAPON::HAS_PED_GOT_WEAPON"]=function() return false end
  n["INVENTORY::_INVENTORY_EQUIP_ITEM_WITH_GUID"]=function(inv,b) local x=at(inv,b) local g=x and parent(x) if g then g.eq=x.id return 1 end return 0 end
  n["WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID"]=function(_,b) W.removes=(W.removes or 0)+1 local x=at(W.play,b) if not x or o.kept then return 0 end
    local g=parent(x) local list=g and g.c or W.roots[W.play].c[1].c for i,y in ipairs(list) do if y==x then table.remove(list,i) end end nodes[x.id]=nil for _,v in ipairs(x.c or {}) do nodes[v.id]=nil end return 1 end
  frames(700) end
-- a bought gun on both, each with its own mods: 0x083E46A4 is $1500, 0x08EBCE6B $100
local function mods(inv,c,s,list) for _,g in ipairs(W.roots[inv].c[1].c) do for _,v in ipairs(g.c) do if v.h==REG then for i,h in ipairs(list) do local p={h=h,s=9,c={},id=(c+i*7)<<32|s,inv=inv} v.c[i]=p W.nodes[p.id]=p end end end end end
local function names(inv) local s={} for _,g in ipairs(W.roots[inv].c[1].c) do if g.h~=0x5595784F then for _,v in ipairs(g.c) do s[#s+1]=("%08X"):format(v.h) end end end return table.concat(s," ") end
local ALL="97E22C2F 8926A49B C8DB537A F2ABAE5D"
local function sellSan() open_() pick("San4San K17") tap("SPACE") frames(2) ok(drawn("Are you sure? It's gone for good, for both of you."),logs()) tap("SPACE") frames(500) eq(W.pays,1) shut() frames(700) end
test("a sold unique goes from the partner too, once that one is played; nothing else does",function() both() eq(names(LUCIA),ALL) sellSan()
  eq(names(LUCIA),"97E22C2F 8926A49B F2ABAE5D") eq(names(JASON),ALL) W.play=JASON frames(1200) eq(names(JASON),"97E22C2F 8926A49B F2ABAE5D") eq(W.pays,1) has("own copy of a sold gun, San4San K17") ok(not logs():find("ERROR",1,true),logs())
  local r=W.removes frames(1500) eq(W.removes,r) W.play=LUCIA frames(1200) eq(names(LUCIA),"97E22C2F 8926A49B F2ABAE5D") end)
test("the partner's entry goes whole when the sold gun is all it holds; the partner can sell the rest",function() both() open_() pick("Killtelligence SM-69") buy() shut() W.play=JASON frames(1200) eq(names(JASON),"97E22C2F 8926A49B C8DB537A") eq(W.pays,1)
  open_() pick("San4San K17") buy() eq(W.pays,2) eq(names(JASON),"97E22C2F 8926A49B") shut() W.play=LUCIA frames(1200) eq(names(LUCIA),"97E22C2F 8926A49B") end)
test("an older save: the sold gun is back, so both keep and can sell theirs",function() both() sellSan() local g=W.roots[LUCIA].c[1].c[2] local v={h=SAN,s=0,c={},id=0x34EC4330<<32|0x512AD863,inv=LUCIA} g.c[3]=v W.nodes[v.id]=v
  W.play=JASON frames(1200) eq(names(JASON),ALL) open_() ok(offered("San4San K17"),logs()) end)
test("the partner's inventory can't be read: nothing is taken",function() both({unreadable=true}) sellSan() local r=W.removes W.play=JASON frames(1500) eq(names(JASON),ALL) eq(W.removes,r) end)
test("a copy that wasn't made with the sold one stays, unpaid",function() both({sanstamp=0x12345678}) sellSan() local r=W.removes W.play=JASON frames(1500) eq(names(JASON),ALL) eq(W.removes,r) open_() ok(not offered("San4San K17")) end)
local function lasthide() local last for _,e in ipairs(fake.emitted) do if e.name=="sell_guns:hide" then last=e.json:match('"hashes":%s*"([^"]*)"') end end return last end
local function hooked(n) fake.event("sell_guns:hiding",'{"id":1,"guns":1,"hooks":'..n..'}') frames(30) end
local function rebuy(c,s,...) for i,inv in ipairs{...} do for _,g in ipairs(W.roots[inv].c[1].c) do if g.h==0x5875B5DC then local v={h=SAN,s=0,c={},id=(c+i)<<32|s,inv=inv} table.insert(g.c,v) W.nodes[v.id]=v end end end end
test("a sold unique bought again: shown in the loadout, paid once more, gone from both, hidden again",function() both() sellSan() W.play=JASON frames(1500) W.play=LUCIA frames(1500) eq(lasthide(),"C8DB537A") hooked(3)
  rebuy(0x3900000,0xBBBB0001,LUCIA,JASON) frames(1500) eq(lasthide(),"") eq(names(JASON):find("C8DB537A",1,true)~=nil,true) open_() ok(offered("San4San K17"),logs()) pick("San4San K17") buy() eq(W.pays,2) shut() frames(200) eq(lasthide(),"C8DB537A")
  W.play=JASON frames(1500) eq(names(JASON),"97E22C2F 8926A49B F2ABAE5D") eq(lasthide(),"C8DB537A") frames(1500) open_() ok(not offered("San4San K17")) ok(not logs():find("ERROR",1,true),logs()) end)
test("bought again, but the plugin's hooks aren't all on: it may be the loadout's, so not paid",function() both() sellSan() W.play=JASON frames(1500) W.play=LUCIA frames(1500) hooked(2) rebuy(0x3900000,0xBBBB0001,LUCIA) frames(1500) eq(lasthide(),"C8DB537A") open_() has("SOLD BEFORE") ok(not offered("San4San K17")) end)
test("the partner's half of the sold pair is never taken for a new one",function() both() sellSan() hooked(3) frames(1500) eq(lasthide(),"C8DB537A") W.play=JASON frames(20) open_() ok(not offered("San4San K17"),logs()) shut() frames(1500) eq(names(JASON),"97E22C2F 8926A49B F2ABAE5D") end)
test("bought again by the partner only: hers to sell, his stays",function() both() sellSan() W.play=JASON frames(1500) hooked(3) rebuy(0x3900000,0xBBBB0001,JASON) W.play=LUCIA frames(2500) eq(lasthide(),"") ok(names(JASON):find("C8DB537A",1,true)) W.play=JASON frames(100) open_() ok(offered("San4San K17"),logs()) end)
test("another playthrough: nothing hidden, taken or unpaid",function() both() sellSan() local r=W.removes
  for _,x in pairs(W.nodes) do if x.h==0x5595784F then W.nodes[x.id]=nil x.id=(x.id&~0xFFFFFFFF)|0x77777777 end end for _,q in pairs(W.roots) do local d=q.c[1].c[1] W.nodes[d.id]=d end
  W.play=JASON frames(2500) eq(names(JASON),ALL) eq(W.removes,r) open_() ok(offered("San4San K17"),logs()) local last for _,e in ipairs(fake.emitted) do if e.name=="sell_guns:hide" then last=e.json end end ok(last:find('"hashes":%s*""'),last) end)
test("the game keeps the partner's copy: tried once, then left",function() both() sellSan() local q=fake.natives["WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID"] local r=0 fake.natives["WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID"]=function() r=r+1 return 0 end W.play=JASON frames(4000) eq(names(JASON),ALL) eq(r,1) has("stays, ") end)
test("not during a mission or a cutscene",function() both() sellSan() fake.natives_by_id[0xFDF92E7C584EED5A]=function() return true end W.play=JASON frames(1500) eq(names(JASON),ALL) end)
test("the old list moves to this playthrough, and cleans up the partner",function() fake.files["store.json"]='{"sold":{"C8DB537A":["000000008000000034EC4331512AD863"],"97E22C2F":["0000000080000000903B2AFE94743BC8"]}}' both() W.play=JASON frames(2500) eq(names(JASON),"8926A49B F2ABAE5D") ok(fake.files["store.json"]:find("sold_by",1,true),fake.files["store.json"]) end)

local function shared(o) both(o) mods(LUCIA,0x500,0xAAAA0001,{0x01B42DD9+0,0x08EBCE6B}) mods(JASON,0x900,0xAAAA0002,{0x08EBCE6B,0x083E46A4}) end
-- the first part on a gun counts as factory, so: hers 1 mod ($100 -> $75), his 1 mod ($1500 -> $1125), the gun 975 -> $731
local PAY=731+75+1125
local function sellReg() pick("Klose K17") tap("SPACE") frames(2) ok(drawn("Are you sure? Jason's copy goes too, and the mods on both."),logs()) tap("SPACE") frames(500) end
test("a bought gun: paid once with both one's mods, and the partner's copy goes",function() shared() open_() pick("Klose K17") ok(shows("$1,931"),logs()) sellReg() eq(W.bm,1000+PAY) eq(W.pays,1) shut()
  eq(names(LUCIA),"97E22C2F C8DB537A F2ABAE5D") eq(names(JASON),ALL) W.play=JASON open_() ok(not offered("Klose K17"),logs()) shut() frames(1500) eq(names(JASON),"97E22C2F C8DB537A F2ABAE5D") eq(W.pays,1) ok(not logs():find("ERROR",1,true),logs()) end)
test("the other way round",function() shared() W.play=JASON open_() pick("Klose K17") tap("SPACE") frames(2) ok(drawn("Lucia's copy goes too, and the mods on both.")) tap("SPACE") frames(500) eq(W.bm,1000+PAY) shut() W.play=LUCIA frames(1500) eq(names(LUCIA),"97E22C2F C8DB537A F2ABAE5D") end)
test("quit and start again before switching: both kinds still go",function() shared() open_() sellReg() pick("Killtelligence SM-69") tap("SPACE") tap("SPACE") frames(500) shut() ok(fake.files["store.json"]:find("twins",1,true))
  fake.reload() frames(700) eq(names(JASON),ALL) W.play=JASON frames(2500) eq(names(JASON),"97E22C2F C8DB537A") end)
local function again(c) for _,g in ipairs(W.roots[LUCIA].c[1].c) do if g.h==0x5875B5DC then local v={h=REG,s=0,c={},id=c<<32|0xBBBB0001,inv=LUCIA} table.insert(g.c,v) W.nodes[v.id]=v end end end
test("bought again before switching: the partner keeps it, but its mods aren't paid twice",function() shared() open_() sellReg() eq(W.bm,1000+PAY) shut() again(0x10) W.play=JASON frames(1500) eq(names(JASON),ALL)
  W.play=LUCIA open_() pick("Klose K17") ok(shows("$731"),logs()) shut() W.play=JASON open_() pick("Klose K17") ok(shows("$731"),logs()) shut() W.play=LUCIA open_() pick("Klose K17") tap("SPACE") tap("SPACE") frames(500) eq(W.bm,1000+PAY+731) shut() again(0x20) open_() pick("Klose K17") ok(shows("$731"),logs())
  tap("SPACE") tap("SPACE") frames(500) shut() W.play=JASON frames(1500) eq(names(JASON),"97E22C2F C8DB537A F2ABAE5D") end)
test("an older save: the bought gun is back, so it sells in full again",function() shared() local g=W.roots[LUCIA].c[1].c[2] local v=g.c[2] open_() sellReg() shut() table.insert(g.c,2,v) W.nodes[v.id]=v for _,p in ipairs(v.c) do W.nodes[p.id]=p end
  W.play=JASON frames(1500) eq(names(JASON),ALL) open_() pick("Klose K17") ok(shows("$1,931"),logs()) end)
test("the partner's guns can't be read: as before, only your own",function() shared({unreadable=true}) open_() pick("Klose K17") ok(shows("$806"),logs()) buy() W.play=JASON frames(1500) eq(names(JASON),ALL) end)
test("the guns they start with aren't shared",function() both() for _,q in pairs(W.roots) do for _,g in ipairs(q.c[1].c) do for _,v in ipairs(g.c) do if v.h==REG then W.nodes[v.id]=nil v.id=(v.id&~0xFFFFFFFF)|0xC336B7F2 W.nodes[v.id]=v end end end end
  open_() pick("Klose K17") tap("SPACE") frames(2) ok(drawn("Are you sure?") and not drawn("copy goes")) tap("SPACE") frames(500) shut() W.play=JASON frames(1500) eq(names(JASON),ALL) open_() ok(offered("Klose K17")) end)

-- the partner beside him: his copies go without switching
local function beside(o) o=o or {} shared(o) local n=fake.natives local vh=fake.mod_vh local pal=fake.vehicle("partner") W.pal,W.palHere,W.got=pal,true,{}
  local nb,mk,mn=vh.nearby,vh.model_key,vh.model_name local dead,car=n["ENTITY::IS_ENTITY_DEAD"],n["PED::IS_PED_IN_ANY_VEHICLE"] local isp=n["PED::IS_PED_A_PLAYER"]
  vh.nearby=function(k,p,r) local l=nb(k,p,r) if W.palHere and r>=30 then l[#l+1]=pal end return l end
  vh.model_key=function(x) if x==pal then return 0xFBF1DAE41545B75D end return mk(x) end vh.model_name=function(m) if m==0xFBF1DAE41545B75D then return "player_story000_01" end return mn and mn(m) or nil end
  n["ENTITY::IS_ENTITY_DEAD"]=function(e) if e==pal then return W.paldead==true end return dead and dead(e) or false end
  n["PED::IS_PED_IN_ANY_VEHICLE"]=function(e,...) if e==pal then return W.palcar==true end return car and car(e,...) or false end
  local other={[LUCIA]=JASON,[JASON]=LUCIA}
  n["INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED"]=function(p) if p==pal then return W.palinv or other[W.play] end return W.play end
  n["WEAPON::HAS_PED_GOT_WEAPON"]=function(p,h) return p==pal and W.got[h]==true end
  local q=n["WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID"] n["WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID"]=function(p,b,r) local was=W.play if p==pal then W.palremoves=(W.palremoves or 0)+1 W.play=other[was] end local x=q(p,b,r) W.play=was return x end end
local NOREG,NOSM="97E22C2F C8DB537A F2ABAE5D","97E22C2F 8926A49B C8DB537A"
test("partner beside: both kinds go without switching, his own stay",function() beside() open_() sellReg() pick("Killtelligence SM-69") tap("SPACE") tap("SPACE") frames(500) eq(names(JASON),ALL) shut() frames(1500) eq(names(JASON),"97E22C2F C8DB537A") eq(names(LUCIA),"97E22C2F C8DB537A") eq(W.palremoves,2) eq(W.pays,2) ok(not logs():find("ERROR",1,true),logs())
  local r=W.palremoves frames(1500) eq(W.palremoves,r) W.palHere=false W.play=JASON frames(1500) eq(names(JASON),"97E22C2F C8DB537A") end)
-- his locker: the store's two calls, by the inventory they're given; the hand goes with them
local function locked() local hold=0x5875B5DC W.palhand=hold local n=fake.natives
  local function entry(b) return W.nodes[(select(2,string.unpack("<i8i8",b.bytes:sub(1,16))))] end
  fake.natives_by_id[0x462AB879AFF3BBB1]=function(inv,b) local g=entry(b) eq(inv,JASON) eq(g.inv,JASON) if W.nolocker then return 0 end W.stored=(W.stored or 0)+1 W.got[g.h]=nil return 7 end
  fake.natives_by_id[0xD7510256C5C1AE15]=function(inv,b) local g=entry(b) eq(inv,JASON) W.taken=(W.taken or 0)+1 W.got[g.h]=true return 8 end
  n["WEAPON::GET_CURRENT_PED_WEAPON"]=function(p,b) put(b,0,string.pack("<I4",p==W.pal and W.palhand or 0x5595784F)) return true end
  n["WEAPON::SET_CURRENT_PED_WEAPON"]=function(p,h) if p==W.pal then W.palhand=h end end n["PED::IS_PED_IN_COMBAT"]=function(p) return p==W.pal and W.fight==true end end
test("partner beside: a gun of its own goes even when carried",function() beside() W.got={[0x3DB03763]=true} open_() pick("Killtelligence SM-69") tap("SPACE") tap("SPACE") frames(500) shut() frames(1500) eq(names(JASON),NOSM) end)
test("partner beside, holding one of several: by the locker and back out",function() beside() locked() W.got={[0x5875B5DC]=true} open_() sellReg() shut() frames(1500) eq(names(JASON),NOREG) eq(W.stored,1) eq(W.taken,1) ok(W.got[0x5875B5DC]) ok(not logs():find("ERROR",1,true),logs()) end)
test("partner beside, in a fight with one of several: after it",function() beside() locked() W.fight=true W.got={[0x5875B5DC]=true} open_() sellReg() shut() frames(1500) eq(names(JASON),ALL) eq(W.stored,nil) W.fight=false frames(1500) eq(names(JASON),NOREG) end)
test("partner beside, the locker refuses: he keeps it till the switch",function() beside() locked() W.nolocker=true W.got={[0x5875B5DC]=true} open_() sellReg() shut() frames(3000) eq(names(JASON),ALL) has("stays, ") W.palHere=false W.play=JASON W.got={} frames(1500) eq(names(JASON),NOREG) end)
test("partner beside, but in a car, dead or away: later, or at the switch",function() beside() W.palcar=true open_() sellReg() shut() frames(1500) eq(names(JASON),ALL) W.palcar=false W.paldead=true frames(1500) eq(names(JASON),ALL) W.paldead=false W.palHere=false frames(1500) eq(names(JASON),ALL) W.play=JASON frames(1500) eq(names(JASON),NOREG) end)
test("partner beside with an inventory that isn't the other one's: nothing",function() beside() W.palinv=0xD0000003-(1<<32) open_() sellReg() shut() frames(1500) eq(names(JASON),ALL) eq(W.palremoves,nil) end)
test("partner beside, the game keeps it: tried once, and again at the switch",function() beside() W.palHere=false open_() sellReg() shut() eq(names(JASON),ALL) local q=fake.natives["WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID"] local r=0 fake.natives["WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID"]=function() r=r+1 return 0 end
  W.palHere=true frames(4000) eq(r,1) eq(names(JASON),ALL) fake.natives["WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID"]=q W.palHere=false W.play=JASON frames(1500) eq(names(JASON),NOREG) end)
test("partner beside, an older save: nothing goes",function() beside() local g=W.roots[LUCIA].c[1].c[2] local v=g.c[2] W.palHere=false open_() sellReg() shut() table.insert(g.c,2,v) W.nodes[v.id]=v W.palHere=true frames(2000) eq(names(JASON),ALL) eq(W.palremoves,nil) end)

-- bought by each, minutes apart (ids of the KVGA-12 of Dec 30, 2026): two guns
local function apart() beside() for _,q in pairs(W.roots) do for _,g in ipairs(q.c[1].c) do for _,v in ipairs(g.c) do if v.h==REG then W.nodes[v.id]=nil v.id=(v.inv==LUCIA and 0x375C5648 or 0x37584C42)<<32|0x1F3D583C W.nodes[v.id]=v end end end end end
test("bought by each: two guns, each paid on its own, and nothing goes from the other",function() apart() open_() pick("Klose K17") ok(shows("$806"),logs()) tap("SPACE") frames(2) ok(not drawn("copy goes")) tap("SPACE") frames(500) eq(W.bm,1806) shut() frames(1500) eq(names(JASON),ALL) eq(W.palremoves,nil)
  W.palHere=false W.play=JASON frames(1500) eq(names(JASON),ALL) open_() pick("Klose K17") ok(shows("$1,856"),logs()) end)
