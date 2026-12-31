// Presses a key or the right mouse button for the player, to go from one menu to the other: only when the menu's K asks for it,
// only in the game's own window, and never for longer than asked.
//   sell_guns:press {"id":virtual key,"amount":milliseconds, 0 lets go}
#pragma once
#include <string>
#include "GunModel.h"

namespace keys {
struct Held { int key = 0; ULONGLONG until = 0; };
inline Held g_held[4];
// Where a click would go: into the game, in its middle
inline bool aimMouse(std::string* said) {
    const HWND w = GetForegroundWindow();
    RECT r = {};
    POINT at = {}, was = {};
    GetCursorPos(&was);
    if (!GetClientRect(w, &r)) return false;
    at.x = (r.left + r.right) / 2, at.y = (r.top + r.bottom) / 2;
    ClientToScreen(w, &at);
    DWORD over = 0;
    GetWindowThreadProcessId(WindowFromPoint(was), &over);
    *said = ", cursor at " + std::to_string(was.x) + " " + std::to_string(was.y) + (over == GetCurrentProcessId() ? " over the game" : " OVER ANOTHER WINDOW") +
            (GetAsyncKeyState(VK_RBUTTON) & 0x8000 ? ", button already down" : "");
    return SetCursorPos(at.x, at.y);
}
inline bool allowed(int key) { return key == VK_RBUTTON || key == VK_CONTROL || key == 'E'; }
inline bool ours() {
    DWORD owner = 0;
    GetWindowThreadProcessId(GetForegroundWindow(), &owner);
    return owner == GetCurrentProcessId();
}
inline bool send(int key, bool down) {
    INPUT in = {};
    if (key == VK_RBUTTON) in.type = INPUT_MOUSE, in.mi.dwFlags = down ? MOUSEEVENTF_RIGHTDOWN : MOUSEEVENTF_RIGHTUP;
    else {
        in.type = INPUT_KEYBOARD;
        in.ki.wScan = WORD(key == VK_CONTROL ? 0x1D : 0x12);        // the place on the keyboard: left Ctrl, E
        in.ki.dwFlags = KEYEVENTF_SCANCODE | (down ? 0 : KEYEVENTF_KEYUP);
    }
    return SendInput(1, &in, sizeof in) == 1;
}
inline void press(int key, long long ms) {
    if (!allowed(key)) return;
    for (Held& h : g_held) if (h.key == key) {
        if (ms > 0) h.until = GetTickCount64() + ULONGLONG(ms);
        else send(key, false), h.key = 0;
        return;
    }
    if (ms <= 0) return;
    if (ms > 5000) ms = 5000;
    for (Held& h : g_held) if (!h.key) {
        std::string more;
        if (key == VK_RBUTTON && ours()) {
            aimMouse(&more);
            if (GetAsyncKeyState(VK_RBUTTON) & 0x8000) send(key, false);        // so the game sees it go down
        }
        const bool sent = ours() && send(key, true);
        if (!sent || g_details) logLine(("SellGunsPay: pressing " + std::string(key == 'E' ? "E" : key == VK_CONTROL ? "Ctrl" : "the right mouse button") + (sent ? "" : ": refused") + more).c_str());
        if (sent) h = {key, GetTickCount64() + ULONGLONG(ms)};
        return;
    }
}
inline void frame() {
    // the click alone is missed now and then (3 of 7 times, Dec 28, 2026): the game's own controls too, while it's held
    for (const Held& h : g_held) if (h.key == VK_RBUTTON)
        for (uint32_t control : {0xF84FA74Fu, 0xF8982F00u}) {           // INPUT_AIM, INPUT_INTERACT_LOCKON
            const uint64_t a[3] = {0, control, gun::bits(1.0f)};
            gun::call(0x045C4FA1175DA798ull, a, 3);     // SET_CONTROL_VALUE_NEXT_FRAME
        }
    for (Held& h : g_held) if (h.key && (GetTickCount64() >= h.until || !ours())) send(h.key, false), h.key = 0;
}
inline void drop() { for (Held& h : g_held) if (h.key) send(h.key, false), h.key = 0; }
}  // namespace keys
