// Drive input in the test's isolated KWin virtual desktop.
#include <linux/input-event-codes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <wayland-client.h>

#include "fake-input-client.h"

static struct org_kde_kwin_fake_input *input;

static void register_global(void *data, struct wl_registry *registry, uint32_t name,
                            const char *interface, uint32_t version)
{
    if (strcmp(interface, org_kde_kwin_fake_input_interface.name) == 0 && version >= 4)
        input = wl_registry_bind(registry, name, &org_kde_kwin_fake_input_interface, 4);
}

static void unregister_global(void *data, struct wl_registry *registry, uint32_t name) {}

static void key(uint32_t code)
{
    org_kde_kwin_fake_input_keyboard_key(input, code, 1);
    org_kde_kwin_fake_input_keyboard_key(input, code, 0);
}

static void move(int x, int y)
{
    org_kde_kwin_fake_input_pointer_motion_absolute(input, wl_fixed_from_int(x), wl_fixed_from_int(y));
}

int main(int argc, char **argv)
{
    if (argc != 2 && argc != 4)
        return 2;
    struct wl_display *display = wl_display_connect(NULL);
    if (!display)
        return 1;
    struct wl_registry *registry = wl_display_get_registry(display);
    const struct wl_registry_listener listener = {register_global, unregister_global};
    wl_registry_add_listener(registry, &listener, NULL);
    wl_display_roundtrip(display);
    if (!input) {
        fputs("KWin fake input is unavailable\n", stderr);
        return 1;
    }
    org_kde_kwin_fake_input_authenticate(input, "grab test", "Drive an isolated virtual desktop");
    wl_display_roundtrip(display);

    if (strcmp(argv[1], "menu") == 0) {
        if (argc != 4)
            return 2;
        move(atoi(argv[2]), atoi(argv[3]));
        wl_display_roundtrip(display);
        usleep(100000);
        org_kde_kwin_fake_input_button(input, BTN_RIGHT, 1);
        org_kde_kwin_fake_input_button(input, BTN_RIGHT, 0);
    } else if (strcmp(argv[1], "activate") == 0 || strcmp(argv[1], "click") == 0) {
        if (argc != 4)
            return 2;
        move(atoi(argv[2]), atoi(argv[3]));
        wl_display_roundtrip(display);
        usleep(200000);
        org_kde_kwin_fake_input_button(input, BTN_LEFT, 1);
        org_kde_kwin_fake_input_button(input, BTN_LEFT, 0);
        wl_display_roundtrip(display);
        usleep(200000);
        if (strcmp(argv[1], "activate") == 0)
            key(KEY_ENTER);
    } else if (strcmp(argv[1], "move") == 0) {
        if (argc != 4)
            return 2;
        move(atoi(argv[2]), atoi(argv[3]));
    } else if (strcmp(argv[1], "print-screen") == 0) {
        key(KEY_SYSRQ);
    } else {
        if (strcmp(argv[1], "display") == 0) {
            key(KEY_D);
        } else {
            int offset = strcmp(argv[1], "second-region") == 0 ? 960 : 0;
            move(offset + 140, 180);
            wl_display_roundtrip(display);
            // Qt binds the new seat pointer and receives enter before it can receive a press.
            usleep(200000);
            org_kde_kwin_fake_input_button(input, BTN_LEFT, 1);
            wl_display_roundtrip(display);
            move(offset + 340, 330);
            org_kde_kwin_fake_input_button(input, BTN_LEFT, 0);
        }
        wl_display_roundtrip(display);
        usleep(100000);
        if (strcmp(argv[1], "copy-region") == 0) {
            org_kde_kwin_fake_input_keyboard_key(input, KEY_LEFTCTRL, 1);
            key(KEY_C);
            org_kde_kwin_fake_input_keyboard_key(input, KEY_LEFTCTRL, 0);
        } else {
            key(KEY_ENTER);
        }
    }
    wl_display_roundtrip(display);
    wl_display_disconnect(display);
    return 0;
}
