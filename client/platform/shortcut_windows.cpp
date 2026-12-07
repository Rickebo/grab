#define WIN32_LEAN_AND_MEAN
#include <windows.h>

#include <cstdio>
#include <cwchar>
#include <filesystem>
#include <string>

namespace {
constexpr int HotkeyId = 1;

void report(const wchar_t *message)
{
    if (GetStdHandle(STD_ERROR_HANDLE) && GetStdHandle(STD_ERROR_HANDLE) != INVALID_HANDLE_VALUE) {
        std::fwprintf(stderr, L"%ls\n", message);
    } else {
        MessageBoxW(nullptr, message, L"Grab screenshot shortcut", MB_OK | MB_ICONERROR);
    }
}
}

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int)
{
    wchar_t module[32768];
    const DWORD length = GetModuleFileNameW(nullptr, module, ARRAYSIZE(module));
    if (!length || length == ARRAYSIZE(module)) {
        report(L"Could not locate Grab.");
        return 1;
    }
    const auto desktop = std::filesystem::path(module).parent_path() / L"grab-desktop.exe";
    if (!RegisterHotKey(nullptr, HotkeyId, MOD_NOREPEAT, VK_SNAPSHOT)) {
        if (GetLastError() == ERROR_HOTKEY_ALREADY_REGISTERED) {
            report(L"Print Screen is already in use. Close the other screenshot tool and try again.");
        } else {
            report(L"Could not register Print Screen.");
        }
        return 1;
    }

    std::puts("ready");
    std::fflush(stdout);
    HANDLE capture = nullptr;
    MSG message;
    while (GetMessageW(&message, nullptr, 0, 0) > 0) {
        if (message.message != WM_HOTKEY || message.wParam != HotkeyId) {
            continue;
        }
        if (capture) {
            if (WaitForSingleObject(capture, 0) == WAIT_TIMEOUT) {
                continue;
            }
            CloseHandle(capture);
            capture = nullptr;
        }
        auto arguments = std::wstring(L"\"") + desktop.native() + L"\" snip";
        STARTUPINFOW startup{};
        startup.cb = sizeof(startup);
        PROCESS_INFORMATION process{};
        if (!CreateProcessW(desktop.c_str(), arguments.data(), nullptr, nullptr, FALSE,
                            0, nullptr, nullptr, &startup, &process)) {
            report(L"Could not start Grab. Keep the shortcut listener beside grab-desktop.exe.");
            continue;
        }
        CloseHandle(process.hThread);
        capture = process.hProcess;
        std::printf("capture %lu\n", static_cast<unsigned long>(process.dwProcessId));
        std::fflush(stdout);
    }
    if (capture) {
        CloseHandle(capture);
    }
    UnregisterHotKey(nullptr, HotkeyId);
    return 0;
}
