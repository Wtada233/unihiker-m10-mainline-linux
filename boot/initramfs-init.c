#define _GNU_SOURCE
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/reboot.h>
#include <unistd.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>

static void say(const char *s) {
    char kbuf[300];
    int fd;
    /* Kernel log goes to every console, including fbcon on tty1. */
    snprintf(kbuf, sizeof(kbuf), "<3>%s", s);
    fd = open("/dev/kmsg", O_WRONLY);
    if (fd >= 0) { write(fd, kbuf, strlen(kbuf)); close(fd); }
    fd = open("/dev/console", O_WRONLY);
    if (fd >= 0) { write(fd, s, strlen(s)); close(fd); }
    fd = open("/dev/tty1", O_WRONLY);
    if (fd >= 0) { write(fd, s, strlen(s)); close(fd); }
}

int main(void) {
    mkdir("/proc", 0755);
    mkdir("/sys", 0755);
    mkdir("/dev", 0755);
    mount("proc", "/proc", "proc", 0, NULL);
    mount("sysfs", "/sys", "sysfs", 0, NULL);
    mount("devtmpfs", "/dev", "devtmpfs", 0, NULL);
    mkdir("/newroot", 0755);
    if (mount("/dev/mmcblk1p5", "/newroot", "ext4", 0, "rw") < 0) {
        if (mount("/dev/mmcblk0p5", "/newroot", "ext4", 0, "rw") < 0) {
            char b[256];
            snprintf(b, sizeof(b), "mainline init: mount root failed: %s\n", strerror(errno));
            say(b);
            sleep(30);
            reboot(RB_AUTOBOOT);
            for (;;) sleep(1);
        }
    }
    mount("/proc", "/newroot/proc", NULL, MS_MOVE, NULL);
    mount("/sys", "/newroot/sys", NULL, MS_MOVE, NULL);
    mount("/dev", "/newroot/dev", NULL, MS_MOVE, NULL);
    if (chroot("/newroot") < 0) {
        say("mainline init: chroot failed\n");
        sleep(30); reboot(RB_AUTOBOOT); for (;;) sleep(1);
    }
    chdir("/");
    char *argv[] = { "/sbin/init", NULL };
    execv("/sbin/init", argv);
    say("mainline init: exec /sbin/init failed\n");
    sleep(30);
    reboot(RB_AUTOBOOT);
    for (;;) sleep(1);
}
