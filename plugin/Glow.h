// The gun's lights, put out again in every frame of the game. The game keeps such a light for one frame only, and with the
// menu up ViceHook's scripts miss some of them (22 of 450 in one log): each was a flash of dark. So the lights go out with
// the first call any of the game's scripts makes in a frame, or with ours, whichever comes first.
#pragma once
#include <atomic>
#include <mutex>
#include <string>
#include "GunModel.h"
#include "StoreLook.h"

namespace glow {
struct Cells { uint64_t* args; uint64_t* ret; int32_t argc, retc; };        // how the game hands a native its arguments
using Native = void (*)(Cells*);
struct Light { uint64_t cells[7]; };                    // DRAW_LIGHT_WITH_RANGE's arguments
inline std::mutex g_lock;                               // held for a copy only
constexpr int kMost = 192;
inline Light g_lights[kMost];
inline int g_count;
inline std::atomic<bool> g_on{false};
inline std::atomic<ULONGLONG> g_told{0};                // when the menu last said where they are
inline std::atomic<int> g_done{-1}, g_mine{-1};         // the last frame that has its lights; the last one our script was in
inline std::atomic<int> g_frames{0}, g_saved{0}, g_dark{0};
inline Native g_draw, g_frame;
// Everything about the gun that's seen. Ours holds it while it works; a call from the game's side only when it's free.
inline std::recursive_mutex g_stage;
inline void (*g_step)() = nullptr;                      // moves the gun on, once in every frame, just before its lights go out

// The game's own function for a native, in the build the addresses are of. It must carry the native's number in its code.
inline Native find(size_t at, uint64_t id) {
    uint8_t code[256];
    const uint8_t* p = static_cast<uint8_t*>(getGameBase()) + at;
    if (getGameVersion() != gun::kBuild || !memRead(p, code, sizeof code)) return nullptr;
    for (size_t i = 0; i + 8 <= sizeof code; i++) if (!memcmp(code + i, &id, 8)) return reinterpret_cast<Native>(const_cast<uint8_t*>(p));
    return nullptr;
}
// What the store does to the game's picture, held while the menu is up. The way ViceHook's timecycleVarSet does it
// (spawn.cpp), but here so that it too is there in every frame.
struct Row { int32_t place; float value, second; };
alignas(16) inline Row g_look[sizeof store::kLook / sizeof *store::kLook];     // the store's way to expose the picture
inline Row* g_speed;                                    // how fast the exposure follows, among those
inline std::atomic<bool> g_still{false};                // it stays as it is: no gun to go by, or one that is still fading in
alignas(16) inline uint8_t g_change[0x60];
using Push = void (*)(void*, float, int);
inline Push g_push;
// Script thread, once: where the game keeps each of them, and the change to list
inline void prepare() {
    int hits = 0, looks = 0;
    void* const push = patternFind("56 57 48 83 EC 38 C5 F8 29 74 24 20 C5 F8 57 C0 C5 F8 2E C1 77 61 8B 41 48 A8 40 75 5A 41 83 F8 FF 75 04 44 8B 41 50", &hits);
    const uint8_t* rows = nullptr;
    memRead(static_cast<uint8_t*>(getGameBase()) + 0xAB7ED20, &rows, 8);
    struct Named { int32_t place; uint32_t name; uint8_t rest[16]; } v;
    constexpr int kAll = sizeof store::kLook / sizeof *store::kLook;
    for (int i = 0; rows && i < 4096 && memRead(rows + i * 24, &v, 24) && v.place == i; i++)
        for (const store::Value& l : store::kLook) if (v.name == l.name && looks < kAll) {
            if (l.name == store::kSpeed) g_speed = &g_look[looks];
            g_look[looks++] = {i, l.value, l.value};
        }
    const auto put = [&](int at, auto value) { memcpy(g_change + at, &value, sizeof value); };
    put(0, int32_t(1)), put(4, int32_t(looks)), put(8, static_cast<Row*>(g_look)), put(0x48, uint32_t(4)), put(0x50, int32_t(13100)), put(0x54, int32_t(-1)), put(0x58, 1.0f);
    if (push && hits == 1 && looks) g_push = reinterpret_cast<Push>(push);
    detail(("SellGunsPay: the store's look: " + std::to_string(looks) + " of " + std::to_string(kAll) + " values known" + (g_push ? "" : ", but it can't be had here")).c_str());
}
inline int frameNow() {
    uint64_t ret[4] = {}, none[4] = {};
    Cells c{none, ret, 0, 1};
    g_frame(&c);
    return int(ret[0]);
}
// On whichever of the game's threads comes first in this frame. OURS: our own script, which may wait its turn.
inline void draw(bool ours) {
    if (!g_on.load(std::memory_order_relaxed) || GetTickCount64() - g_told > 1000) return;
    const int frame = frameNow();
    if (g_done == frame) return;
    std::unique_lock<std::recursive_mutex> stage(g_stage, std::defer_lock);
    if (ours) stage.lock();
    else if (!stage.try_lock()) return;                 // ours is at it, and draws when it's done
    if (!g_on) return;
    const int was = g_done.exchange(frame);
    if (was == frame) return;
    if (g_step) g_step();
    if (was >= 0) {
        g_frames++;
        if (frame - was > 1) g_dark += frame - was - 1;
        if (was != g_mine) g_saved++;                   // our script never came in that one
    }
    if (g_push) {
        if (g_speed) g_speed->value = g_speed->second = g_still ? 0.0f : store::kFollow;
        g_push(g_change, 1.0f, -1);
    }
    Light copy[kMost];
    int n;
    {
        std::lock_guard<std::mutex> l(g_lock);
        n = g_count;
        memcpy(copy, g_lights, sizeof(Light) * n);
    }
    for (int i = 0; i < n; i++) {
        uint64_t ret[4] = {};
        Cells c{copy[i].cells, ret, 7, 0};
        g_draw(&c);
    }
}
inline void onCall(uint64_t, const uint64_t*, int, const uint64_t*) { draw(false); }

// Script thread. False: this way can't be had, so the caller puts its lights out itself.
inline bool begin() {
    static int ready = -1;
    if (ready < 0) {
        g_draw = find(0x3C07A90, 0xF206D80B2D261FB3ull), g_frame = find(0x3E85700, 0x030EFF3E882056A7ull);
        ready = g_draw && g_frame && nativeWatch(0x1CF8044161B109EAull, onCall);        // IS_THREAD_EXIT_REQUESTED: 8 times a frame
        if (ready) nativeWatch(0x20D007B80AB8D37Full, onCall);                          // IS_SCREEN_FADED_OUT: 4 times
        if (ready) prepare();
        if (!ready) logLine("SellGunsPay: lights: only when our script runs, so they may flicker");
    }
    g_done = g_mine = -1, g_frames = g_saved = g_dark = 0, g_count = 0;
    return ready == 1;
}
inline void set(const Light* l, int n) {
    {
        std::lock_guard<std::mutex> k(g_lock);
        g_count = n < kMost ? n : kMost;
        if (g_count) memcpy(g_lights, l, sizeof(Light) * g_count);
    }
}
inline void tick() {                                    // our script, once a frame
    g_told = GetTickCount64(), g_on = true;
    g_mine = frameNow();
    draw(true);
}
inline void end() {
    std::lock_guard<std::recursive_mutex> stage(g_stage);
    if (!g_on.exchange(false)) return;
    char line[160];
    snprintf(line, sizeof line, "SellGunsPay: lights: %d frames, %d of them without our script, %d with no lights at all", g_frames.load(), g_saved.load(), g_dark.load());
    detail(line);
}
}  // namespace glow
