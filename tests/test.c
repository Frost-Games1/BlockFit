// usage: test W H rgbfile...   raw RGB pictures, prints what was read; -y goes through YUV like the phone does
#include "../Core/BlockFitCore.h"
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <math.h>
int main(int c, char **v) {
    int w = atoi(v[1]), h = atoi(v[2]);
    for (int f = 3; f < c; f++) {
        uint8_t *rgb = malloc(w * h * 3); FILE *q = fopen(v[f], "rb"); if (fread(rgb, 1, w * h * 3, q) == 0) return 1; fclose(q);
        uint8_t *Y = malloc(w * h), *C = malloc(w * (h + 2));
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { uint8_t *p = rgb + (y * w + x) * 3; float l = .2126f * p[0] + .7152f * p[1] + .0722f * p[2]; Y[y * w + x] = (uint8_t)(l + .5f);
            if (!(x & 1) && !(y & 1)) { C[y / 2 * w + x] = (uint8_t)(128.5f + (p[2] - l) / 1.8556f); C[y / 2 * w + x + 1] = (uint8_t)(128.5f + (p[0] - l) / 1.5748f); } }
        int W = BF_WIDTH, H = (int)((long)h * W / w); uint8_t *o = malloc(W * H * 4); BFReading r;
        clock_t t0 = clock(); bf_from_yuv(Y, w, C, w, w, h, 1, 1, o, W, H); bf_read(o, W, H, &r); clock_t t1 = clock();
        BFMove m[3]; int n = r.status == BF_OK ? bf_solve(r.rows, r.walls, r.pieces, r.n, m) : 0; clock_t t2 = clock();
        printf("%s %d ", v[f], r.status); for (int i = 0; i < 8; i++) printf("%d%s", r.rows[i], i < 7 ? "," : " ");
        for (int i = 0; i < r.n; i++) { printf("%d:", r.pieces[i].slot); for (int j = 0; j < r.pieces[i].h; j++) printf("%d%s", r.pieces[i].m[j], j < r.pieces[i].h - 1 ? "," : "|"); }
        if (getenv("V")) { printf(" walls"); for (int i = 0; i < 8; i++) printf(" %d", r.walls[i]); }
        int L = 0; for (int i = 0; i < n; i++) { L += m[i].lines; if (getenv("V")) printf(" [s%d x%d y%d]", r.pieces[m[i].piece].slot, m[i].x, m[i].y); }
        printf(" lines%d", L); if (getenv("V")) printf(" read%ldms solve%ldms", (t1 - t0) / 1000, (t2 - t1) / 1000); puts("");
        free(rgb); free(Y); free(C); free(o);
    }
}
