// The game's prompts in the world, such as "F SHOTGUNS" at a shelf, away while the menu is up. The store holds them back with
// a tag, but one that already showed can stay. So the options its scripts ask about are remembered, and those that exist are
// blocked while the menu is up and let go after, except the ones a script had blocked itself.
#pragma once
#include <algorithm>
#include <atomic>
#include <mutex>
#include <string>
#include <vector>
#include "GunModel.h"

namespace prompts {
struct Seen { std::atomic<int> option{0}; std::atomic<bool> theirs{false}; };       // theirs: blocked by the game's own scripts
constexpr int kSlots = 4096;                            // looked up by number, never by a lock: watchers run on the game's threads
inline Seen g_seen[kSlots];
inline std::atomic<int> g_count{0};
inline std::atomic<bool> g_on{false};
inline std::vector<int> g_blocked;
constexpr uint64_t kExists = 0xBF3072E0CFFAE89Eull, kBlock = 0x5960D85E51D7D4E1ull, kUnblock = 0x9D6986B2C94D16FDull;
inline Seen* slot(int option) {
    if (option <= 0) return nullptr;
    unsigned at = unsigned(option) * 2654435761u >> 20;
    for (int i = 0; i < 64; i++, at = (at + 1) % kSlots) {
        int is = g_seen[at].option;
        if (is == option) return &g_seen[at];
        if (!is && g_count < kSlots * 3 / 4) {
            if (g_seen[at].option.compare_exchange_strong(is, option)) { g_count++; return &g_seen[at]; }
            if (is == option) return &g_seen[at];
        }
    }
    return nullptr;
}
inline void asked(uint64_t, const uint64_t* args, int argc, const uint64_t*) { if (args && argc > 0) slot(int(args[0])); }
inline void made(uint64_t, const uint64_t*, int, const uint64_t* ret) { if (ret) slot(int(ret[0])); }
inline void blocks(uint64_t id, const uint64_t* args, int argc, const uint64_t*) {
    if (args && argc > 0) if (Seen* s = slot(int(args[0]))) s->theirs = id == kBlock;
}
inline void watch() {
    int n = 0;
    for (uint64_t id : {kExists, 0x1E2183CFA8476A5Bull, 0xE269CCAD7058F5EEull, 0x127634E91716C1A1ull, 0xBBCAC00C33D6CC3Cull}) n += nativeWatch(id, asked);
    for (uint64_t id : {0xA484B343073ABC02ull, 0x43248C3614268FBDull, 0x80354D9FD1E3C19Full, 0xE6BEECFBD2FD1986ull, 0xCA41C9B9C49CCCF3ull, 0xBBCCC7479BF59946ull}) n += nativeWatch(id, made);
    for (uint64_t id : {kBlock, kUnblock}) n += nativeWatch(id, blocks);
    if (n < 13 || g_details) logLine(("SellGunsPay: prompts: " + std::to_string(n) + " of 13 calls watched").c_str());
}
inline uint64_t ask(uint64_t native, int option) { const uint64_t a[1] = {uint32_t(option)}; return gun::call(native, a, 1)[0]; }
// Said every few frames while the menu is up: scripts make new ones
inline void away() {
    const bool first = !g_on.exchange(true);
    int known = 0;
    for (Seen& s : g_seen) {
        const int option = s.option;
        if (!option) continue;
        if (std::find(g_blocked.begin(), g_blocked.end(), option) != g_blocked.end()) { if (ask(kExists, option) & 0xFF) ask(kBlock, option); continue; }
        if (!(ask(kExists, option) & 0xFF)) continue;
        known++;
        if (s.theirs) continue;
        ask(kBlock, option);
        g_blocked.push_back(option);
    }
    if (first) detail(("SellGunsPay: prompts: " + std::to_string(g_count) + " seen, " + std::to_string(known) + " there now, " + std::to_string(g_blocked.size()) + " put away").c_str());
}
inline void back() {
    if (!g_on.exchange(false)) return;
    for (int option : g_blocked) {
        const Seen* s = slot(option);
        if ((ask(kExists, option) & 0xFF) && !(s && s->theirs)) ask(kUnblock, option);
    }
    g_blocked.clear();
    if (g_count > kSlots / 2) for (Seen& s : g_seen) s.option = 0, s.theirs = false, g_count = 0;       // mostly long gone
}
}  // namespace prompts
