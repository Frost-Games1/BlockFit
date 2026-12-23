// plays whole games through the tracker, with drags, hovers and mistakes, and checks every hint
#include "../Core/BlockFitCore.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static const uint8_t S[][5] = {{1},{3},{1,1},{7},{1,1,1},{15},{31},{1,1,1,1,1},{3,3},{7,7},{3,3,3},{7,7,7},{1,1,7},{7,1,1},{4,4,7},{7,4,4},{3,6},{6,3},{2,7},{7,2},{1,3},{3,1}};
static BFPiece mk(int slot) { BFPiece p; memset(&p, 0, sizeof p); memcpy(p.m, S[rand() % 22], 5); p.slot = slot; int a = 0; for (int i = 0; i < 5; i++) if (p.m[i]) { p.h = i + 1; a |= p.m[i]; } while (a >> p.w) p.w++; return p; }
static int feed(BFTracker *t, BFReading r, int k) { int c = 0; while (k--) c += bf_track(t, &r); return c; }
int main(int argc, char **argv) {
    srand(7); int games = argc > 1 ? atoi(argv[1]) : 40, moves = 0, wrong = 0, noisy = 0, rounds = 0;
    for (int g = 0; g < games; g++) {
        BFTracker t; bf_tracker_init(&t); BFReading r; memset(&r, 0, sizeof r); r.magic = BF_MAGIC; r.status = BF_OK;
        if (g % 3 == 1) for (int i = 0; i < 2; i++) r.walls[i] = r.rows[i] = 255;      // curtain over the top
        if (g % 6 == 1) for (int i = 6; i < 8; i++) r.walls[i] = r.rows[i] = 255;      // and the bottom
        for (int rd = 0; rd < 40; rd++) {
            r.n = 3; for (int i = 0; i < 3; i++) r.pieces[i] = mk(i);
            feed(&t, r, 3); rounds++;
            int dead = 0;
            while (r.n) {
                if (!t.hasMove) { dead = 1; break; }
                BFMove m = t.plan[0]; BFPiece p = t.cur.pieces[m.piece];
                assert(t.shown == BF_OK && t.cur.n == r.n && !memcmp(t.cur.rows, r.rows, 8));
                BFReading d = r; d.n--; for (int i = m.piece; i < d.n; i++) d.pieces[i] = r.pieces[i + 1];
                noisy += feed(&t, d, 20);                               // holding the piece, any length of time
                BFReading j = d; j.rows[rand() % 8] |= 1 << rand() % 8; j.rows[rand() % 8] |= 1 << rand() % 8;
                if (memcmp(j.rows, r.rows, 8)) noisy += feed(&t, j, 4);  // passing over the board
                if (rand() % 10 == 0) { BFReading b = { BF_MAGIC, BF_NO_BOARD }; feed(&t, b, 12); }   // an ad pops up
                int bx = m.x, by = m.y;
                if (rand() % 5 == 0) for (int q = 0; q < 50; q++) { int x = rand() % (9 - p.w), y = rand() % (9 - p.h), ok = 1; for (int i = 0; i < p.h; i++) if (r.rows[y + i] & p.m[i] << x) ok = 0; if (ok) { bx = x; by = y; break; } }
                for (int i = 0; i < p.h; i++) d.rows[by + i] |= p.m[i] << bx;
                int R = 0, C = 255; for (int i = 0; i < 8; i++) { if (d.rows[i] == 255 && !d.walls[i]) R |= 1 << i; C &= d.rows[i] & ~d.walls[i]; }
                if (R | C) { feed(&t, d, 1); for (int i = 0; i < 8; i++) d.rows[i] = R >> i & 1 ? 0 : d.rows[i] & ~C; }
                r = d; moves++; if (!r.n) { feed(&t, r, 2); break; }
                feed(&t, r, 6);
                if (t.cur.n != r.n || memcmp(t.cur.rows, r.rows, 8) || t.shown != BF_OK) wrong++;
            }
            if (dead) break;
        }
    }
    printf("%d games, %d rounds, %d moves: %d wrong hints, %d false jumps while dragging\n", games, rounds, moves, wrong, noisy);
    return wrong > 0 || noisy > moves / 1000;   // a rare blink while dragging is fine, a wrong hint is not
}
