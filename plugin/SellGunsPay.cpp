// SellGunsPay: pays for guns sold with the Lua mod "Sell guns". Lua mods can't add money, ViceHook plugins can.
// Money goes into BuckMe checking. When the game won't take it there, it goes into the wallet as cash.
//   sell_guns:balance {"id":N}             -> sell_guns:balance_is {"id","cash","buckme"}   (-1: can't be read)
//   sell_guns:pay     {"id":N,"amount":N}  -> sell_guns:paid {"id","ok","account","landed","cash","buckme"}
//   sell_guns:hide    {"id":N,"hashes":"C8DB537A 97E22C2F"} -> sell_guns:hiding {"id","guns","hooks"}
//     The game keeps a list of unlocks, apart from the inventory, and the loadout screen makes an unlocked gun again when
//     it's picked. While a sold gun is on this list, the game is told it isn't unlocked. Nothing in the save is changed.
//   sell_guns:view, sell_guns:model: the gun in 3D, see GunView.h
//   sell_guns:sound   {"id":N,"hashes":"nav"}  one of the store menu's sounds
#include "vicehook/gamepictures.h"
#include <windows.h>
#include <algorithm>
#include <atomic>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <string>

#include "main.h"
#include "GunView.h"

static HMODULE g_module;
enum Kind { kBalance, kPay, kHide, kPicture, kSound };
struct Request { long long id, amount; Kind kind; char hashes[700]; };
static Request g_queue[16];
static int g_count;
static long long g_done[32];  // ids already paid: one request is never paid twice
static int g_doneAt;
static const long long kMost = 1000000;  // far above any gun; a mistake in a script can't hand out more

static long long number(const char* json, const char* key) {
    char quoted[32];
    snprintf(quoted, sizeof quoted, "\"%s\"", key);
    const char* p = json ? strstr(json, quoted) : nullptr;
    if (!p) return -1;
    p += strlen(quoted);
    while (*p == ' ' || *p == ':') p++;
    return *p >= '0' && *p <= '9' ? strtoll(p, nullptr, 10) : -1;
}

// Handlers can't wait, so they only note the request. They run on the same thread as scriptMain.
static void onEvent(const char* name, const char* json, void*) {
    Request r{number(json, "id"), number(json, "amount"), kBalance, {}};
    if (!strcmp(name, "sell_guns:pay")) r.kind = kPay;
    if (!strcmp(name, "sell_guns:hide")) r.kind = kHide;
    if (!strcmp(name, "sell_guns:picture")) r.kind = kPicture;
    if (!strcmp(name, "sell_guns:sound")) r.kind = kSound;
    if (!strcmp(name, "sell_guns:press")) return keys::press(int(r.id), r.amount);
    if (!strcmp(name, "sell_guns:sharp")) { view::g_sharp = GetTickCount64() + 3000; return; }
    if (!strcmp(name, "sell_guns:details")) { g_details = r.id == 1; return; }
    if (!strcmp(name, "sell_guns:learn")) { view::g_learn = r.id == 1; return; }
    const char* p = json ? strstr(json, "\"hashes\"") : nullptr;
    p = p ? strchr(p + 8, ':') : nullptr;
    p = p ? strchr(p, '"') : nullptr;
    for (size_t i = 0; p && *++p && *p != '"' && i < sizeof r.hashes - 1; i++) r.hashes[i] = *p;
    if (!strcmp(name, "sell_guns:view")) return view::want(r.id, number(json, "x"), r.hashes);
    if (!strcmp(name, "sell_guns:model")) return view::wish(r.id, number(json, "zoom"), r.hashes);
    if (r.id >= 0 && g_count < 16) g_queue[g_count++] = r;
}

// ---- the store's pictures of guns ---------------------------------------------------------------------------------
// The game's gun pictures have a pink rim painted in. This reads one from the player's own game files, as ViceHook does
// (its reader is in the vicehook folder; it only reads), turns the pink dark grey and makes a picture of it for the menu.

static void unpink(uint32_t& pixel) {
    const int b = pixel & 255, g = pixel >> 8 & 255, r = pixel >> 16 & 255;
    const int pink = (r < b ? r : b) - g;                       // how far red and blue both are over green
    if (pink <= 6) return;
    const int w = pink >= 24 ? 256 : (pink - 6) * 256 / 18;     // all of it for a clear pink, less for a hint
    const int grey = (r * 30 + g * 59 + b * 11) * 55 / 10000;
    const auto mix = [&](int c) { return static_cast<uint32_t>((c * (256 - w) + grey * w) / 256); };
    pixel = (pixel & 0xFF000000u) | mix(r) << 16 | mix(g) << 8 | mix(b);
}

static bool openStore() {
    static ULONGLONG retry;
    if (ttpf::isOpen()) return true;
    if (GetTickCount64() < retry) return false;
    retry = GetTickCount64() + 30000;
    wchar_t mods[MAX_PATH] = L"";
    const DWORD n = GetModuleFileNameW(GetModuleHandleA("ViceHook.dll"), mods, MAX_PATH);
    wchar_t* slash = n && n < MAX_PATH ? wcsrchr(mods, L'\\') : nullptr;
    if (slash) *slash = 0; else mods[0] = 0;
    std::string why = "ttdb_ui.ttpf wasn't found";
    for (const auto& file : gamepic::storeCandidates(mods).files)
        if (ttpf::open(file.path, &why, {ttpf::name64("GRID_SML_L_VEH_EMERUS"), ttpf::name64("GRID_SML_L_VEH_FURIA"),
                                         ttpf::name64("GRID_SML_L_ANML_ALLIGATOR_AMERICAN")})) return true;
    logLine(("SellGunsPay: the game's pictures can't be read: " + why).c_str());
    return false;
}

static void picture(const Request& r) {
    ttpf::Picture pic;
    std::string why = "no pictures";
    int texture = -1;
    uint64_t key = 0;
    const bool named = !strncmp(r.hashes, "wpn_", 4);           // names to try, for a maker's logo; otherwise a key
    if (!named) key = strtoull(r.hashes, nullptr, 16);
    else if (openStore()) {
        const std::string all = r.hashes;
        for (size_t a = 0, b; a < all.size() && !key; a = b + 1) {
            b = std::min(all.find(' ', a), all.size());
            const uint64_t k = ttpf::name64(all.substr(a, b - a));
            if (b > a && ttpf::has(k)) key = k;
        }
    }
    if (key && openStore() && ttpf::decode(key, &pic, 1, &why) && pic.width > 0 && pic.width <= 2048 && pic.height > 0 && pic.height <= 2048) {
        // A logo counts by its shape only: in white, by its alpha, or by its brightness if it has none
        bool solid = true;
        for (uint32_t p : pic.bgra) if (p >> 24 < 250) { solid = false; break; }
        for (uint32_t& p : pic.bgra) {
            if (!named) unpink(p);
            else p = (solid ? ((p >> 16 & 255) * 54 + (p >> 8 & 255) * 183 + (p & 255) * 19) >> 8 : p >> 24) << 24 | 0xFFFFFF;
            const uint32_t a = p >> 24;                         // colours times alpha, as the overlay wants them
            const auto by = [&](int shift) { return ((p >> shift & 255) * a + 127) / 255 << shift; };
            p = a << 24 | by(16) | by(8) | by(0);
        }
        texture = createTextureFromPixels(pic.bgra.data(), pic.width, pic.height);
    }
    if (named && texture >= 0) detail(("SellGunsPay: logo " + std::string(r.hashes, strnlen(r.hashes, 40)) + ": " + std::to_string(pic.width) + " x " + std::to_string(pic.height)).c_str());
    if (texture < 0) logLine(("SellGunsPay: picture " + std::string(r.hashes, strnlen(r.hashes, named ? 40 : 16)) + ": " + why).c_str());
    char out[160];
    snprintf(out, sizeof out, "{\"id\":%lld,\"texture\":%d,\"w\":%d,\"h\":%d}", r.id, texture, pic.width, pic.height);
    eventEmit("sell_guns:picture_is", out);
}

// ---- sold guns ----------------------------------------------------------------------------------------------------
// Where the game answers "is this unlocked", build 1.0.2.1. Found by VISE (core/src/native_items.cpp), which hooks the
// same ones. A hook is only made when the first bytes are the ones expected.

static const int kGuns = 40;
static std::atomic<uint32_t> g_hidden[kGuns];
static bool hidden(uint32_t hash) {
    if (hash) for (auto& h : g_hidden) if (h.load(std::memory_order_relaxed) == hash) return true;
    return false;
}

typedef bool (*UnlockFn)(uint32_t hash, uint32_t arg);
static void* g_original[3];
template <int W> static bool unlockDetour(uint32_t hash, uint32_t arg) {
    const bool answer = reinterpret_cast<UnlockFn>(g_original[W])(hash, arg);
    if (!hidden(hash)) return answer;
    return false;
}
static const char* const kNames[3] = {"visible", "unlocked", "flag"};
static int g_hooks = -1;
static void hookUp() {
    if (g_hooks >= 0) return;
    static const uint8_t unlock[] = {0x56, 0x57, 0x48, 0x83, 0xEC, 0x28, 0x48, 0x8B, 0x3D};
    struct { uintptr_t at; void* detour; const uint8_t* bytes; int size; } const hooks[3] = {
        {0x044D2510, (void*)&unlockDetour<0>, unlock, sizeof unlock},
        {0x01500390, (void*)&unlockDetour<1>, unlock, sizeof unlock},
        {0x020F4290, (void*)&unlockDetour<2>, unlock, sizeof unlock}};
    g_hooks = 0;
    char* base = static_cast<char*>(getGameBase());
    for (int i = 0; base && i < 3; i++) {
        const int id = hookInstall(g_module, base + hooks[i].at, hooks[i].detour, &g_original[i], hooks[i].bytes, hooks[i].size);
        char line[120];
        snprintf(line, sizeof line, "SellGunsPay: hook %s %s", kNames[i], id > 0 ? "on" : "REFUSED");
        if (id <= 0 || g_details) logLine(line);
        if (id > 0) g_hooks++;
    }
}

static int readHashes(const char* text, uint32_t* out) {
    int n = 0;
    for (const char* p = text; *p && n < kGuns;) {
        char* end;
        const uint32_t h = static_cast<uint32_t>(strtoul(p, &end, 16));
        if (end == p) break;
        if (h) out[n++] = h;
        p = end;
    }
    return n;
}

static void hide(const Request& r) {
    uint32_t list[kGuns] = {};
    const int n = readHashes(r.hashes, list);
    if (n) hookUp();
    for (int i = 0; i < kGuns; i++) {
        if (g_hidden[i] == list[i]) continue;
        g_hidden[i] = list[i];
    }
    char out[120];
    snprintf(out, sizeof out, "{\"id\":%lld,\"guns\":%d,\"hooks\":%d}", r.id, n, g_hooks);
    eventEmit("sell_guns:hiding", out);
}

static void say(const char* format, long long a, long long b, long long c) {
    char line[200];
    snprintf(line, sizeof line, format, a, b, c);
    logLine(line);
}

static bool payInto(int which, long long amount, bool* landed) {
    const long long before = moneyGet(which);
    if (!moneyAdd(which, amount)) return false;
    *landed = false;
    for (int i = 0; i < 40 && !*landed; i++) {  // the game books it a moment later: 4 s at most
        WAIT(100);
        const long long now = moneyGet(which);
        *landed = before >= 0 && now - before >= amount;
    }
    say("SellGunsPay: account %lld, $%lld, landed %lld", which, amount, *landed);
    return true;
}

// ---- the store menu's sounds ---------------------------------------------------------------------------------------
// The game's own sounds, played as its scripts play them. How (the calls and their options): VISE, core/src/game_ui.cpp.

static uint32_t joaat(const char* s) {
    uint32_t h = 0;
    for (; *s; s++) h += static_cast<uint8_t>(*s >= 'A' && *s <= 'Z' ? *s + 32 : *s), h += h << 10, h ^= h >> 6;
    h += h << 3, h ^= h >> 11;
    return h + (h << 15);
}
static int call(uint64_t native, uint64_t a, uint64_t b = 0, uint64_t c = 0, int args = 1) {
    nativeInit(native);
    nativePush64(a);
    if (args > 1) nativePush64(b);
    if (args > 2) nativePush64(c);
    const uint64_t* ret = nativeCall();
    return ret ? static_cast<int>(ret[0]) : -1;
}
static int bankLoad(const char* name) { return call(0x75974C32670BA685ull, joaat(name), 0, 0, 2); }
static bool bankHas(int bank, const char* cue) { return call(0xD98399CEB2DD4D4Bull, uint32_t(bank), joaat(cue), 0, 2) & 0xFF; }
static void bankFree(int bank) { call(0x8CEF1452C8BFAFA2ull, uint32_t(bank)); }

struct Bank { const char* name; int id; };
struct Voice { int id; ULONGLONG since; };
struct Cue { const char* name; const char* bank; const char* cue; };
static Bank g_banks[6];
static Voice g_voices[16];
static int g_bankCount, g_voiceCount;
static ULONGLONG g_lastSound;

// Found in the running game (build 1.0.2.1): the first three in a trace of the store, the rest by trying names.
static const Cue kCues[] = {
    {"enter", "hud_shop_sounds", "enter"},          {"exit", "hud_shop_sounds", "exit"},
    {"purchase", "weapon_shop_purchase_soundset", "purchase_gun"},
    {"nav", "shop_menu_soundset", "nav_right"},     {"up", "shop_menu_soundset", "nav_up"},
    {"down", "shop_menu_soundset", "nav_down"},     {"tab", "shop_menu_soundset", "bumper_left"},
    {"select", "shop_menu_soundset", "select"},     {"back", "shop_menu_soundset", "back"},
};

static int bankOf(const char* name) {           // loaded once, kept until the menu has been silent for a while
    for (int i = 0; i < g_bankCount; i++) if (!strcmp(g_banks[i].name, name)) return g_banks[i].id;
    if (g_bankCount == 6) return -1;
    const int id = bankLoad(name);
    if (id >= 0) g_banks[g_bankCount++] = {name, id};
    return id;
}
static void voiceEnd(int i) {
    call(0x39C7B1995522E6E6ull, uint32_t(g_voices[i].id), 0, 0, 2);
    call(0x06400395719392FDull, uint32_t(g_voices[i].id));
    g_voices[i] = g_voices[--g_voiceCount];
}
static void sound(const Request& r) {
    static int said;
    g_lastSound = GetTickCount64();
    for (const Cue& role : kCues) {
        if (strcmp(role.name, r.hashes)) continue;
        const int bank = bankOf(role.bank);
        if (bank < 0 || !bankHas(bank, role.cue)) {
            if (said++ < 8) logLine((std::string("SellGunsPay: no sound ") + role.cue + " in " + role.bank).c_str());
            return;
        }
        // CREATE and PLAY each read a struct of options; the game leaves all but one at 0. PLAY's has to start 8 past a multiple of 16.
        alignas(16) uint64_t create[12] = {}, play[12] = {};
        create[3] = 2;
        const int id = call(0xEA8BDD2E7DA931BAull, uint32_t(bank), joaat(role.cue), reinterpret_cast<uint64_t>(create), 3);
        if (id < 0) return;
        call(0x7D02B81E75B54F63ull, uint32_t(id));
        call(0x8EC3AB43B3C128B2ull, uint32_t(id), reinterpret_cast<uint64_t>(play + 1), 0, 2);
        if (g_voiceCount == 16) voiceEnd(0);
        g_voices[g_voiceCount++] = {id, g_lastSound};
        return;
    }
}
static void tickSounds() {
    const ULONGLONG now = GetTickCount64();
    for (int i = g_voiceCount - 1; i >= 0; i--) {
        const ULONGLONG age = now - g_voices[i].since;      // it doesn't count as playing in its first moments
        if (age > 8000 || (age > 300 && !(call(0xCC76678D9B79D22Dull, uint32_t(g_voices[i].id)) & 0xFF))) voiceEnd(i);
    }
    if (g_bankCount && !g_voiceCount && now - g_lastSound > 30000)
        while (g_bankCount) bankFree(g_banks[--g_bankCount].id);
}

static void handle(const Request& r) {
    char out[240];
    if (r.kind == kHide) return hide(r);
    if (r.kind == kPicture) return picture(r);
    if (r.kind == kSound) return sound(r);
    if (r.kind == kBalance) {
        snprintf(out, sizeof out, "{\"id\":%lld,\"cash\":%lld,\"buckme\":%lld}", r.id,
                 (long long)moneyGet(VH_MONEY_WALLET), (long long)moneyGet(VH_MONEY_CHECKING));
        eventEmit("sell_guns:balance_is", out);
        return;
    }
    for (long long d : g_done) if (d == r.id) return;
    bool ok = false, landed = false;
    const char* account = "none";
    if (r.amount > 0 && r.amount <= kMost) {
        g_done[g_doneAt++ % 32] = r.id;
        if (payInto(VH_MONEY_CHECKING, r.amount, &landed)) ok = true, account = "buckme";
        else if (payInto(VH_MONEY_WALLET, r.amount, &landed)) ok = true, account = "cash";
    }
    snprintf(out, sizeof out, "{\"id\":%lld,\"ok\":%s,\"account\":\"%s\",\"landed\":%s,\"cash\":%lld,\"buckme\":%lld}", r.id,
             ok ? "true" : "false", account, landed ? "true" : "false", (long long)moneyGet(VH_MONEY_WALLET),
             (long long)moneyGet(VH_MONEY_CHECKING));
    eventEmit("sell_guns:paid", out);
}

static void scriptMain() {
    eventSubscribe(g_module, "sell_guns:balance", onEvent, nullptr);
    eventSubscribe(g_module, "sell_guns:pay", onEvent, nullptr);
    eventSubscribe(g_module, "sell_guns:hide", onEvent, nullptr);
    eventSubscribe(g_module, "sell_guns:picture", onEvent, nullptr);
    eventSubscribe(g_module, "sell_guns:sound", onEvent, nullptr);
    eventSubscribe(g_module, "sell_guns:view", onEvent, nullptr);
    eventSubscribe(g_module, "sell_guns:model", onEvent, nullptr);
    eventSubscribe(g_module, "sell_guns:learn", onEvent, nullptr);
    eventSubscribe(g_module, "sell_guns:sharp", onEvent, nullptr);
    eventSubscribe(g_module, "sell_guns:press", onEvent, nullptr);
    eventSubscribe(g_module, "sell_guns:details", onEvent, nullptr);
    logLine("SellGunsPay 1.13.0 ready");
    for (;;) {
        while (g_count > 0) {
            const Request r = g_queue[0];
            memmove(g_queue, g_queue + 1, sizeof(Request) * --g_count);
            handle(r);
        }
        tickSounds();
        WAIT(0);
    }
}

BOOL APIENTRY DllMain(HMODULE module, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) {
        g_module = module;
        scriptRegister(module, scriptMain);
        scriptRegister(module, view::scriptMain);
    } else if (reason == DLL_PROCESS_DETACH) {
        view::mouse(false);
        keys::drop();
        scriptUnregister(module);
    }
    return TRUE;
}
