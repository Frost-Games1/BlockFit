#include "BlockFitCore.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

typedef struct { const uint8_t *d; int W, H; } Pic;
static const uint8_t *px(const Pic *p, int x, int y) {
    if (x < 0) x = 0; if (y < 0) y = 0;
    if (x >= p->W) x = p->W - 1; if (y >= p->H) y = p->H - 1;
    return p->d + ((size_t)y * p->W + x) * 4;
}
static int clampi(int v, int a, int b) { return v < a ? a : v > b ? b : v; }
static int rnd(float v) { return (int)floorf(v + .5f); }

// ---------- picture conversion ----------
void bf_from_yuv(const uint8_t *Y, int ys, const uint8_t *C, int cs, int w, int h,
                 int full, int bt709, uint8_t *out, int W, int H) {
    float kr = bt709 ? 1.5748f : 1.402f, kb = bt709 ? 1.8556f : 1.772f;
    float gu = bt709 ? .1873f : .3441f, gv = bt709 ? .4681f : .7141f;
    for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
        int sx0 = (int)((int64_t)x * w / W), sx1 = (int)((int64_t)(x + 1) * w / W);
        int sy0 = (int)((int64_t)y * h / H), sy1 = (int)((int64_t)(y + 1) * h / H);
        if (sx1 <= sx0) sx1 = sx0 + 1; if (sy1 <= sy0) sy1 = sy0 + 1;
        int s = 0, n = 0;
        for (int j = sy0; j < sy1 && j < h; j++) for (int i = sx0; i < sx1 && i < w; i++) { s += Y[(size_t)j * ys + i]; n++; }
        const uint8_t *c = C + (size_t)((sy0 + sy1) / 4) * cs + ((sx0 + sx1) / 4) * 2;
        float l = n ? (float)s / n : 0, u = c[0] - 128.f, v = c[1] - 128.f;
        if (!full) { l = (l - 16) * 255.f / 219.f; u *= 255.f / 224.f; v *= 255.f / 224.f; }
        uint8_t *o = out + ((size_t)y * W + x) * 4;
        o[0] = (uint8_t)clampi(rnd(l + kr * v), 0, 255);
        o[1] = (uint8_t)clampi(rnd(l - gu * u - gv * v), 0, 255);
        o[2] = (uint8_t)clampi(rnd(l + kb * u), 0, 255);
        o[3] = 255;
    }
}
void bf_from_bgra(const uint8_t *src, int stride, int w, int h, uint8_t *out, int W, int H) {
    for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
        int sx0 = (int)((int64_t)x * w / W), sx1 = (int)((int64_t)(x + 1) * w / W);
        int sy0 = (int)((int64_t)y * h / H), sy1 = (int)((int64_t)(y + 1) * h / H);
        if (sx1 <= sx0) sx1 = sx0 + 1; if (sy1 <= sy0) sy1 = sy0 + 1;
        int a = 0, b = 0, c = 0, n = 0;
        for (int j = sy0; j < sy1 && j < h; j++) for (int i = sx0; i < sx1 && i < w; i++) {
            const uint8_t *p = src + (size_t)j * stride + i * 4; a += p[0]; b += p[1]; c += p[2]; n++; }
        uint8_t *o = out + ((size_t)y * W + x) * 4;
        if (!n) n = 1;
        o[0] = c / n; o[1] = b / n; o[2] = a / n; o[3] = 255;
    }
}

// ---------- reading the screen ----------
static int isDark(const float *p) { return (p[0] + p[1] + p[2]) / 3 < 62 && p[2] > p[0] + 15; }
static int darkPx(const uint8_t *p) { return p[0] + p[1] + p[2] < 186 && p[2] > p[0] + 15; }

static void longestRun(const float *v, int n, float th, int *b0, int *b1) {
    int tol = rnd(n * .02f), s = -1, last = -1; if (tol < 2) tol = 2;
    *b0 = *b1 = 0;
    for (int i = 0; i < n; i++) if (v[i] > th) {
        if (s < 0 || i - last > tol) { if (s >= 0 && last + 1 - s > *b1 - *b0) { *b0 = s; *b1 = last + 1; } s = i; }
        last = i;
    }
    if (s >= 0 && last + 1 - s > *b1 - *b0) { *b0 = s; *b1 = last + 1; }
}
static void avg(const Pic *P, float fx, float fy, int d, float *o) {
    int cx = rnd(fx), cy = rnd(fy), n = 0; o[0] = o[1] = o[2] = 0;
    for (int j = -d; j <= d; j++) for (int i = -d; i <= d; i++) {
        const uint8_t *p = px(P, cx + i, cy + j); o[0] += p[0]; o[1] += p[1]; o[2] += p[2]; n++; }
    for (int k = 0; k < 3; k++) o[k] /= n;
}
static float dist3(const float *a, const float *b) { return fabsf(a[0] - b[0]) + fabsf(a[1] - b[1]) + fabsf(a[2] - b[2]); }

static float gBg[3], gBB;   // tray background, set per picture (one reader thread only)
static int isPiecePx(const Pic *P, int x, int y) {
    const uint8_t *p = px(P, x, y);
    float k = (p[0] * gBg[0] + p[1] * gBg[1] + p[2] * gBg[2]) / gBB;
    if (k < .62f || k > 1.15f) return 1;
    return fabsf(p[0] - k * gBg[0]) + fabsf(p[1] - k * gBg[1]) + fabsf(p[2] - k * gBg[2]) > 20;
}
// a drawn curtain: deep purple. Purple blocks are much paler.
static int isCurtain(const uint8_t *p) { return p[2] > 115 && p[2] < 215 && p[1] < 75 && p[0] > 45 && p[0] < 115 && p[2] - p[0] > 55 && p[0] > p[1] + 8; }

// The board has a dark frame, and its left and right sides are dark all the way down whatever is on the board.
// Find those two long dark lines, about one board width apart.
static int findFrame(const Pic *P, float *x0, float *y0, float *x1, float *y1) {
    int W = P->W, H = P->H, first = -1, last = -1, ya = 0, yb = 0, best = 1 << 30;
    struct { int a, b; } *run = calloc(W, sizeof *run); if (!run) return 0;
    for (int x = 0; x < W; x++) {
        if (x > W * .12f && x < W * .88f) continue;
        int s = -1, l = -1, b0 = 0, b1 = 0;
        for (int y = 0; y <= H; y++) {
            int on = y < H && darkPx(px(P, x, y));
            if (on) { if (s < 0) s = y; l = y; }
            else if (s >= 0 && (y == H || y - l > 2)) { if (l + 1 - s > b1 - b0) { b0 = s; b1 = l + 1; } s = -1; }
        }
        if (b1 - b0 < W * .82f || b1 - b0 > W * 1.03f) continue;
        if (first < 0) first = x;
        last = x; run[x].a = b0; run[x].b = b1;
    }
    // the board is square: trust the side line that is just as long as the board is wide.
    // Badges and glows touching a corner make a line too long or too short.
    for (int x = 0; x < W && first >= 0; x++) if (run[x].b) {
        int off = abs((run[x].b - run[x].a) - (last + 1 - first));
        if (off < best) { best = off; ya = run[x].a; yb = run[x].b; }
    }
    free(run);
    if (first < 0 || last + 1 - first < W * .85f || abs((yb - ya) - (last + 1 - first)) > W * .06f) return 0;
    *x0 = first; *x1 = last + 1; *y0 = ya; *y1 = yb; return 1;
}
// the floating window has a lime edge, so we can tell when it sits on top of the board or pieces
static int isMarker(const uint8_t *p) { return p[0] > 165 && p[0] < 225 && p[1] > 225 && p[2] < 105; }

void bf_read(const uint8_t *rgba, int W, int H, BFReading *out) {
    Pic P = { rgba, W, H };
    memset(out, 0, sizeof *out); out->magic = BF_MAGIC; out->status = BF_NO_BOARD;
    float *v = malloc(sizeof(float) * (W > H ? W : H)); uint8_t *flag = calloc(W + H, 1);
    if (!v || !flag) { free(v); free(flag); return; }
    int a, b; float x0, x1, y0, y1; int framed = findFrame(&P, &x0, &y0, &x1, &y1);
    if (!framed) {      // no clear frame: go by where the empty squares are
    for (int y = 0; y < H; y++) { int n = 0; for (int x = 0; x < W; x++) n += darkPx(px(&P, x, y)); v[y] = (float)n / W; }
    longestRun(v, H, .08f, &a, &b); y0 = a; y1 = b;
    for (int x = 0; x < W; x++) { int n = 0; for (int y = a; y < b; y++) n += darkPx(px(&P, x, y)); v[x] = (float)n / (b - a > 0 ? b - a : 1); }
    longestRun(v, W, .08f, &a, &b); x0 = a; x1 = b;
    }
    if (x1 - x0 < W * .5f || y1 - y0 < W * .4f) goto done;
    {
        float size = x1 - x0, yc = (y0 + y1) / 2, inset = size * .009f;
        y0 = fmaxf(0, yc - size / 2); y1 = fminf(H, y0 + size);
        x0 += inset; x1 -= inset; y0 += inset; y1 -= inset;
    }
    float cw = (x1 - x0) / 8, ch = (y1 - y0) / 8;
    float cell[64][3], best = 1e9f; int E = -1; const float ref[3] = { 32, 37, 79 };
    int d = (int)(cw * .2f); if (d < 1) d = 1;
    for (int k = 0; k < 64; k++) {
        avg(&P, x0 + ((k & 7) + .5f) * cw, y0 + ((k >> 3) + .5f) * ch, d, cell[k]);
        float de = dist3(cell[k], ref);
        if (isDark(cell[k]) && de < best) { best = de; E = k; }
    }
    if (E < 0 && !framed) goto done;
    float empty[3] = { ref[0], ref[1], ref[2] };
    if (E >= 0) memcpy(empty, cell[E], sizeof empty);
    for (int k = 0; k < 64; k++) {
        int isEmpty = dist3(cell[k], empty) < 24;
        if (isEmpty) {   // same colour as an empty cell, but with a lit top edge: still a block
            float q[3]; avg(&P, x0 + ((k & 7) + .5f) * cw, y0 + ((k >> 3) + .085f) * ch, 1, q);
            if (q[0] + q[1] + q[2] > cell[k][0] + cell[k][1] + cell[k][2] + 60) isEmpty = 0;
        }
        if (!isEmpty) { out->rows[k >> 3] |= 1 << (k & 7); for (int c = 0; c < 3; c++) out->rgb[k][c] = (uint8_t)cell[k][c]; }
    }
    // curtains: squares that are mostly deep purple, plus the ones next to them where the counter
    // or chain hides part of the purple. Anything with no purple in it is not behind a curtain.
    float purple[64];
    for (int k = 0; k < 64; k++) {
        int n = 0, t = 0;
        for (int j = 2; j < 15; j++) for (int i = 2; i < 15; i++) { t++; n += isCurtain(px(&P, rnd(x0 + ((k & 7) + i / 16.f) * cw), rnd(y0 + ((k >> 3) + j / 16.f) * ch))); }
        purple[k] = (float)n / t;
    }
    for (int k = 0; k < 64; k++) {
        int x = k & 7, y = k >> 3, wall = purple[k] > .55f;
        if (!wall && purple[k] > .12f)
            wall = (x && purple[k - 1] > .55f) || (x < 7 && purple[k + 1] > .55f) || (y && purple[k - 8] > .55f) || (y < 7 && purple[k + 8] > .55f);
        if (wall) { out->walls[y] |= 1 << x; out->rows[y] |= 1 << x; }
    }
    int sy = rnd(y1 + ch * .55f), ey = rnd(y1 + (y1 - y0) * .33f);
    if (ey > H) ey = H; if (sy >= ey) goto done;
    // is our own window in the way?
    // look for a long, thin lime line: lime blocks are thick, so they don't count
    int t = (int)(cw * .3f), found = 0;
    for (int y = (int)y0; y < ey && !found; y++) for (int x = 0, run = 0; x < W; x++) {
        run = isMarker(px(&P, x, y)) && !isMarker(px(&P, x, y - t)) && !isMarker(px(&P, x, y + t)) ? run + 1 : 0;
        if (run > cw * 1.5f) { found = 1; break; }
    }
    if (found) { out->status = BF_COVERED; goto done; }
    out->status = BF_OK;
    for (int c = 0; c < 3; c++) {
        int hist[256] = { 0 }, n = 0, s = 0, m = 0;
        for (int y = sy; y < ey; y += 4) for (int x = 0; x < W; x += 4) { hist[px(&P, x, y)[c]]++; n++; }
        while (m < 255 && (s += hist[m]) <= n / 2) m++;
        gBg[c] = m;
    }
    gBB = gBg[0] * gBg[0] + gBg[1] * gBg[1] + gBg[2] * gBg[2]; if (gBB < 1) gBB = 1;
    uint8_t *skip = flag, *on = flag + H;
    for (int y = sy; y < ey; y++) { int n = 0; for (int x = 0; x < W; x += 2) n += isPiecePx(&P, x, y); skip[y] = n > W / 2 * .85f; }   // a glow or border right across; three 5-long pieces reach .71
    // screen recordings are blurry, so a column or row only counts with a solid stretch of piece in it, not stray specks
    float cs = cw * .39f; int solid = (int)(cs * .5f); if (solid < 1) solid = 1;
    for (int x = 0; x < W; x++) for (int y = sy, run = 0; y < ey && !on[x]; y++) { run = !skip[y] && isPiecePx(&P, x, y) ? run + 1 : 0; if (run >= solid) on[x] = 1; }
    int cl[64][2], nc = 0;
    for (int x = 0, s = -1; x <= W; x++) {
        int o = x < W && on[x];
        if (o && s < 0) s = x;
        if (!o && s >= 0) {
            if (nc && s - cl[nc - 1][1] < cw * .2f) cl[nc - 1][1] = x;
            else if (nc < 64) { cl[nc][0] = s; cl[nc][1] = x; nc++; }
            s = -1;
        }
    }
    for (int i = 0; i < nc && out->n < 3; i++) {
        int c0 = cl[i][0], c1 = cl[i][1], w = c1 - c0, ya = 0, yb = 0;
        if (w <= cw * .2f || w >= cs * 5.8f) continue;
        // a piece is one solid band of rows: take the tallest one, so a thin line above or below can't stretch it
        for (int y = sy, from = -1, last = -1; y <= ey; y++) {
            int in = 0;
            if (y < ey && !skip[y]) for (int x = c0, run = 0; x < c1 && !in; x++) { run = isPiecePx(&P, x, y) ? run + 1 : 0; in = run >= solid; }
            if (in) { if (from < 0) from = y; last = y; }
            else if (from >= 0 && (y == ey || y - last > cs * .2f)) { if (last - from > yb - ya) { ya = from; yb = last; } from = -1; }
        }
        if (yb <= ya) continue;
        int h = yb - ya + 1, kx = clampi(rnd(w / cs), 1, 5), ky = clampi(rnd(h / cs), 1, 5);
        BFPiece p; memset(&p, 0, sizeof p); int any = 0;
        int dd = (int)((float)w / kx * .2f); if (dd < 1) dd = 1;
        for (int r = 0; r < ky; r++) for (int j = 0; j < kx; j++) {
            float fx = c0 + (j + .5f) * w / kx, fy = ya + (r + .5f) * h / ky; int n = 0, t = 0;
            for (int q = -dd; q <= dd; q++) for (int u = -dd; u <= dd; u++) { t++; n += isPiecePx(&P, rnd(fx) + u, rnd(fy) + q); }
            if (n * 2 > t) { float col[3]; avg(&P, fx, fy, dd, col); p.m[r] |= 1 << j; any = 1; for (int c = 0; c < 3; c++) p.rgb[r][j][c] = (uint8_t)col[c]; }
        }
        if (!any || !p.m[0] || !p.m[ky - 1]) continue;
        p.w = kx; p.h = ky;
        float mid = ((c0 + c1) / 2.f - x0) / (cw * 8);
        p.slot = mid < 1 / 3.f ? 0 : mid < 2 / 3.f ? 1 : 2;
        out->pieces[out->n++] = p;
    }
done:
    free(v); free(flag);
}

// ---------- solver ----------
#define PC(v) __builtin_popcount(v)
static int place(const uint8_t *b, const uint8_t *wall, const BFPiece *p, int x, int y, uint8_t *n, uint8_t *rows, uint8_t *cols) {
    for (int i = 0; i < p->h; i++) if (b[y + i] & (p->m[i] << x)) return -1;
    memcpy(n, b, 8); for (int i = 0; i < p->h; i++) n[y + i] |= p->m[i] << x;
    int R = 0, C = 255; for (int i = 0; i < 8; i++) { if (n[i] == 255 && !wall[i]) R |= 1 << i; C &= n[i] & ~wall[i]; }
    if (R | C) for (int i = 0; i < 8; i++) n[i] = (R >> i & 1) ? 0 : n[i] & ~C;
    *rows = R; *cols = C; return PC(R) + PC(C);
}
static int evalB(const uint8_t *r) {
    int filled = 0, holes = 0, t = 0, f3 = 0, f2 = 0, h5 = 0, v5 = 0;
    for (int y = 0; y < 8; y++) {
        int row = r[y], up = y ? r[y - 1] : 255, dn = y < 7 ? r[y + 1] : 255; filled += PC(row);
        holes += PC(~row & 255 & up & dn & ((row << 1) | 1) & ((row >> 1) | 128));
        int x = (row << 1) | 1 | 512; t += PC((x ^ (x >> 1)) & 511);
        t += PC((up ^ row) & 255); if (y == 7) t += PC((row ^ 255) & 255);
        int e = ~row & 255; if (e & e >> 1 & e >> 2 & e >> 3 & e >> 4) h5 = 1;
        if (y < 7) { int q = ~(row | r[y + 1]) & 255; if (q & q >> 1) f2 = 1; }
        if (y < 6) { int q = ~(row | r[y + 1] | r[y + 2]) & 255; if (q & q >> 1 & q >> 2) f3 = 1; }
        if (y < 4 && (~(row | r[y + 1] | r[y + 2] | r[y + 3] | r[y + 4]) & 255)) v5 = 1;
    }
    return (64 - filled) * 3 - holes * 30 - t * 4 + (f3 ? 0 : -90) + (f2 ? 0 : -200) + (h5 ? 0 : -35) + (v5 ? 0 : -35);
}
// the best few ways to play this round, kept so they can be compared on what might come next
#define KEEP 10        // boards to compare
#define DEALS 6        // made-up rounds to try on each
#define STUCK 1000     // cost of each made-up piece that would not fit
typedef struct { long s; uint8_t b[8]; BFMove m[3]; } Final;
typedef struct { const BFPiece *p; const uint8_t *wall; int n; BFMove cur[3], best[3]; int bestN; long bestS; Final top[KEEP]; int nTop; } Search;

// every shape the game hands out
static const uint8_t SHAPES[][5] = { {1},{3},{1,1},{7},{1,1,1},{15},{1,1,1,1},{31},{1,1,1,1,1},{3,3},{7,7},{3,3,3},{7,7,7},
    {1,3},{2,3},{3,1},{3,2},{1,1,7},{4,4,7},{7,1,1},{7,4,4},{1,1,3},{2,2,3},{3,1,1},{3,2,2},{7,1},{7,4},{1,7},{4,7},
    {3,6},{6,3},{1,3,2},{2,3,1},{7,2},{2,7},{1,3,1},{2,3,2} };
#define NSHAPES (int)(sizeof SHAPES / sizeof *SHAPES)
static void dfs(Search *s, const uint8_t *b, int used, int k, long acc, int streak) {
    int any = 0;
    if (k < s->n) for (int i = 0; i < s->n; i++) {
        if (used >> i & 1) continue;
        const BFPiece *p = &s->p[i]; int same = 0;
        for (int j = 0; j < i; j++) if (!(used >> j & 1) && p->h == s->p[j].h && !memcmp(p->m, s->p[j].m, 5)) same = 1;
        if (same) continue;
        for (int y = 0; y <= 8 - p->h; y++) for (int x = 0; x <= 8 - p->w; x++) {
            uint8_t n[8], R, C; int l = place(b, s->wall, p, x, y, n, &R, &C); if (l < 0) continue;
            any = 1; s->cur[k] = (BFMove){ i, x, y, l, R, C };
            dfs(s, n, used | 1 << i, k + 1, acc + (l ? 100 * l + 40 * l * (l - 1) + (streak ? 50 : 0) : 0), l > 0);
        }
    }
    if (!any) {
        long v = acc + evalB(b) - 100000L * (s->n - k);
        if (k == s->n) {
            int i = s->nTop < KEEP ? s->nTop : v > s->top[KEEP - 1].s ? KEEP - 1 : -1, dup = 0;
            for (int j = 0; j < s->nTop && i >= 0 && !dup; j++) dup = s->top[j].s == v && !memcmp(s->top[j].b, b, 8);
            if (i >= 0 && !dup) {
                if (s->nTop < KEEP) s->nTop++;
                for (; i > 0 && s->top[i - 1].s < v; i--) s->top[i] = s->top[i - 1];
                s->top[i].s = v; memcpy(s->top[i].b, b, 8); memcpy(s->top[i].m, s->cur, sizeof s->cur);
            }
        }
        if (v > s->bestS) { s->bestS = v; s->bestN = k; memcpy(s->best, s->cur, sizeof s->best); }
    }
}
static uint32_t nextRandom(uint32_t *r) { *r ^= *r << 13; *r ^= *r >> 17; *r ^= *r << 5; return *r; }
static BFPiece shape(int i) {
    BFPiece p; memset(&p, 0, sizeof p); memcpy(p.m, SHAPES[i], 5);
    int a = 0; for (int j = 0; j < 5; j++) if (p.m[j]) { p.h = j + 1; a |= p.m[j]; }
    while (a >> p.w) p.w++;
    return p;
}
int bf_solve(const uint8_t rows[8], const uint8_t walls[8], const BFPiece *pieces, int n, BFMove out[3]) {
    Search s = { .p = pieces, .wall = walls, .n = n, .bestS = -(1L << 30) };
    dfs(&s, rows, 0, 0, 0, 0);
    if (s.nTop > 1) {
        // Look past this round: deal the same made-up next pieces to each of the best boards,
        // play them, and pick the board that copes best on average.
        int tries = s.nTop; long sum[KEEP] = { 0 }; uint32_t seed = 2463534242u;
        for (int d = 0; d < DEALS; d++) {
            BFPiece q[3]; for (int i = 0; i < 3; i++) q[i] = shape(nextRandom(&seed) % NSHAPES);
            for (int i = 0; i < tries; i++) {
                Search f = { .p = q, .wall = walls, .n = 3, .bestS = -(1L << 30) };
                dfs(&f, s.top[i].b, 0, 0, 0, 0);
                sum[i] += f.bestN == 3 ? f.bestS : -(long)STUCK * (3 - f.bestN);
            }
        }
        long best = -(1L << 40);
        for (int i = 0; i < tries; i++) { long v = s.top[i].s * DEALS + sum[i]; if (v > best) { best = v; memcpy(s.best, s.top[i].m, sizeof s.best); } }
    }
    memcpy(out, s.best, sizeof(BFMove) * 3);
    return s.bestN;
}

// ---------- following the game ----------
static int samePiece(const BFPiece *a, const BFPiece *b) { return a->slot == b->slot && a->h == b->h && !memcmp(a->m, b->m, 5); }
static int samePos(const BFReading *a, const BFReading *b) {
    if (a->n != b->n || memcmp(a->rows, b->rows, 8) || memcmp(a->walls, b->walls, 8)) return 0;
    for (int i = 0; i < a->n; i++) if (!samePiece(&a->pieces[i], &b->pieces[i])) return 0;
    return 1;
}
// are b's pieces the ones a has, with exactly one gone? returns the index of the missing one, or -1
static int oneGone(const BFReading *a, const BFReading *b) {
    if (b->n != a->n - 1) return -1;
    int gone = -1;
    for (int i = 0, j = 0; i < a->n; i++) {
        if (j < b->n && samePiece(&a->pieces[i], &b->pieces[j])) j++;
        else if (gone < 0) gone = i; else return -1;
    }
    return gone;
}
void bf_tracker_init(BFTracker *t) { memset(t, 0, sizeof *t); t->shown = BF_NO_BOARD; }

int bf_track(BFTracker *t, const BFReading *r) {
    if (r->status != BF_OK) {
        t->candTicks = 0;
        int wait = r->status == BF_NO_BOARD ? 8 : r->status == BF_COVERED ? 3 : 1;
        if (++t->badTicks < wait || t->shown == r->status) return 0;
        t->shown = r->status; return 1;
    }
    t->badTicks = 0;
    int back = t->shown != BF_OK && t->cur.magic == BF_MAGIC && samePos(&t->cur, r);
    if (back) { t->shown = BF_OK; t->candTicks = 0; return 1; }
    if (t->cur.magic == BF_MAGIC && samePos(&t->cur, r)) { t->candTicks = 0; return 0; }
    if (r->n == 0) { t->candTicks = 0; return 0; }              // between rounds
    int need = 3, onPlan = 0, gone = t->cur.magic == BF_MAGIC ? oneGone(&t->cur, r) : -1;
    if (gone >= 0) {
        if (!memcmp(r->rows, t->cur.rows, 8)) { t->candTicks = 0; return 0; }   // the piece is in your finger
        need = 5;                                                               // could be hovering: be patient
        if (t->hasMove && gone == t->plan[0].piece) {
            uint8_t n[8], R, C;
            if (place(t->cur.rows, t->cur.walls, &t->cur.pieces[gone], t->plan[0].x, t->plan[0].y, n, &R, &C) >= 0 && !memcmp(n, r->rows, 8)) { need = 2; onPlan = 1; }
        }
    }
    if (t->candTicks && samePos(&t->cand, r)) t->candTicks++; else { t->cand = *r; t->candTicks = 1; }
    if (t->candTicks < need) return 0;
    t->cur = *r; t->candTicks = 0; t->shown = BF_OK;
    if (onPlan && t->planned > 1) {        // you did what it said: carry on with the same plan
        for (int i = 1; i < t->planned; i++) { t->plan[i - 1] = t->plan[i]; if (t->plan[i - 1].piece > gone) t->plan[i - 1].piece--; }
        t->planned--;
    } else t->planned = bf_solve(r->rows, r->walls, r->pieces, r->n, t->plan);
    t->hasMove = t->planned > 0;
    return 1;
}
