// The gun in 3D behind the sell menu, turned with the mouse, in front of the store's own dark, blurred background.
// What the game's store does for it (the effect, the mask the gun is in, the shop's lights): read from a recording of it.
//   sell_guns:view  {"id":1,"x":1225,"hashes":"camera x y z turn"} while the menu is up (said again and again), {"id":0} when it closes -> sell_guns:view_is {"on"}
//   sell_guns:model {"id":N,"zoom":28,"hashes":"25DF60B3 +8926A49B -82896332"}  the model, parts to put on and to take off
//                   -> sell_guns:model_is {"id":N,"ok":true|false}; no hashes: none
#pragma once
#include <algorithm>
#include <atomic>
#include <cmath>
#include <string>
#include "GunModel.h"
#include "Glow.h"
#include "Keys.h"
#include "Lock.h"
#include "Prompts.h"

namespace view {
inline void say(const std::string& s) { logLine(("SellGunsPay: " + s).c_str()); }       // a problem
inline void tell(const std::string& s) { if (g_details) say(s); }                      // a step

// ---- the mouse: from one position to the next, as Windows hands them to a hook. Where the cursor "is" comes in other units
// when Windows scales the screen. The cursor is put back in the middle before it reaches an edge.
inline std::atomic<int> g_dx{0}, g_dy{0}, g_went{0};
inline std::atomic<bool> g_fresh{true};
inline std::atomic<DWORD> g_thread{0};
inline LRESULT CALLBACK onMouse(int code, WPARAM what, LPARAM data) {
    static POINT was;
    if (code == HC_ACTION && what == WM_MOUSEMOVE) {
        const MSLLHOOKSTRUCT* m = reinterpret_cast<const MSLLHOOKSTRUCT*>(data);
        const int dx = m->pt.x - was.x, dy = m->pt.y - was.y;
        const bool fresh = g_fresh.exchange(false);
        was = m->pt;
        if (!fresh && !(m->flags & LLMHF_INJECTED) && abs(dx) <= 250 && abs(dy) <= 250) g_dx += dx, g_dy += dy, g_went += abs(dx) + abs(dy);
    }
    return CallNextHookEx(nullptr, code, what, data);
}
inline DWORD WINAPI mouseThread(void*) {
    const HHOOK hook = SetWindowsHookExA(WH_MOUSE_LL, onMouse, GetModuleHandleA(nullptr), 0);
    MSG msg;
    while (GetMessageA(&msg, nullptr, 0, 0) > 0) {}
    if (hook) UnhookWindowsHookEx(hook);
    return 0;
}
inline void mouse(bool on) {
    if (on && !g_thread) {
        DWORD id = 0;
        g_dx = g_dy = 0, g_went = 1000, g_fresh = true;
        if (const HANDLE t = CreateThread(nullptr, 0, mouseThread, nullptr, 0, &id)) CloseHandle(t), g_thread = id;
    } else if (!on && g_thread) PostThreadMessageA(g_thread.exchange(0), WM_QUIT, 0, 0);
}
inline void centre() {
    if (g_went < 250) return;
    RECT box = {};
    DWORD owner = 0;
    GetWindowThreadProcessId(GetForegroundWindow(), &owner);
    if (owner != GetCurrentProcessId() || !GetClipCursor(&box)) return;
    g_went = 0, g_fresh = true;
    SetCursorPos((box.left + box.right) / 2, (box.top + box.bottom) / 2);
}

// ---- what the menu asked for (events come on the script thread)
struct Wish { long long id = 0; float zoom = 28; uint32_t model = 0, add[60] = {}, off[16] = {}; int adds = 0, offs = 0; };
inline Wish g_wish;
inline bool g_new, g_wanted;
inline ULONGLONG g_heard;
// Where the shop's own lamp for this is, over the spot where the store's camera looks: {camera x, y, z, turned}
struct Spot { bool known = false; float x = 0, y = 0, z = 0, turn = 0; };
inline Spot g_spot;
inline float g_across = 1225;                            // where its middle goes, in pixels of a 2560x1440 screen
inline void want(long long id, long long x, const char* spot) {
    Spot p;
    if (sscanf(spot, "%f %f %f %f", &p.x, &p.y, &p.z, &p.turn) == 4) p.known = true;
    if (!g_wanted) g_spot = p;
    g_wanted = id == 1, g_heard = GetTickCount64();
    if (x > 0 && x < 2560) g_across = float(x);
}
inline void wish(long long id, long long zoom, const char* p) {
    Wish w;
    w.id = id;
    if (zoom >= 10 && zoom <= 60) w.zoom = float(zoom);
    while (*p) {
        while (*p == ' ') p++;
        const char sign = *p == '+' || *p == '-' ? *p++ : 0;
        char* end;
        const uint32_t h = static_cast<uint32_t>(strtoul(p, &end, 16));
        if (end == p) break;
        p = end;
        if (!sign) w.model = h;
        else if (sign == '+' && w.adds < 60) w.add[w.adds++] = h;
        else if (sign == '-' && w.offs < 16) w.off[w.offs++] = h;
    }
    g_wish = w, g_new = true;
}

// ---- the game's effect
constexpr uint32_t kDark = 0x6F9D18D6, kDarkStart = 0xFBEFECFB, kLights = 0x1539CF0A, kLightsMenu = 0xCAFC2863, kLightsShop = 0x2A8F5E5F;
inline uint64_t one(uint64_t native, uint64_t a) { return gun::call(native, &a, 1)[0]; }
inline void effect(uint32_t which, bool on) {
    if (on) one(0x4750A74C6472A2B3ull, which);
    else if (one(0x651F95D81107C58Aull, which) & 0xFF) one(0x0A91EC79125A3413ull, which);
}
inline void lights(uint32_t state) {
    const uint64_t a[2] = {kLights, state};
    gun::call(0xD8D86CF6ABAE9BD1ull, a, 2);
}
inline uint32_t lightsNow() { return uint32_t(one(0xC15ACC90F5FD6D94ull, kLights)); }
// The rest of what the store does around its menu: a camera mode for scripted scenes, and a tag that holds back other
// scripts, the ones with a prompt at each shelf among them (ViceHook's native-names.json: VI_ACTIVATE_BLOCKING_TAG).
constexpr uint32_t kMenuTag = 0x203D21C5;
inline void scene(bool on) { one(0xB1C4929E3F0CECF8ull, on); }
inline bool tag(bool on) { return uint32_t(one(on ? 0xA2BD4F18E965537Bull : 0xEB6E2CA502645108ull, kMenuTag)) != 0; }
inline bool g_sceneOn, g_lightsOn;
// The calls that move the gun, straight to the game's own functions, so that they can be made in every frame: ViceHook's
// scripts miss about one in five while the menu is up, and each of those was a small stop.
struct Direct { uint64_t id; size_t at; glow::Native f; };
inline Direct g_direct[] = {{0x0121BBE16337CEB2ull, 0x3C14D00, nullptr}, {0x8A3BB2FCB3507760ull, 0x3CD7220, nullptr}, {0x77262BD6D89991A6ull, 0x3CD6640, nullptr},
    {0xE2618458F20896D4ull, 0x3C12E30, nullptr}, {0xB88626548BB4610Bull, 0x3C11D20, nullptr}, {0xCAC3F6CA6A721426ull, 0x3C04770, nullptr}, {0x800ACB87A9587917ull, 0x3C10F60, nullptr}};
inline int g_isDirect = -1;                             // 1: all of them are where they should be
inline bool direct() {
    if (g_isDirect < 0) {
        g_isDirect = 1;
        for (Direct& d : g_direct) if (!(d.f = glow::find(d.at, d.id))) g_isDirect = 0;
        if (!g_isDirect) say("the gun only moves when our script runs");
    }
    return g_isDirect == 1;
}
inline void go(uint64_t native, const uint64_t* cells, int n) {
    if (g_isDirect == 1) for (const Direct& d : g_direct) if (d.id == native) {
        uint64_t args[12] = {}, ret[4] = {};
        memcpy(args, cells, n * 8);
        glow::Cells c{args, ret, n, 0};
        return d.f(&c);
    }
    gun::call(native, cells, n);
}
inline void go(uint64_t native, Entity e, const uint64_t* rest, int n) {
    uint64_t cells[12];
    memcpy(cells, &e, 16);
    if (n) memcpy(cells + 2, rest, n * 8);
    go(native, cells, n + 2);
}
inline double clockMs() {                               // GetTickCount64 only moves every 16 ms, longer than some frames
    static double per;
    LARGE_INTEGER t;
    if (per == 0) QueryPerformanceFrequency(&t), per = 1000.0 / double(t.QuadPart);
    QueryPerformanceCounter(&t);
    return double(t.QuadPart) * per;
}
inline void mask(Entity e, float how) {                 // seen as it is, in front of the dark; less than 1: partly as dark and blurred as the rest
    const uint64_t a[2] = {5, gun::bits(how)};
    go(0xCAC3F6CA6A721426ull, e, a, 2);
}

// Our own lights, placed from the gun's middle as the camera sees it, in metres: to the right, away from the camera, up.
// Set by eye in the game (Dec 28, 2026). One with a size is a row or a field of small lights that share its strength.
struct Lamp { float right, away, up, strength, wide, deep, tall; };
constexpr int kLamps = 3, kMostPoints = 48;
inline constexpr Lamp kLight[kLamps] = {{0.088f, -0.3f, 0.643f, 33304, 4, 0, 0}, {-2.196f, 1.9f, -0.406f, 7008, 0, 0, 0}, {-0.409f, -1.1f, -0.531f, 1083, 0, 0, 0}};
// Where its small lights are, from the gun's middle: one every 10 cm along its two longest sides,
// further apart when that would be too many
inline int points(const Lamp& l, gun::Vec* out) {
    const float size[3] = {l.wide, l.deep, l.tall};
    int first = 0;
    for (int i = 1; i < 3; i++) if (size[i] > size[first]) first = i;
    int second = first == 0 ? 1 : 0;
    for (int i = 0; i < 3; i++) if (i != first && size[i] > size[second]) second = i;
    int na = 1, nb = 1;
    for (float gap = 0.1f; gap < 10; gap *= 1.04f) {
        const auto many = [&](float f) { return f < 0.05f ? 1 : std::max(2, int(std::ceil(f / gap))); };
        na = many(size[first]), nb = many(size[second]);
        if (na * nb <= kMostPoints) break;
    }
    int n = 0;
    for (int i = 0; i < na; i++) for (int k = 0; k < nb; k++) {
        float at[3] = {l.right, l.away, l.up};
        at[first] += size[first] * ((i + 0.5f) / na - 0.5f), at[second] += size[second] * ((k + 0.5f) / nb - 0.5f);
        out[n++] = {at[0], at[1], at[2], 0};            // right, away, up
    }
    return n;
}
constexpr float kReach = 1.03f;                         // times that, for all of them
// How far it shines: far enough that one high up still reaches the gun, for the further away, the more parallel its light
inline float reach(const Lamp& l) {
    const float off = l.right * l.right + l.away * l.away + l.up * l.up, half = (l.wide * l.wide + l.deep * l.deep + l.tall * l.tall) / 4;
    return kReach * std::fmax(std::fmax(4.0f, 2 * std::sqrt(off)), 1.3f * std::sqrt(off + half));     // its far ends reach it too
}
constexpr float kCool = 0.07f;
constexpr float kStronger = 1.81f;                      // how strong the store's dark, blurred background is; it leaves the gun alone
inline glow::Light light(gun::Vec at, float range, float strength) {
    const auto part = [](float f) { return uint64_t(std::fmin(std::fmax(f, 0.0f), 1.0f) * 255); };
    return {{gun::bits(at.x, at.y), gun::bits(at.z), part(1 - kCool), part(1 - kCool * 0.35f), part(1 + kCool), gun::bits(range), gun::bits(strength)}};
}
// How big a finished gun is, around its own origin. False when the game doesn't say anything sensible.
struct Box { gun::Vec low, high; };
inline bool measure(Entity e, Box* b) {
    alignas(16) float out[2][8] = {};
    const uint64_t a[2] = {reinterpret_cast<uint64_t>(out[0]), reinterpret_cast<uint64_t>(out[1])};
    gun::with(0x5BEB396E809C3855ull, e, a, 2);          // the entity's bounding box
    b->low = {out[0][0], out[0][1], out[0][2], 0}, b->high = {out[1][0], out[1][1], out[1][2], 0};
    float most = 0;
    for (int i = 0; i < 3; i++) {
        const float size = out[1][i] - out[0][i];
        if (!(size >= 0 && size < 4 && std::fabs(out[0][i]) < 4)) return false;
        most = std::fmax(most, size);
    }
    return most > 0.03f;
}
// A point of the gun turned as the game turns it: around y, then x, then z
inline gun::Vec turned(gun::Vec v, gun::Vec t) {
    float c = std::cos(t.y), n = std::sin(t.y);
    v = {v.x * c + v.z * n, v.y, -v.x * n + v.z * c, 0};
    c = std::cos(t.x), n = std::sin(t.x);
    v = {v.x, v.y * c - v.z * n, v.y * n + v.z * c, 0};
    c = std::cos(t.z), n = std::sin(t.z);
    return {v.x * c - v.y * n, v.x * n + v.y * c, v.z, 0};
}

// Goes over to a new value by itself, gathering speed as gently as it slows down. Every change of the goal is a move of its
// own on top of those still going, so one that comes halfway makes no jolt either.
inline float g_glide = 850;                             // milliseconds from one gun's size to the next
struct Glide {
    struct Part { float by, t; };
    static constexpr int kMost = 32;
    Part part[kMost];
    int n = 0;
    float to = 0;
    void snap(float v) { to = v, n = 0; }
    float go(float goal, float passed) {
        if (goal != to) {
            if (n == kMost) { for (int i = 1; i < n; i++) part[i - 1] = part[i]; n--; }     // the oldest is all but there
            part[n++] = {goal - to, 0}, to = goal;
        }
        float v = to;
        int left = 0;
        for (int i = 0; i < n; i++) {
            Part p = part[i];
            p.t += passed / g_glide;
            if (p.t >= 1) continue;
            v -= p.by * (1 - p.t * p.t * p.t * (10 + p.t * (6 * p.t - 15)));
            part[left++] = p;
        }
        n = left;
        return v;
    }
};

struct Stage {
    gun::Vec middle{};                                  // of the gun's box
    gun::Vec middleNow{};                               // it follows slowly, should the box still change once the gun is seen
    int age = 0;                                        // frames since the gun was built
    Entity next{};                                      // built, but not seen yet: its mods are still coming
    bool waits = false, ready = false;                  // ready: its mods are on
    Wish nextWish;
    int waited = 0, still = 0;
    float fade = 0;                                     // of the gun that is seen, 0 to 1
    int alpha = 0;                                      // the last one it was given
    double clock = 0, beat = 16;                        // when it last moved, and how long its frames take
    bool didPan = false, didReset = false;              // to be told
    bool masked = false;                                // it's in the mask
    bool framed = false;                                // a gun has been seen since the menu opened, so the next one keeps the view
    float right = 0, up = 0, rightNow = 0, upNow = 0;   // how far it was dragged from the middle, in halves of the screen's height at the gun's usual zoom
    Glide size, mid[3];                                 // the usual zoom as the logarithm of halfAt, so in and out look alike; the middle
    float usualNow = 28, nearNow = 1;                   // the zoom is these two multiplied: the gun's own, and how much closer he went
    bool held = false, dragged = false, skip = false;   // the left button
    float wentHeld = 0;                                 // how far the mouse went since it was last pressed
    ULONGLONG pressedAt = 0;
    bool leaves = false;                                // it goes, with nothing after it
    Box box{};
    float usual = 28, across = 0;
    bool on = false;
    int step = 0, camera = 0;
    gun::Vec eye{}, look{}, home{};
    float homeTurn = 0;
    Entity gun{};
    bool there = false;
    gun::Making making;
    Wish shown, being;
    float round = 0, tilt = 0, zoom = 28, roundNow = 0, tiltNow = 0, zoomNow = 28;
    int wheel = 0;
    bool rolls = false, steady = false;
};
inline Stage s;

inline void answer(long long id, bool ok) {
    char out[80];
    snprintf(out, sizeof out, "{\"id\":%lld,\"ok\":%s}", id, ok ? "true" : "false");
    eventEmit("sell_guns:model_is", out);
}
inline void clearGun() {
    if (!s.there) return;
    Entity e = s.gun;
    gun::with(0x800ACB87A9587917ull, e, nullptr, 0);    // out of the mask first
    gun::remove(&e);
    s.there = false;
}
// It goes into the dark first, by way of the mask, and only then does it turn transparent: what's behind it is sharp and
// bright wherever the mask is, so a gun that's in the mask can't be seen through.
inline float g_fadeIn = 330, g_fadeOut = 230, g_split = 0.35f;     // milliseconds, and how much of that is for the transparency
constexpr float kRound = -0.3f, kTilt = -0.15f;         // how a gun is shown at first
inline void did(const char* what) {
    char out[60];
    snprintf(out, sizeof out, "{\"what\":\"%s\"}", what);
    eventEmit("sell_guns:did", out);
}
inline void see(Entity e, float how) {
    const int now = int(how * 255 + 0.5f);
    if (now >= 255) { if (s.alpha != 255) go(0xB88626548BB4610Bull, e, nullptr, 0), s.alpha = 255; return; }        // RESET_ENTITY_ALPHA
    const uint64_t a[2] = {uint32_t(now), 0};
    go(0xE2618458F20896D4ull, e, a, 2);                 // SET_ENTITY_ALPHA
    s.alpha = now;
}
inline void show(Entity e, float fade) {                // once a frame
    fade = fade * fade * (3 - 2 * fade);
    const float dark = (fade - g_split) / (1 - g_split);
    see(e, g_split > 0 ? std::fmin(1.0f, fade / g_split) : 1.0f);
    if (dark > 0.004f) mask(e, std::fmin(1.0f, dark)), s.masked = true;
    else if (s.masked) go(0x800ACB87A9587917ull, e, nullptr, 0), s.masked = false;
}
inline float halfAt(float zoom) { return std::tan(zoom * 0.00872665f) * 1.08f; }    // metres from the middle of the screen to its top, where the gun is
// Turned by A around the up, by T around the way to the right, by R around the gun's own up: as the game's angles
inline gun::Vec angles(float a, float t, float r, float roll) {
    const auto go = [&](gun::Vec v) { return turned(turned(turned(v, {0, roll, 0, 0}), {0, 0, r, 0}), {t, 0, a, 0}); };
    const gun::Vec x = go({1, 0, 0, 0}), y = go({0, 1, 0, 0}), z = go({0, 0, 1, 0});
    return {std::asin(std::fmin(std::fmax(y.z, -1.0f), 1.0f)), std::atan2(-x.z, z.z), std::atan2(-y.x, y.y), 0};
}
inline void clearNext() {
    if (s.waits) gun::remove(&s.next);
    s.waits = false;
}
// The box each gun had in the end, with its mods, so the next time it's right from the start
struct Known { uint32_t key; Box box; };
inline std::vector<Known> g_boxes;
inline uint32_t keyOf(const Wish& w) {
    uint32_t h = 2166136261u;
    const auto mix = [&](uint32_t v) { h = (h ^ v) * 16777619u, h ^= h >> 15; };
    mix(w.model);
    for (int i = 0; i < w.adds; i++) mix(w.add[i]);
    mix(0);
    for (int i = 0; i < w.offs; i++) mix(w.off[i]);
    return h;
}
inline Known* knownBox(uint32_t key) {
    for (Known& k : g_boxes) if (k.key == key) return &k;
    return nullptr;
}
inline float apart(const Box& a, const Box& b) {
    const float d[6] = {a.low.x - b.low.x, a.low.y - b.low.y, a.low.z - b.low.z, a.high.x - b.high.x, a.high.y - b.high.y, a.high.z - b.high.z};
    float most = 0;
    for (float f : d) most = std::fmax(most, std::fabs(f));
    return most;
}
inline gun::Vec middleOf(const Box& b) { return {(b.low.x + b.high.x) / 2, (b.low.y + b.high.y) / 2, (b.low.z + b.high.z) / 2, 0}; }
// As wide as half the screen, but small ones stay small (handguns less so)
inline float zoomOf(const Box& b, float asked) {
    const float longest = std::fmax(std::fmax(b.high.x - b.low.x, b.high.y - b.low.y), (b.high.z - b.low.z) * 1.7f);
    return std::fmin(std::fmax(2 * std::atan(longest / 0.5f / 1.7778f / 2 / 1.08f) * 57.29578f, asked < 20 ? 19.7f : 26.0f), 50.0f);
}
// The waiting gun takes the place of the one that's seen
inline void showNext(const Box* b, bool remembered) {
    clearGun();
    s.gun = s.next, s.there = true, s.waits = false, s.shown = s.nextWish, s.age = 0, s.fade = 0, s.leaves = s.masked = false, s.alpha = 0;
    // it's turned, dragged and zoomed as the one before; the view goes over to its size
    const float nearer = s.framed ? s.zoom / s.usual : 1;
    s.usual = b ? zoomOf(*b, s.shown.zoom) : s.shown.zoom;
    s.zoom = s.usual * nearer;
    if (!s.framed) s.size.snap(std::log(halfAt(s.usual))), s.zoomNow = s.usualNow = s.usual, s.nearNow = 1, s.framed = true;
    s.middle = s.middleNow = b ? middleOf(*b) : gun::Vec{};
    s.mid[0].snap(s.middle.x), s.mid[1].snap(s.middle.y), s.mid[2].snap(s.middle.z);
    char line[120];
    snprintf(line, sizeof line, "model %08X seen after %d frames%s, zoom %.1f", s.shown.model, s.waited, remembered ? ", its size was known" : "", s.usual);
    tell(line);
}
inline void dropCamera(int camera) {
    const uint64_t gone[2] = {uint32_t(camera), 0};
    gun::call(0x2802AEBAB1981F49ull, gone, 2);
}
// 0: where the player's camera was, 1: the store's own spot, if known
inline bool stand(int place) {
    gun::Vec at = s.home;
    float turn = s.homeTurn;
    if (place == 1) at = {g_spot.x, g_spot.y, g_spot.z, 0}, turn = g_spot.turn;
    const uint64_t c[8] = {0x019286A9, gun::bits(at.x, at.y), gun::bits(at.z), gun::bits(0, 0), gun::bits(turn), gun::bits(s.zoomNow), 1, 2};
    const int made = int(gun::call(0xD81D29F467466460ull, c, 8)[0]);
    if (made <= 0) return false;
    const uint64_t active[2] = {uint32_t(made), 1};
    gun::call(0x9EC7FF3778D6A435ull, active, 2);
    if (s.camera > 0) dropCamera(s.camera);
    s.camera = made, s.eye = at, s.look.z = turn;
    return true;
}
inline void strength(float a) {
    const uint64_t v[2] = {kDark, gun::bits(a)};
    gun::call(0xA4D48DB9354B22D2ull, v, 2);             // _SET_ANIMPOSTFX_STRENGTH
}
// The pin of his waypoint shows through everything, so it's off while the menu is up and set again after.
inline void waypoint(bool back) {
    static bool taken;
    static gun::Vec at;
    if (!back) {
        if (taken || !(gun::call(0x3954A11BDFD4E440ull, nullptr, 0)[0] & 0xFF)) return;     // IS_WAYPOINT_ACTIVE
        memcpy(&at, gun::call(0x3C0878C4D64CF2F8ull, nullptr, 0), 16);                      // _GET_WAYPOINT_COORDS
        if (!std::isfinite(at.x) || !std::isfinite(at.y) || !std::isfinite(at.z) || std::fabs(at.x) + std::fabs(at.y) < 1) return;
        gun::call(0xFDF2CBC60573BE17ull, nullptr, 0);   // SET_WAYPOINT_OFF
        taken = true;
    } else {
        if (!taken) return;
        const uint64_t a[4] = {gun::bits(at.x), gun::bits(at.y), gun::bits(at.z), 0};
        gun::call(0x43D5F41AED047FF0ull, a, 4);         // SET_NEW_WAYPOINT
        taken = false;
    }
    char line[90];
    snprintf(line, sizeof line, "waypoint %s: %.1f %.1f %.1f", back ? "back" : "off", at.x, at.y, at.z);
    tell(line);
}
inline void step();
inline bool open() {
    const uint64_t two[1] = {2};
    memcpy(&s.eye, gun::call(0x13D4BE90ACAD1FDAull, two, 0), 16);
    memcpy(&s.look, gun::call(0x7A22D9359FD97A42ull, two, 1), 16);
    s.home = {s.eye.x - std::sin(s.look.z), s.eye.y + std::cos(s.look.z), s.eye.z, 0}, s.homeTurn = s.look.z;
    s.camera = 0;
    s.zoom = s.zoomNow = s.usualNow = s.usual, s.nearNow = 1, s.size.snap(std::log(halfAt(s.usual)));
    if (!stand(g_spot.known ? 1 : 0)) { say("no camera, so the menu has flat pictures"); return false; }
    s.on = true, s.step = 0, s.wheel = 0, s.rolls = false;
    s.shown = Wish{}, s.across = g_across;
    s.round = s.roundNow = kRound, s.tilt = s.tiltNow = kTilt;
    s.right = s.up = s.rightNow = s.upNow = 0, s.framed = s.held = false, s.pressedAt = 0, s.clock = clockMs();
    glow::g_step = direct() ? step : nullptr;
    lock::begin(s.home);
    s.steady = glow::begin();
    waypoint(false);
    mouse(true);
    const bool held = tag(true);
    scene(g_sceneOn = true);
    const uint64_t show[6] = {1, 0, 0, 1, 0, 0};
    gun::call(0x1B6BD1B0CCD7EE98ull, show, 6);
    one(0xE51744387071BD00ull, 0);                      // the game's own HUD
    effect(kDarkStart, true);
    gun::call(0x85AB03EB0552DC21ull, nullptr, 0);       // the mask, on
    one(0x36A2FD5E51462329ull, 1);
    const uint32_t before = lightsNow();
    lights(kLightsMenu), g_lightsOn = true;
    char line[120];
    snprintf(line, sizeof line, "lights were %08X, now %08X; tag %s", before, lightsNow(), held ? "on" : "held back");
    tell(line);
    tell(std::string("3D view on, ") + (g_spot.known ? "the store's own spot, " : "no store spot known, ") + std::to_string(lock::g_hidden.size()) + " people out of sight");
    return true;
}
inline void close() {
    if (!s.on) return;
    s.on = false;
    glow::end();
    strength(1);                                        // back to what the store expects
    waypoint(true);
    prompts::back();
    clearNext();
    clearGun();
    mouse(false);
    lights(kLightsShop);
    scene(false);
    tag(false);
    one(0x36A2FD5E51462329ull, 0);
    gun::call(0x5C23C2F2A366875Dull, nullptr, 0);
    effect(kDark, false), effect(kDarkStart, false);
    one(0xE51744387071BD00ull, 1);
    const uint64_t hide[6] = {0, 0, 0, 1, 0, 0};
    gun::call(0x1B6BD1B0CCD7EE98ull, hide, 6);
    dropCamera(s.camera);
    s.camera = 0;
    lock::end();
    tell("3D view off");
}

inline void frame() {
    if ((s.step == 5 || s.step == 30) && g_lightsOn) lights(kLightsMenu);       // once more, now that the camera is there
    if (++s.step == 2) effect(kDarkStart, false), effect(kDark, true);      // one frame later, as the store does
    if (s.step >= 3) strength(kStronger);
    if (s.step == 1 || s.step % 15 == 0) prompts::away();
    lock::frame();
    blockGameInput(VH_BLOCK_MOUSE | VH_BLOCK_KEYBOARD);
    centre();

    // ---- which gun. The old one stays until the new one is there.
    if (s.making.on) {
        Entity made;
        const int r = gun::poll(&s.making, &made, 300);
        if (r == 1) {
            clearNext();
            s.next = made, s.waits = true, s.nextWish = s.being, s.waited = s.still = 0, s.ready = false, s.box = Box{};
            gun::settle(made);
            { const uint64_t a[2] = {0, 0}; gun::with(0xE2618458F20896D4ull, made, a, 2); }
            const bool off = !s.being.offs || gun::parts(made, s.being.off, s.being.offs, false);
            const bool on = !s.being.adds || gun::parts(made, s.being.add, s.being.adds, true);
            if (!off || !on) say("model for " + std::to_string(s.being.id) + ": parts off " + (off ? "yes" : "refused") + ", on " + (on ? "yes" : "refused"));
            answer(s.being.id, true);
        } else if (r < 0) {
            say("model for " + std::to_string(s.being.id) + (r == -1 ? ": refused" : ": never finished"));
            if (s.being.id == g_wish.id) clearNext(), clearGun();
            answer(s.being.id, false);
        }
    }
    if (g_new && !s.making.on) {
        g_new = false;
        s.being = g_wish;
        clearNext();                                    // another is wanted already
        if (!s.being.model) s.leaves = true;
        else {
            gun::Vec below = s.home;
            below.z -= 80;
            if (const char* why = gun::start(&s.making, s.being.model, false, below)) {
                say(std::string("no model: ") + why);
                clearGun();
                answer(s.being.id, false);
            }
        }
    }

    // ---- the new one waits out of sight, where it was built, until its mods are on: they come a few frames later, some in two goes
    if (s.waits) {
        Box b;
        s.waited++;
        const bool sized = measure(s.next, &b);
        const Known* k = knownBox(keyOf(s.nextWish));
        s.still = sized && apart(b, s.box) < 0.002f ? s.still + 1 : 0;
        if (sized) s.box = b;
        const Box best = k ? k->box : s.box;
        if (k ? (sized && apart(b, k->box) < 0.004f) || s.waited >= 12 : s.still >= 6 || s.waited >= 24) s.ready = true;
        if (s.ready && (!s.there || s.fade <= 0)) showNext(k || sized ? &best : nullptr, k != nullptr);
    }
    // ---- and should more still come once it's seen, it's moved softly
    if (s.there && s.age++ < 45 && s.age % 5 == 0) {
        Box b;
        const uint32_t key = keyOf(s.shown);
        Known* k = knownBox(key);
        if (measure(s.gun, &b) && (!k || s.age >= 35)) {        // a known one keeps its place while they come
            const float was = s.usual;
            s.middle = middleOf(b), s.usual = zoomOf(b, s.shown.zoom), s.zoom *= s.usual / was;
            if (s.age == 45) {
                if (k) k->box = b;
                else if (g_boxes.size() < 500) g_boxes.push_back({key, b});
            }
        }
    }

    if (s.didPan) s.didPan = false, did("pan");
    if (s.didReset) s.didReset = false, did("reset");
    if (s.there && s.leaves && !s.waits && s.fade <= 0) clearGun(), s.shown = Wish{}, s.leaves = false;
    if (!s.steady || !glow::g_step) step();
    if (s.steady) glow::tick();
}

// Once in every frame of the game, on whichever thread has it (see Glow.h): no waiting, and only calls through go().
inline void step() {
    // ---- the mouse wants it somewhere; it follows slowly, as in the store
    const ULONGLONG now = GetTickCount64();
    const double at = clockMs(), took = std::fmin(at - s.clock, 100.0);
    s.clock = at;
    // evened out: when in a frame this comes varies, and the eye sees that
    s.beat = took > s.beat * 2.5 || took < s.beat * 0.4 ? took : s.beat + (took - s.beat) * 0.15;
    // ---- one fades out, then the next fades in; the picture's exposure waits for a gun that is all there
    const float passed = float(s.beat);
    if (s.there) {
        const bool goes = s.waits || s.leaves || s.making.on;     // already while the next one loads
        s.fade = goes ? std::fmax(0.0f, s.fade - passed / g_fadeOut) : std::fmin(1.0f, s.fade + passed / g_fadeIn);
    }
    glow::g_still = !s.there || s.fade < 1;
    const float follow = 1 - std::exp(-float(s.beat) / 260.0f);
    const int dx = g_dx.exchange(0), dy = g_dy.exchange(0);
    VhMouse m = {sizeof(VhMouse)};
    const bool seen = getMouseState(&m), left = seen && (m.buttons & 1);
    if (left && !s.held) {                              // pressed: twice quickly in one place puts everything back
        s.dragged = false;
        s.skip = s.pressedAt && now - s.pressedAt < 450 && s.wentHeld < 25;
        s.pressedAt = s.skip ? 0 : now, s.wentHeld = 0;
        if (s.skip) {
            s.right = s.up = 0, s.tilt = kTilt, s.zoom = s.usual;
            s.round = kRound + 6.2831853f * std::round((s.round - kRound) / 6.2831853f);        // the short way round
            s.didReset = true;
        }
    }
    s.held = left, s.wentHeld += float(abs(dx) + abs(dy));
    if (!left) s.round += dx * 0.005f, s.tilt += dy * 0.004f;
    else if (!s.skip) {                                 // dragged: it goes along with the cursor
        const float h = halfAt(s.zoomNow) / halfAt(s.usualNow), most = halfAt(s.zoom) / halfAt(s.usual);
        s.right += dx / 720.0f * h, s.up -= dy / 720.0f * h;
        s.right = std::fmin(std::fmax(s.right, -1.4f * most), 1.4f * most), s.up = std::fmin(std::fmax(s.up, -0.9f * most), 0.9f * most);
        if (s.wentHeld > 60 && !s.dragged) s.dragged = true, s.didPan = true;
    }
    if (seen) {
        const int rolled = s.rolls ? m.wheel - s.wheel : 0;
        s.zoom *= std::exp(-rolled / 1200.0f);
        s.wheel = m.wheel, s.rolls = true;
    }
    s.zoom = std::fmin(std::fmax(s.zoom, s.usual * 0.4f), s.usual * 1.7f), s.tilt = std::fmin(std::fmax(s.tilt, -1.5f), 1.5f);
    s.roundNow += (s.round - s.roundNow) * follow, s.tiltNow += (s.tilt - s.tiltNow) * follow, s.across += (g_across - s.across) * follow;
    s.rightNow += (s.right - s.rightNow) * follow, s.upNow += (s.up - s.upNow) * follow;
    s.usualNow = std::atan(std::exp(s.size.go(std::log(halfAt(s.usual)), passed)) / 1.08f) / 0.00872665f;
    s.nearNow += (s.zoom / s.usual - s.nearNow) * follow, s.zoomNow = s.usualNow * s.nearNow;
    s.middleNow = {s.mid[0].go(s.middle.x, passed), s.mid[1].go(s.middle.y, passed), s.mid[2].go(s.middle.z, passed), 0};
    const uint64_t c[2] = {uint32_t(s.camera), gun::bits(s.zoomNow)};
    go(0x77262BD6D89991A6ull, c, 2);             // SET_CAM_FOV: zooming with the lens keeps the gun in front of everything
    if (!s.there) {
        if (s.steady) glow::set(nullptr, 0);
        return;
    }
    // its middle a little above the screen's, for the tiles and prices are at the bottom
    const float ahead = 1.08f, half = std::tan(s.zoomNow * 0.00872665f) * ahead;
    const auto from = [](float right, float forward, float up) {
        return gun::Vec{s.eye.x + std::cos(s.look.z) * right - std::sin(s.look.z) * forward, s.eye.y + std::sin(s.look.z) * right + std::cos(s.look.z) * forward, s.eye.z + up, 0};
    };
    const float right = (s.across - 1280) / 720 * half;
    const float own = halfAt(s.usualNow);
    gun::Vec p = from(right + s.rightNow * own, ahead, 0.139f * half + s.upNow * own);
    // round its own up, and that tipped towards the camera or away: so it can be looked along, too
    const gun::Vec turn = angles(s.look.z, s.tiltNow, s.roundNow, -0.04f), m2 = turned(s.middleNow, turn);
    p.x -= m2.x, p.y -= m2.y, p.z -= m2.z;
    {
        const uint64_t t[4] = {gun::bits(turn.x, turn.y), gun::bits(turn.z), 2, 0}, q[6] = {gun::bits(p.x, p.y), gun::bits(p.z), 0, 0, 1, gun::bits(-1.0f)};
        go(0x0121BBE16337CEB2ull, s.gun, t, 4), go(0x8A3BB2FCB3507760ull, s.gun, q, 6);
    }
    glow::Light lit[kLamps * kMostPoints];
    int n = 0;
    for (const Lamp& l : kLight) {
        gun::Vec at[kMostPoints];
        const int many = l.strength > 0 ? points(l, at) : 0;
        for (int i = 0; i < many; i++) lit[n++] = light(from(right + at[i].x, ahead + at[i].y, 0.139f * half + at[i].z), reach(l), l.strength / many);
    }
    if (s.steady) glow::set(lit, n);
    else for (int i = 0; i < n; i++) gun::call(0xF206D80B2D261FB3ull, lit[i].cells, 7);
    show(s.gun, s.fade);
}

// The store's own menu is up: where is its camera? Told once it has stood still, level, with the lens the store uses.
inline bool g_learn;
inline void learn() {
    static gun::Vec was;
    static int still;
    const uint64_t two[1] = {2};
    gun::Vec at, turn;
    float fov;
    memcpy(&at, gun::call(0x13D4BE90ACAD1FDAull, two, 0), 16);
    memcpy(&turn, gun::call(0x7A22D9359FD97A42ull, two, 1), 16);
    memcpy(&fov, gun::call(0xE1AF7095FB508868ull, two, 0), 4);
    const bool same = std::fabs(at.x - was.x) + std::fabs(at.y - was.y) + std::fabs(at.z - was.z) < 0.002f;
    was = at;
    static int told;
    static ULONGLONG next;
    if (told < 40 && GetTickCount64() >= next) {
        next = GetTickCount64() + 1500, told++;
        char line[160];
        snprintf(line, sizeof line, "store menu camera: %.3f %.3f %.3f turned %.3f %.3f %.3f lens %.1f%s", at.x, at.y, at.z, turn.x, turn.y, turn.z, fov, same ? "" : ", moving");
        tell(line);
    }
    if (!same || std::fabs(turn.x) > 0.02f || std::fabs(turn.y) > 0.02f || fov < 20 || fov > 42) { still = 0; return; }
    if (++still < 25) return;
    still = 0, g_learn = false;
    char out[160];
    snprintf(out, sizeof out, "{\"spot\":\"%.4f %.4f %.4f %.4f\"}", at.x, at.y, at.z, turn.z);
    eventEmit("sell_guns:spot_is", out);
}

// Windows tells a program that knows nothing of display scaling a smaller screen (2048x1152 of 2560x1440 at 125%), and
// ViceHook makes its letters for that many pixels on the scripts' thread, then stretches them. So while the mod shows
// anything, this thread is told the real size.
inline ULONGLONG g_sharp;                               // until when
inline void sharpen() {
    using Set = HANDLE(WINAPI*)(HANDLE);
    static const Set set = reinterpret_cast<Set>(reinterpret_cast<void*>(GetProcAddress(GetModuleHandleW(L"user32.dll"), "SetThreadDpiAwarenessContext")));
    static HANDLE before;
    static DWORD thread;
    static bool told;
    if (!set) return;
    const bool wanted = GetTickCount64() < g_sharp, on = before && thread == GetCurrentThreadId();
    if (wanted && !on) {
        RECT was = {}, is = {};
        const HWND w = GetForegroundWindow();
        GetClientRect(w, &was);
        before = set(reinterpret_cast<HANDLE>(-4)), thread = GetCurrentThreadId();      // PER_MONITOR_AWARE_V2, else the older one
        if (!before) before = set(reinterpret_cast<HANDLE>(-3));
        if (!before) { g_sharp = 0; return; }
        GetClientRect(w, &is);
        if (!told) tell("sizes: " + std::to_string(was.right) + "x" + std::to_string(was.bottom) + ", really " + std::to_string(is.right) + "x" + std::to_string(is.bottom)), told = true;
#ifdef TEST
        tell("sharp");
    } else if (!wanted && on) {
        const HANDLE last = set(before);
        tell(std::string("not sharp any more, ") + (last && set(before) == before ? "as before" : "NOT as before")), before = nullptr;
    }
#else
    } else if (!wanted && on) set(before), before = nullptr;
#endif
}

inline void scriptMain() {
    prompts::watch();
    for (;; WAIT(0)) {
        sharpen();
        std::lock_guard<std::recursive_mutex> stage(glow::g_stage);
        const bool up = g_wanted && GetTickCount64() - g_heard < 8000;      // a menu that went silent doesn't keep him locked
        if (up && !s.on && !s.making.on) {
            const bool ok = getGameVersion() == gun::kBuild && open();
            if (!ok) g_wanted = false;
            eventEmit("sell_guns:view_is", ok ? "{\"on\":true}" : "{\"on\":false}");
        }
        if (s.on && !up) close();
        keys::frame();
        if (s.on) frame();
        else if (g_learn) learn();
        if (!s.on && s.making.on) {                     // started before the menu closed: waited for, then thrown away
            Entity made;
            if (gun::poll(&s.making, &made, 300) == 1) gun::remove(&made);
        }
    }
}
}  // namespace view
