#define _GNU_SOURCE
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <dirent.h>
#include <time.h>

static void wr(const char *path, const char *val) {
    int fd = open(path, O_WRONLY);
    if (fd >= 0) { write(fd, val, strlen(val)); close(fd); }
}
static int mkdir_p(const char *p) {
    char b[256]; snprintf(b, sizeof(b), "%s", p);
    for (char *q = b + 1; *q; q++) {
        if (*q == '/') { *q = 0; mkdir(b, 0755); *q = '/'; }
    }
    return mkdir(b, 0755);
}
static void find_udc(char *out, size_t n) {
    out[0] = 0;
    DIR *d = opendir("/sys/class/udc");
    if (!d) return;
    struct dirent *e;
    while ((e = readdir(d))) {
        if (e->d_name[0] == '.') continue;
        snprintf(out, n, "%s", e->d_name);
        break;
    }
    closedir(d);
}
int main(void) {
    mkdir("/proc",0755); mkdir("/sys",0755); mkdir("/dev",0755);
    mount("proc","/proc","proc",0,0);
    mount("sysfs","/sys","sysfs",0,0);
    mount("devtmpfs","/dev","devtmpfs",0,0);
    mkdir_p("/sys/kernel/config");
    mount("configfs","/sys/kernel/config","configfs",0,0);

    const char *g = "/sys/kernel/config/usb_gadget/g1";
    mkdir_p(g);
    wr("/sys/kernel/config/usb_gadget/g1/idVendor", "0x1d6b");
    wr("/sys/kernel/config/usb_gadget/g1/idProduct", "0x0104");
    wr("/sys/kernel/config/usb_gadget/g1/bcdDevice", "0x0100");
    wr("/sys/kernel/config/usb_gadget/g1/bcdUSB", "0x0200");
    mkdir_p("/sys/kernel/config/usb_gadget/g1/strings/0x409");
    wr("/sys/kernel/config/usb_gadget/g1/strings/0x409/serialnumber", "m10debug");
    wr("/sys/kernel/config/usb_gadget/g1/strings/0x409/manufacturer", "unihiker");
    wr("/sys/kernel/config/usb_gadget/g1/strings/0x409/product", "M10 debug console");
    mkdir_p("/sys/kernel/config/usb_gadget/g1/configs/c.1/strings/0x409");
    wr("/sys/kernel/config/usb_gadget/g1/configs/c.1/strings/0x409/configuration", "ACM");
    wr("/sys/kernel/config/usb_gadget/g1/configs/c.1/MaxPower", "250");
    mkdir_p("/sys/kernel/config/usb_gadget/g1/functions/acm.GS0");
    symlink("/sys/kernel/config/usb_gadget/g1/functions/acm.GS0",
            "/sys/kernel/config/usb_gadget/g1/configs/c.1/acm.GS0");
    char udc[64]; find_udc(udc, sizeof(udc));
    if (udc[0]) wr("/sys/kernel/config/usb_gadget/g1/UDC", udc);

    sleep(8);
    int tty = open("/dev/ttyGS0", O_WRONLY | O_NONBLOCK);
    int kmsg = open("/dev/kmsg", O_RDONLY | O_NONBLOCK);
    char buf[8192];
    for (;;) {
        if (tty >= 0) {
            const char *banner = "\r\n=== M10 DEBUG INITRAMFS READY ===\r\n";
            write(tty, banner, strlen(banner));
        }
        if (kmsg >= 0) {
            lseek(kmsg, 0, SEEK_SET);
            for (;;) {
                ssize_t n = read(kmsg, buf, sizeof(buf) - 1);
                if (n <= 0) break;
                buf[n] = 0;
                char *msg = strchr(buf, ';');
                msg = msg ? msg + 1 : buf;
                if (tty >= 0) write(tty, msg, strlen(msg));
            }
        }
        sleep(2);
    }
}
