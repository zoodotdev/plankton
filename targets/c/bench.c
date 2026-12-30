#define _POSIX_C_SOURCE 200809L
#include "plankton.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

enum { NEAR, JUMP, FRONT, MIDDLE, GROW, SHRINK, MODES, STEPS = 128 };
static const char *const names[] = {"near",   "jump", "front",
                                    "middle", "grow", "shrink"};
static double now_us(void) {
  struct timespec t;
  if (clock_gettime(CLOCK_MONOTONIC, &t))
    abort();
  return t.tv_sec * 1e6 + t.tv_nsec / 1000.;
}
static int compare(const void *a, const void *b) {
  double x = *(const double *)a, y = *(const double *)b;
  return (x > y) - (x < y);
}
static pk_entry input(const char *name, size_t handle, size_t value) {
  return (pk_entry){
      .name = name, .handle = handle, .value = value, .rank = PK_NORMAL};
}
static void block(pk_snapshot v, const char *name, uintptr_t first) {
  pk_values xs = pk_read(v, name);
  assert(xs.count == 4 && xs.data[0] == first && xs.data[1] == 1 &&
         xs.data[2] == 2 && xs.data[3] == 3);
}
static void bench(size_t n) {
  char (*keys)[24] = calloc(n + STEPS, sizeof *keys);
  pk_entry *entries = calloc(5 * n, sizeof *entries);
  pk_store *base = pk_create();
  assert(base && entries && keys);
  for (size_t i = 0; i < n + STEPS; ++i)
    snprintf(keys[i], sizeof keys[i], "%zu", i);
  for (size_t i = 0; i < n; ++i) {
    entries[5 * i] = (pk_entry){.owner = true, .name = keys[i]};
    for (size_t j = 0; j < 4; ++j)
      entries[5 * i + j + 1] = input(keys[i], 4 * i + j, j);
  }
  pk_splice initial = {0, 0, entries, 5 * n};
  pk_snapshot start =
      pk_commit(base, (pk_snapshot){0}, &(pk_batch){&initial, 1});
  assert(start.status == PK_OK);
  for (int mode = 0; mode < MODES; ++mode) {
    size_t far = mode == NEAR ? 1 : n - 1;
    pk_entry rows[STEPS];
    pk_splice edits[STEPS];
    for (size_t j = 0; j < STEPS; ++j) {
      size_t i = (j % 2) * far;
      if (mode == GROW) {
        rows[j] = input(keys[n + j], 4 * (n + j), 100 + j);
        edits[j] = (pk_splice){1, 0, &rows[j], 1};
      } else if (mode == SHRINK)
        edits[j] = (pk_splice){0, 1, NULL, 0};
      else if (mode == FRONT || mode == MIDDLE) {
        rows[j] = input(keys[0], 4 * n, 100 + j);
        edits[j] = (pk_splice){mode == FRONT ? 0 : 5 * n / 2, j % 2, &rows[j],
                               1 - j % 2};
      } else {
        rows[j] = input(keys[i], 4 * i, 100 + j);
        edits[j] = (pk_splice){5 * i + 1, 1, &rows[j], 1};
      }
    }
    double times[9];
    for (int r = -2; r < 9; ++r) {
      pk_store *store = pk_create();
      assert(store);
      pk_snapshot v = start;
      double t = now_us();
      for (size_t j = 0; j < STEPS; ++j)
        v = pk_commit(store, v, &(pk_batch){&edits[j], 1});
      double us = now_us() - t;
      if (r >= 0)
        times[r] = us;
      assert(v.revision == 129);
      if (mode == SHRINK) {
        pk_values xs = pk_read(v, "25");
        assert(!pk_read(v, "0").count && xs.count == 2 && xs.data[0] == 2 &&
               xs.data[1] == 3);
      } else if (mode == GROW) {
        pk_values xs = pk_read(v, keys[n + 127]);
        assert(xs.count == 1 && xs.data[0] == 227);
        block(v, "0", 0);
      } else if (mode == FRONT || mode == MIDDLE)
        block(v, "0", 0);
      else {
        block(v, "0", 226);
        block(v, keys[far], 227);
      }
      block(start, "0", 0);
      pk_destroy(store);
    }
    qsort(times, 9, sizeof *times, compare);
    printf("C %zu %s %.0f\n", 5 * n, names[mode], times[4]);
  }
  pk_destroy(base);
  free(entries);
  free(keys);
}
int main(void) {
  for (size_t n = 64; n <= 1024; n *= 4)
    bench(n);
}
