#import <AppKit/AppKit.h>
#include <Carbon/Carbon.h>

#include <cerrno>
#include <cstdio>
#include <filesystem>
#include <spawn.h>
#include <string>
#include <sys/wait.h>

extern char **environ;

namespace {
constexpr OSType Signature = 'Grab';
constexpr UInt32 HotkeyId = 1;

struct Shortcut {
    std::string desktop;
    pid_t capture = 0;
};

OSStatus activate(EventHandlerCallRef, EventRef event, void *data)
{
    EventHotKeyID id{};
    if (GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID, nullptr,
                          sizeof(id), nullptr, &id) != noErr
        || id.signature != Signature || id.id != HotkeyId) {
        return eventNotHandledErr;
    }

    auto &shortcut = *static_cast<Shortcut *>(data);
    if (shortcut.capture > 0 && waitpid(shortcut.capture, nullptr, WNOHANG) == 0) {
        return noErr;
    }

    char command[] = "snip";
    char *args[]{shortcut.desktop.data(), command, nullptr};
    const int error = posix_spawn(&shortcut.capture, shortcut.desktop.c_str(), nullptr, nullptr, args, environ);
    if (error) {
        shortcut.capture = 0;
        errno = error;
        std::perror("Could not start Grab");
    } else {
        std::printf("capture %d\n", shortcut.capture);
        std::fflush(stdout);
    }
    return noErr;
}
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        if (argc != 1) {
            return 2;
        }
        std::error_code error;
        const auto helper = std::filesystem::canonical(argv[0], error);
        if (error) {
            std::fprintf(stderr, "Could not locate Grab: %s\n", error.message().c_str());
            return 1;
        }
        Shortcut shortcut{(helper.parent_path() / "grab-desktop").string()};
        [NSApplication.sharedApplication setActivationPolicy:NSApplicationActivationPolicyAccessory];

        EventHotKeyRef key = nullptr;
        EventHandlerRef handler = nullptr;
        const EventTypeSpec pressed{kEventClassKeyboard, kEventHotKeyPressed};
        const auto target = GetApplicationEventTarget();
        if (InstallEventHandler(target, activate, 1, &pressed, &shortcut, &handler) != noErr
            || RegisterEventHotKey(kVK_ANSI_9, cmdKey | shiftKey, {Signature, HotkeyId},
                                   target, 0, &key) != noErr) {
            std::fputs("Could not register Command+Shift+9. Check whether another app uses it.\n", stderr);
            return 1;
        }
        std::puts("ready");
        std::fflush(stdout);
        RunApplicationEventLoop();
        UnregisterEventHotKey(key);
        RemoveEventHandler(handler);
    }
    return 0;
}
