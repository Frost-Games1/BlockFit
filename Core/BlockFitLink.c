#include "BlockFitLink.h"
#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

static struct sockaddr_in here(void) {
    struct sockaddr_in a; memset(&a, 0, sizeof a);
    a.sin_family = AF_INET; a.sin_port = htons(BF_PORT); a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    return a;
}
int bf_link_listen(void) {
    int fd = socket(AF_INET, SOCK_DGRAM, 0), yes = 1; if (fd < 0) return -1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof yes);
    fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK);
    struct sockaddr_in a = here();
    if (bind(fd, (struct sockaddr *)&a, sizeof a) < 0) { close(fd); return -1; }
    return fd;
}
int bf_link_receive(int fd, BFReading *out) {
    BFReading r; ssize_t n;
    while ((n = recv(fd, &r, sizeof r, 0)) >= 0) {
        if (n != (ssize_t)sizeof r || r.magic != BF_MAGIC || r.n > 3 || r.status > BF_STOPPED) continue;
        int ok = 1;
        for (int i = 0; i < r.n; i++) {
            const BFPiece *p = &r.pieces[i];
            if (p->w < 1 || p->w > 5 || p->h < 1 || p->h > 5 || p->slot > 2) { ok = 0; break; }
            for (int j = 0; j < 5; j++) if (p->m[j] >> (j < p->h ? p->w : 0)) ok = 0;
        }
        if (ok) { *out = r; return 1; }
    }
    return 0;
}
int bf_link_open(void) { return socket(AF_INET, SOCK_DGRAM, 0); }
void bf_link_send(int fd, const BFReading *r) {
    if (fd < 0) return;
    struct sockaddr_in a = here();
    sendto(fd, r, sizeof *r, 0, (struct sockaddr *)&a, sizeof a);
}
