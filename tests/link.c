// checks that readings get from the screen reader to the app, and that junk is ignored
#include "../Core/BlockFitLink.h"
#include <arpa/inet.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>
#define CHECK(x) if (!(x)) { printf("failed: %s\n", #x); return 1; }
int main(void) {
    int in = bf_link_listen(), out = bf_link_open(); CHECK(in >= 0 && out >= 0);
    BFReading a, b; memset(&a, 0, sizeof a); a.magic = BF_MAGIC; a.status = BF_OK; a.n = 1; a.rows[3] = 77; a.pieces[0].w = 2; a.pieces[0].h = 1; a.pieces[0].m[0] = 3;
    CHECK(bf_link_receive(in, &b) == 0);
    BFReading bad = a; bad.n = 9; bf_link_send(out, &bad); bad = a; bad.pieces[0].w = 200; bf_link_send(out, &bad); bad = a; bad.magic = 1; bf_link_send(out, &bad);
    bad = a; bad.pieces[0].m[0] = 255; bf_link_send(out, &bad);
    bf_link_send(out, &a); usleep(20000);
    CHECK(bf_link_receive(in, &b) == 1 && !memcmp(&a, &b, sizeof a)); CHECK(bf_link_receive(in, &b) == 0);
    close(in); CHECK((in = bf_link_listen()) >= 0); bf_link_send(out, &a); usleep(20000); CHECK(bf_link_receive(in, &b) == 1);
    printf("link ok, %zu bytes per reading\n", sizeof a); return 0;
}
