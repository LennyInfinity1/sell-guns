// While a menu of ours is up: the player can't move, shoot or turn the camera, and he and everybody near are out of sight.
#pragma once
#include <vector>
#include "GunModel.h"

namespace lock {
inline bool g_on;
inline float g_heading, g_pitch;
inline std::vector<Entity> g_hidden;
// The game's own names of its controls (hashed): moving, looking, aiming, shooting, weapon wheel, phone, pause and so on
static const uint32_t kControls[] = {
    0x911CB09E, 0x4403F97F, 0xAD7FCC5B, 0x65F9EC5B, 0x43DBF61F, 0x308588E6, 0xFBD7B3E6, 0xCBD5B26E, 0x110AD1D2,
    0x6319DB71, 0x05CA7C52, 0xA65EBAB4, 0xDEB34313, 0xC7B5340A, 0x156F7119, 0x6DB8C62F, 0x7C0162C0, 0x4CF871D0,
    0xDD833287, 0x580C4473, 0xCEE12B50, 0xD9D0E1C0, 0x8FFC75D6, 0xCEFD9220, 0x07CE1E61, 0xF84FA74F, 0x215BD5F2,
    0x72C288E6, 0xE30CD707, 0xAC4BD4F1, 0xB73BCA77, 0xD51B784F, 0xDE794E3E, 0x4D8FB4C1, 0xFDA83190, 0x8FD015D8,
    0xD27782E3, 0x7065027D, 0xB4E465B4, 0xDB096B85, 0x06052D11, 0xA987235F, 0xD2047988, 0x9959A6F0, 0x7F8D09B8,
    0x080B8809, 0xDD1F39CD, 0xD14898A0, 0xC70843F0, 0x8601EC91, 0xD0842EDF, 0xF78D7337, 0x9469BE68, 0x0283C582,
    0xB2F377E8, 0xB5EEEFB7, 0x1BFC061D, 0x972F8D1E, 0xF19BE385, 0xD82E0BD2, 0x4A903C11, 0xC0651D40, 0x8ED92E16,
    0x08F8BC6D, 0xA1EB1353, 0xEA267869, 0x0972B621,
};
inline float number(uint64_t native) {
    float f = 0;
    memcpy(&f, gun::call(native, nullptr, 0), 4);
    return f;
}
inline void control(bool on) {
    const uint64_t a[3] = {0, on, 0};
    gun::call(0xD9EE36D7A7D55161ull, a, 3);                 // SET_PLAYER_CONTROL
}
inline void view() {                                        // as the game's store does when it closes
    const uint64_t a[2] = {gun::bits(g_heading), gun::bits(g_pitch)};
    gun::call(0x19A22EB794602C16ull, a, 2);
}
inline void sight(bool on) {
    const uint64_t seen[1] = {on};
    for (const Entity& e : g_hidden) gun::with(0x37B27ED0E86B4B03ull, e, seen, 1);
}
inline int begin(gun::Vec at) {
    g_on = true;
    g_heading = number(0xFB7667553B540AC9ull), g_pitch = number(0x57FC07D866552144ull);
    Entity near_[32];
    Vector3 here;
    memset(static_cast<void*>(&here), 0, sizeof here);
    here.x = at.x, here.y = at.y, here.z = at.z;
    int n = worldGetNear(VH_WORLD_PEDS, &here, 9.0f, near_, 32);
    if (n > 32) n = 32;
    g_hidden.assign(near_, near_ + (n > 0 ? n : 0));
    sight(false);
    return n;
}
inline void frame() {
    control(false);
    for (uint32_t c : kControls) {
        const uint64_t a[3] = {0, c, 1};
        gun::call(0xF863094301664992ull, a, 3);             // DISABLE_CONTROL_ACTION, for this frame
    }
    view();
}
inline void end() {
    if (!g_on) return;
    g_on = false;
    sight(true);
    g_hidden.clear();
    view();
    control(true);
}
}  // namespace lock
