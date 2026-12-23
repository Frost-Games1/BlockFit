// Block Fit core: reads the game from a screen picture, works out the best moves,
// and follows the game from one move to the next. Plain C, shared by the app and the broadcast part.
#ifndef BLOCKFITCORE_H
#define BLOCKFITCORE_H
#include <stdint.h>

#define BF_WIDTH 520      // pictures are shrunk to this width before reading
#define BF_PORT 47811     // the broadcast part talks to the app over this port, inside the phone only

typedef struct {
    uint8_t m[5];         // one bit mask per row, bit 0 = left
    uint8_t w, h;
    uint8_t slot;         // 0 left, 1 middle, 2 right
    uint8_t rgb[5][5][3];
} BFPiece;

enum { BF_NO_BOARD = 0, BF_OK = 1, BF_COVERED = 2, BF_STOPPED = 3 };

typedef struct {
    uint32_t magic;
    uint8_t status;
    uint8_t n;            // pieces found
    uint8_t rows[8];      // squares you can't place on: blocks and curtains
    uint8_t walls[8];     // the curtain squares among them: they never clear
    uint8_t rgb[64][3];
    BFPiece pieces[3];
} BFReading;
#define BF_MAGIC 0x42464C33u

typedef struct {
    uint8_t piece, x, y, lines, rowsCleared, colsCleared;
} BFMove;

typedef struct {
    BFReading cur;        // the position the hint is for
    BFReading cand;       // a new position we are not sure about yet
    int candTicks, badTicks;
    BFMove plan[3];       // what to do with the pieces, in order
    int planned;          // how many of them fit
    int hasMove;          // 1 = show the move, 0 = nothing fits / nothing read yet
    int shown;            // what the window should say: BF_OK, BF_NO_BOARD, BF_COVERED, BF_STOPPED
} BFTracker;

void bf_from_yuv(const uint8_t *y, int yStride, const uint8_t *cbcr, int cStride, int w, int h,
                 int fullRange, int bt709, uint8_t *rgba, int W, int H);
void bf_from_bgra(const uint8_t *src, int stride, int w, int h, uint8_t *rgba, int W, int H);
void bf_read(const uint8_t *rgba, int W, int H, BFReading *out);
int bf_solve(const uint8_t rows[8], const uint8_t walls[8], const BFPiece *pieces, int n, BFMove out[3]);
void bf_tracker_init(BFTracker *t);
int bf_track(BFTracker *t, const BFReading *r);   // returns 1 when the window must be redrawn
#endif
