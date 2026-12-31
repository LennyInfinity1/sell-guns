// Makes the game build a real gun, with its parts, as its store and gun locker do. Build 1.0.2.1 only.
// How the game does it: read from a recording of its own menus. How a script outside the game's own can wait for the
// game's "create" tasks (the type token, the handle that holds the task): ViceHook, src/spawn.cpp (MIT).
#pragma once
#include <windows.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include "main.h"

// What's only of use when looking for a problem: written with details = 1 in the mod's config.ini.
inline bool g_details;
inline void detail(const char* text) { if (g_details) logLine(text); }

namespace gun {
struct Vec { float x, y, z, w; };
constexpr uint32_t kBuild = 1794606036;
constexpr size_t kImage = 0xB06D000, kPin = 0x381A110, kUnpin = 0x205D410, kArrayType = 0xABC4750;

template <class T> bool rd(uint64_t at, T* out, size_t n = sizeof(T)) { return at >= 0x10000 && memRead(reinterpret_cast<const void*>(at), out, n); }
inline uint64_t base() { return reinterpret_cast<uint64_t>(getGameBase()); }
inline bool inGame(uint64_t p) { return p >= base() && p < base() + kImage; }

inline const uint64_t* call(uint64_t id, const uint64_t* cells, int n) {
    nativeInit(id);
    for (int i = 0; i < n; i++) nativePush64(cells[i]);
    return nativeCall();
}
inline uint64_t bits(float f) { uint32_t u; memcpy(&u, &f, 4); return u; }
inline uint64_t bits(float a, float b) { return bits(a) | bits(b) << 32; }

// ---- the script program we run in, and its number for a type of task
#ifdef TEST
extern "C" __declspec(dllimport) uint64_t testBlock(int);
inline uint64_t blockAt(int slot) { return testBlock(slot); }
#else
inline uint64_t blockAt(int slot) {
    uint64_t slots, b = 0;
    __asm__("movq %%gs:0x58, %0" : "=r"(slots));
    return rd(slots + slot * 8, &b) ? b : 0;
}
#endif
inline int g_slot = -1;
inline uint64_t programVia(int slot) {
    const uint64_t block = blockAt(slot);
    uint64_t context, table, get, types;
    uint32_t count;
    if (!block || !rd(block + 0x1478, &context) || !context || !rd(context, &table) || !inGame(table) || !rd(table + 0x20, &get) || !inGame(get)) return 0;
    const uint64_t program = reinterpret_cast<uint64_t (*)(uint64_t)>(get)(context);
    return program && rd(program + 0x144, &count) && count && rd(program + 0x148, &types) && types ? program : 0;
}
inline uint64_t program() {
    if (g_slot >= 0) if (const uint64_t p = programVia(g_slot)) return p;
    for (int i = 0; i < 128; i++) if (const uint64_t p = programVia(i)) return g_slot = i, p;
    return 0;
}
inline uint32_t tokenOf(uint64_t type) {
    static uint64_t knownIn;
    static uint32_t known;
    const uint64_t p = program();
    if (p && p == knownIn) return known;
    uint64_t table;
    uint32_t count;
    if (!p || !rd(p + 0x148, &table) || !rd(p + 0x144, &count)) return 0;
    static uint8_t records[136 * 1024];
    for (uint32_t i = 0; i < count && i < 256; i++) {
        struct { uint64_t module, x; uint32_t first, end; } e;
        uint64_t at;
        if (!rd(table + i * 24ull, &e) || !rd(e.module + 0x30, &at) || !at || e.end <= e.first) continue;
        for (uint32_t k = e.first; k < e.end; k += 1024) {
            const uint32_t n = e.end - k < 1024 ? e.end - k : 1024;
            if (!rd(at + (k - e.first) * 136ull, records, n * 136)) break;
            for (uint32_t j = 0; j < n; j++) {
                uint64_t hash;
                memcpy(&hash, records + j * 136 + 0x10, 8);
                if (hash == type) return knownIn = p, known = k + j;
            }
        }
    }
    return 0;
}

// ---- a gun being made
struct Making { uint64_t holder[4] = {}, last[8] = {}; bool seen = false; int frames = 0; bool on = false; };
inline uint64_t held(uint32_t handle) {
    uint64_t block = g_slot >= 0 ? blockAt(g_slot) : 0, context, slots, v;
    uint32_t stride;
    if (!block || !rd(block + 0x1470, &context) || !rd(context + 0x1610, &slots) || !rd(context + 0x161C, &stride)) return 0;
    return rd(slots + (handle >> 4 & 0xFFFFFF) * uint64_t(stride), &v) ? v & 0x00FFFFFFFFFFFFFFull : 0;
}
// Why it can't, or null once the game is at it.
// KEY: the item is an inventory item (a WEAPONSPEC_..._DEFAULT); otherwise one of the ids the store and the locker build.
inline const char* start(Making* m, uint32_t item, bool key, Vec at) {
    if (m->on) return "one is being made already";
    if (getGameVersion() != kBuild) return "not game build 1.0.2.1";
    const uint32_t token = tokenOf(0x425FEA071C340970ull);
    if (!token) return "no task type for it in this script";
    // cells 0-17 are its options: which item, where, turned how, and two of the game's own flags
    uint64_t cells[20] = {};
    cells[2] = key ? uint64_t(item) : uint64_t(item) << 32;
    cells[8] = bits(at.x, at.y), cells[9] = bits(at.z);
    cells[12] = 1ull << 32;
    cells[19] = token;
    const uint64_t task = call(0x369B62E9F091CA37ull, cells, 20)[0];
    uint64_t look[8];
    if (!rd(task, look, sizeof look)) return "the game gave no task";
    *m = Making{};
    reinterpret_cast<void (*)(void*, void*)>(base() + kPin)(m->holder, reinterpret_cast<void*>(task));
    if (!uint32_t(m->holder[0])) return "the task can't be held";
    m->on = true;
    return nullptr;
}
// Each frame: 0 not yet, 1 made (OUT is it), -1 the game refused, -2 it never finished.
inline int poll(Making* m, Entity* out, int most) {
    uint64_t* q = m->last;
    m->seen = rd(held(uint32_t(m->holder[0])), q, 64);
    if (m->seen && (q[2] >> 16 & 0xFF) == 5) {
        reinterpret_cast<void (*)(void*, void*)>(base() + kUnpin)(m->holder, nullptr);   // only when it's done
        m->on = false;
        memcpy(static_cast<void*>(out), &q[5], sizeof *out);
        return q[4] || !(q[5] || q[6]) ? -1 : 1;
    }
    if (++m->frames < most) return 0;
    m->on = false;                                      // left held: letting go of one that runs breaks the game's memory
    return -2;
}

// ---- a gun that's there
inline const uint64_t* with(uint64_t native, Entity e, const uint64_t* rest, int n) {
    uint64_t cells[12];
    memcpy(cells, &e, 16);
    memcpy(cells + 2, rest, n * 8);
    return call(native, cells, n + 2);
}
inline bool parts(Entity e, const uint32_t* list, int n, bool add) {
    static uint64_t a[5 + 32];
    if (n < 1 || n > 60) return false;
    memset(a, 0, sizeof a);
    a[0] = base() + kArrayType, a[1] = uint64_t(n) << 32 | uint32_t(n), a[2] = 4, a[3] = 0x21;
    memcpy(a + 5, list, n * 4);
    uint64_t cells[3];
    memcpy(cells, &e, 16);
    cells[2] = reinterpret_cast<uint64_t>(a);
    return call(add ? 0x7EB4D8252084C7E1ull : 0x6F96CA1470CDD36Dull, cells, 3)[0] & 0xFF;
}
inline void settle(Entity e) {      // no collision, no gravity, seen from far: as the store sets its own
    const uint64_t none[3] = {}, far_[1] = {400};
    with(0xF6BAC47309907DF6ull, e, none, 3);
    with(0x5EF7C058F31248D7ull, e, none, 1);
    with(0x58378840A04BF80Full, e, far_, 1);
}
inline void place(Entity e, Vec at, Vec turn) {
    const uint64_t t[4] = {bits(turn.x, turn.y), bits(turn.z), 2, 0};
    const uint64_t p[6] = {bits(at.x, at.y), bits(at.z), 0, 0, 1, bits(-1.0f)};
    with(0x0121BBE16337CEB2ull, e, t, 4);
    with(0x8A3BB2FCB3507760ull, e, p, 6);
}
inline void remove(Entity* e) {
    const uint64_t cells[1] = {reinterpret_cast<uint64_t>(e)};
    call(0x78DD3D9C6CE6EBD9ull, cells, 1);
    *e = Entity{};
}
}  // namespace gun
