// ddc: minimal DDC/CI for an external monitor on an Apple Silicon Mac, plus Xbox power-on over the LAN.
//   ddc get <vcp_hex> | set <vcp_hex> <value> | caps | dump
//   ddc xboxon <live_id> [ip] | xboxstatus [ip] | xboxfind
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

typedef CFTypeRef IOAVServiceRef;
extern IOAVServiceRef IOAVServiceCreateWithService(CFAllocatorRef, io_service_t);
extern IOReturn IOAVServiceReadI2C(IOAVServiceRef, uint32_t chip, uint32_t offset, void *buf, uint32_t len);
extern IOReturn IOAVServiceWriteI2C(IOAVServiceRef, uint32_t chip, uint32_t offset, void *buf, uint32_t len);

// ---- DDC/CI ----

// Apple Silicon drops the first I2C write of a burst, so every packet is sent twice.
static int write_pkt(IOAVServiceRef av, uint8_t *payload, int n) {
    uint8_t buf[40]; buf[0] = 0x80 | n; memcpy(buf + 1, payload, n);
    uint8_t chk = 0x6E ^ 0x51; for (int i = 0; i <= n; i++) chk ^= buf[i];
    buf[n + 1] = chk;
    IOReturn r = 0;
    for (int i = 0; i < 2; i++) { usleep(10000); r = IOAVServiceWriteI2C(av, 0x37, 0x51, buf, n + 2); }
    return r == 0 ? 0 : -1;
}

// 0 = ok, 1 = unsupported code, -1 = no answer
static int vcp_get(IOAVServiceRef av, uint8_t code, int *cur, int *max) {
    for (int attempt = 0; attempt < 3; attempt++) {
        uint8_t p[2] = {0x01, code};
        if (write_pkt(av, p, 2)) continue;
        usleep(50000);
        uint8_t r[12] = {0};
        if (IOAVServiceReadI2C(av, 0x37, 0, r, 12) != 0) continue;
        // reply: 6E 88 02 result code type maxH maxL curH curL checksum
        if (r[2] != 0x02 || r[4] != code) continue;
        if (r[3] != 0) return 1;
        *max = (r[6] << 8) | r[7]; *cur = (r[8] << 8) | r[9];
        return 0;
    }
    return -1;
}

static int vcp_set(IOAVServiceRef av, uint8_t code, int v) {
    uint8_t p[4] = {0x03, code, (v >> 8) & 0xFF, v & 0xFF};
    return write_pkt(av, p, 4);
}

// The first external display that really answers a DDC read (brightness).
static IOAVServiceRef find_external(void) {
    io_iterator_t it;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &it) != KERN_SUCCESS) return NULL;
    io_service_t s; IOAVServiceRef found = NULL;
    while (!found && (s = IOIteratorNext(it))) {
        CFStringRef loc = IORegistryEntryCreateCFProperty(s, CFSTR("Location"), kCFAllocatorDefault, 0);
        if (loc && CFStringCompare(loc, CFSTR("External"), 0) == kCFCompareEqualTo) {
            IOAVServiceRef av = IOAVServiceCreateWithService(kCFAllocatorDefault, s);
            int c, m;
            if (av && vcp_get(av, 0x10, &c, &m) == 0) found = av;
            else if (av) CFRelease(av);
        }
        if (loc) CFRelease(loc);
        IOObjectRelease(s);
    }
    IOObjectRelease(it);
    return found;
}

static void caps(IOAVServiceRef av) {
    char out[4096] = {0}; int off = 0;
    while (off < 4000) {
        uint8_t p[3] = {0xF3, (off >> 8) & 0xFF, off & 0xFF};
        write_pkt(av, p, 3); usleep(60000);
        uint8_t r[40] = {0};
        if (IOAVServiceReadI2C(av, 0x37, 0, r, 38) != 0) break;
        int len = (r[1] & 0x7F) - 3; // minus opcode and offset
        if (len <= 0) break;
        memcpy(out + off, r + 5, len); off += len;
    }
    printf("%s\n", out);
}

// ---- Xbox (SmartGlass protocol, UDP 5050) ----

static int udp_socket(int timeout_ms) {
    int s = socket(AF_INET, SOCK_DGRAM, 0), one = 1;
    setsockopt(s, SOL_SOCKET, SO_BROADCAST, &one, sizeof one);
    struct timeval tv = {.tv_sec = timeout_ms / 1000, .tv_usec = (timeout_ms % 1000) * 1000};
    setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
    return s;
}

// Sends to the given IP (if any) and to the broadcast address, so a changed DHCP lease still works.
static int send_both(int s, const uint8_t *pkt, int n, const char *ip) {
    const char *dst[] = {ip, "255.255.255.255"}; int ok = 0;
    for (int d = 0; d < 2; d++) {
        if (!dst[d] || !*dst[d]) continue;
        struct sockaddr_in a = {.sin_family = AF_INET, .sin_port = htons(5050)};
        inet_pton(AF_INET, dst[d], &a.sin_addr);
        if (sendto(s, pkt, n, 0, (struct sockaddr *)&a, sizeof a) > 0) ok = 1;
    }
    return ok;
}

// Powers on a console that is in Sleep mode: the "power on" packet carries its Live ID.
static int xbox_on(const char *liveid, const char *ip) {
    uint8_t pkt[64]; int n = (int)strlen(liveid), ok = 0;
    if (n == 0 || n > 40) return 1;
    pkt[0] = 0xDD; pkt[1] = 0x02; pkt[2] = 0; pkt[3] = n + 3; pkt[4] = 0; pkt[5] = 0;
    pkt[6] = 0; pkt[7] = n; memcpy(pkt + 8, liveid, n); pkt[8 + n] = 0;
    int s = udp_socket(500);
    for (int k = 0; k < 5; k++) { ok |= send_both(s, pkt, 9 + n, ip); usleep(200000); }
    close(s);
    return ok ? 0 : 1;
}

static const uint8_t discovery[] = {0xdd, 0x00, 0x00, 0x0a, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x04, 0x00, 0x00, 0x00, 0x02};

// 0 if a console that is on answers the discovery request.
static int xbox_status(const char *ip) {
    int s = udp_socket(700);
    for (int k = 0; k < 2; k++) {
        send_both(s, discovery, sizeof discovery, ip);
        uint8_t r[2048];
        if (recv(s, r, sizeof r, 0) >= 2 && r[0] == 0xdd && r[1] == 0x01) { close(s); return 0; }
    }
    close(s);
    return 1;
}

// Prints "ip  name  live_id" for every console that is on. The Live ID is the subject of the
// certificate in the discovery reply (the last commonName in it).
static int xbox_find(void) {
    int s = udp_socket(1500), found = 0;
    send_both(s, discovery, sizeof discovery, NULL);
    for (;;) {
        uint8_t r[4096]; struct sockaddr_in from; socklen_t fl = sizeof from;
        ssize_t n = recvfrom(s, r, sizeof r, 0, (struct sockaddr *)&from, &fl);
        if (n < 0) break;
        if (n < 16 || r[0] != 0xdd || r[1] != 0x01) continue;
        // payload: flags(4) type(2), then name and uuid as [len(2) bytes 0], last_error(4), cert [len(2) der]
        size_t p = 12; char name[128] = "?"; char id[64] = "?";
        if (p + 2 <= (size_t)n) {
            size_t l = (r[p] << 8) | r[p + 1];
            if (l < sizeof name && p + 2 + l <= (size_t)n) { memcpy(name, r + p + 2, l); name[l] = 0; }
        }
        for (ssize_t i = n - 6; i >= 0; i--) {
            if (r[i] == 0x55 && r[i + 1] == 0x04 && r[i + 2] == 0x03) {
                size_t l = r[i + 4];
                if (l < sizeof id && i + 5 + (ssize_t)l <= n) { memcpy(id, r + i + 5, l); id[l] = 0; }
                break;
            }
        }
        printf("%s  %s  %s\n", inet_ntoa(from.sin_addr), name, id);
        found++;
    }
    close(s);
    return found ? 0 : 1;
}

int main(int argc, char **argv) {
    if (argc >= 3 && !strcmp(argv[1], "xboxon")) return xbox_on(argv[2], argc >= 4 ? argv[3] : NULL);
    if (argc >= 2 && !strcmp(argv[1], "xboxstatus")) return xbox_status(argc >= 3 ? argv[2] : NULL);
    if (argc >= 2 && !strcmp(argv[1], "xboxfind")) return xbox_find();

    IOAVServiceRef av = find_external();
    if (!av) { fprintf(stderr, "external monitor not found\n"); return 1; }
    if (argc >= 3 && !strcmp(argv[1], "get")) {
        int c, m, r = vcp_get(av, strtol(argv[2], NULL, 16), &c, &m);
        if (r == 0) printf("%d (max %d)\n", c, m); else printf(r == 1 ? "unsupported\n" : "error\n");
        return r;
    }
    if (argc >= 4 && !strcmp(argv[1], "set")) return vcp_set(av, strtol(argv[2], NULL, 16), atoi(argv[3]));
    if (argc >= 2 && !strcmp(argv[1], "caps")) { caps(av); return 0; }
    if (argc >= 2 && !strcmp(argv[1], "dump")) {
        for (int code = 0x01; code <= 0xFF; code++) {
            int c, m; if (vcp_get(av, code, &c, &m) == 0) printf("%02X=%d/%d\n", code, c, m);
        }
        return 0;
    }
    fprintf(stderr, "usage: ddc get <hex> | set <hex> <value> | caps | dump | xboxon <live_id> [ip] | xboxstatus [ip] | xboxfind\n");
    return 1;
}
