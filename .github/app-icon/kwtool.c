#include <errno.h>
#include <fcntl.h>
#include <linux/input-event-codes.h>
#include <poll.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <libei.h>
#include <systemd/sd-bus.h>

static sd_bus *bus;

static void die(const char *what, int r) {
    fprintf(stderr, "kwtool: %s: %s\n", what, strerror(r < 0 ? -r : r));
    exit(1);
}

static int shot(const char *path) {
    int p[2];
    if (pipe(p) < 0) die("pipe", errno);
    sd_bus_message *m = NULL, *reply = NULL;
    sd_bus_error err = SD_BUS_ERROR_NULL;
    int r = sd_bus_message_new_method_call(bus, &m, "org.kde.KWin.ScreenShot2", "/org/kde/KWin/ScreenShot2",
                                           "org.kde.KWin.ScreenShot2", "CaptureWorkspace");
    if (r < 0) die("new call", r);
    sd_bus_message_append(m, "a{sv}", 1, "include-cursor", "b", 0);
    sd_bus_message_append(m, "h", p[1]);
    r = sd_bus_call(bus, m, 10000000, &err, &reply);
    close(p[1]);
    if (r < 0) { fprintf(stderr, "kwtool: CaptureWorkspace: %s\n", err.message); exit(1); }
    unsigned w = 0, h = 0, stride = 0, format = 0;
    sd_bus_message_enter_container(reply, 'a', "{sv}");
    while (sd_bus_message_enter_container(reply, 'e', "sv") > 0) {
        const char *key;
        sd_bus_message_read(reply, "s", &key);
        unsigned *dst = !strcmp(key, "width") ? &w : !strcmp(key, "height") ? &h
                      : !strcmp(key, "stride") ? &stride : !strcmp(key, "format") ? &format : NULL;
        if (dst) sd_bus_message_read(reply, "v", "u", dst);
        else sd_bus_message_skip(reply, "v");
        sd_bus_message_exit_container(reply);
    }
    size_t size = (size_t)stride * h, got = 0;
    unsigned char *px = malloc(size);
    while (got < size) {
        ssize_t n = read(p[0], px + got, size - got);
        if (n <= 0) break;
        got += n;
    }
    if (got < size || !w) { fprintf(stderr, "kwtool: short image %zu/%zu format %u\n", got, size, format); exit(1); }
    FILE *f = fopen(path, "wb");
    fprintf(f, "P6\n%u %u\n255\n", w, h);
    for (unsigned y = 0; y < h; y++)
        for (unsigned x = 0; x < w; x++) {
            unsigned char *q = px + (size_t)y * stride + x * 4;
            bool rgba = format >= 16 && format <= 18;
            unsigned char rgb[3] = {q[rgba ? 0 : 2], q[1], q[rgba ? 2 : 0]};
            fwrite(rgb, 1, 3, f);
        }
    fclose(f);
    return 0;
}

static struct ei *ei;
static struct ei_device *absolute, *keyboard;
static unsigned seq;

static void pump(int ms) {
    struct pollfd pfd = {ei_get_fd(ei), POLLIN, 0};
    while (poll(&pfd, 1, ms) > 0) {
        ei_dispatch(ei);
        struct ei_event *e;
        while ((e = ei_get_event(ei))) {
            struct ei_device *d = ei_event_get_device(e);
            switch (ei_event_get_type(e)) {
            case EI_EVENT_SEAT_ADDED:
                ei_seat_bind_capabilities(ei_event_get_seat(e), EI_DEVICE_CAP_POINTER_ABSOLUTE, EI_DEVICE_CAP_BUTTON,
                                          EI_DEVICE_CAP_SCROLL, EI_DEVICE_CAP_KEYBOARD, NULL);
                break;
            case EI_EVENT_DEVICE_RESUMED:
                if (ei_device_has_capability(d, EI_DEVICE_CAP_POINTER_ABSOLUTE) && !absolute) {
                    absolute = ei_device_ref(d);
                    ei_device_start_emulating(absolute, ++seq);
                }
                if (ei_device_has_capability(d, EI_DEVICE_CAP_KEYBOARD) && !keyboard) {
                    keyboard = ei_device_ref(d);
                    ei_device_start_emulating(keyboard, ++seq);
                }
                break;
            default:
                break;
            }
            ei_event_unref(e);
        }
        if (absolute && keyboard) return;
    }
}

static void frame(struct ei_device *d) {
    ei_device_frame(d, ei_now(ei));
    pump(30);
}

static void move(double x, double y) {
    ei_device_pointer_motion_absolute(absolute, x, y);
    frame(absolute);
}

static void button(void) {
    ei_device_button_button(absolute, BTN_LEFT, true);
    frame(absolute);
    usleep(80000);
    ei_device_button_button(absolute, BTN_LEFT, false);
    frame(absolute);
}

static void key(unsigned code, bool down) {
    ei_device_keyboard_key(keyboard, code, down);
    frame(keyboard);
}

int main(int argc, char **argv) {
    if (argc < 2) return 2;
    int r = sd_bus_open_user(&bus);
    if (r < 0) die("session bus", r);
    if (!strcmp(argv[1], "shot") && argc == 3) return shot(argv[2]);

    sd_bus_message *reply = NULL;
    sd_bus_error err = SD_BUS_ERROR_NULL;
    r = sd_bus_call_method(bus, "org.kde.KWin", "/org/kde/KWin/EIS/RemoteDesktop", "org.kde.KWin.EIS.RemoteDesktop",
                           "connectToEIS", &err, &reply, "i", 3);
    if (r < 0) { fprintf(stderr, "kwtool: connectToEIS: %s\n", err.message); return 1; }
    int fd, cookie;
    sd_bus_message_read(reply, "hi", &fd, &cookie);
    ei = ei_new_sender(NULL);
    ei_configure_name(ei, "app-icon-test");
    r = ei_setup_backend_fd(ei, fcntl(fd, F_DUPFD_CLOEXEC, 3));
    if (r < 0) die("ei setup", r);
    for (int i = 0; i < 50 && !(absolute && keyboard); i++) pump(100);
    if (!absolute || !keyboard) { fprintf(stderr, "kwtool: no devices\n"); return 1; }

    if (!strcmp(argv[1], "click") && argc == 4) {
        move(atof(argv[2]), atof(argv[3]));
        usleep(200000);
        button();
    } else if (!strcmp(argv[1], "wheel") && argc == 5) {
        move(atof(argv[2]), atof(argv[3]));
        for (int i = 0; i < atoi(argv[4]); i++) {
            ei_device_scroll_discrete(absolute, 0, 120);
            frame(absolute);
            usleep(15000);
        }
    } else if (!strcmp(argv[1], "keys")) {
        key(KEY_LEFTCTRL, true);
        key(KEY_COMMA, true);
        key(KEY_COMMA, false);
        key(KEY_LEFTCTRL, false);
    } else {
        return 2;
    }
    pump(300);
    ei_device_stop_emulating(absolute);
    ei_device_stop_emulating(keyboard);
    pump(100);
    return 0;
}
