// How the screen reader hands its readings to the app: small packets that never leave the phone.
#ifndef BLOCKFITLINK_H
#define BLOCKFITLINK_H
#include "BlockFitCore.h"
int bf_link_listen(void);                            // app side; returns a socket or -1
int bf_link_receive(int fd, BFReading *out);         // 1 = got a valid reading, 0 = nothing waiting
int bf_link_open(void);                              // screen reader side
void bf_link_send(int fd, const BFReading *r);
#endif
