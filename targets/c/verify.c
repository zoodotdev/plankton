#include "plankton.h"
#include <assert.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
  size_t width;
  const size_t *indices;
  size_t count;
} test;
#include "inputs.inc"
#define LEN(xs) (sizeof(xs) / sizeof((xs)[0]))

static void values(pk_values xs) {
  for (size_t i = 0; i < xs.count; ++i)
    printf("%s%" PRIuPTR, i ? "," : "", xs.data[i]);
}
static void adaptive(test t) {
  pk_store *s = pk_create();
  uintptr_t *buffer = calloc(t.width + 1, sizeof *buffer);
  const pk_sequence **vs = calloc(t.count + 1, sizeof *vs);
  assert(s && buffer && vs);
  for (size_t i = 0; i < t.width; ++i)
    buffer[i] = i;
  vs[0] = pk_sequence_new(s, buffer, t.width);
  assert(vs[0]);
  for (size_t i = 0; i < t.count; ++i) {
    vs[i + 1] = pk_replace(s, vs[i], t.indices[i], 1000 + i);
    assert(vs[i + 1]);
  }
  for (size_t i = 0; i <= t.count; ++i) {
    for (unsigned fork = 0; fork <= (t.width != 0); ++fork) {
      const pk_sequence *v = fork ? pk_replace(s, vs[i], 0, 2000) : vs[i];
      assert(v);
      if (pk_credit(v) == SIZE_MAX)
        printf("tree:");
      else
        printf("%zu:", pk_credit(v));
      pk_copy(v, buffer);
      values((pk_values){buffer, t.width});
      putchar('\n');
    }
  }
  free(buffer);
  free(vs);
  pk_destroy(s);
}
static void names(const pk_names *p) {
  while (p) {
    printf("%s%s", p->name, p->next ? "," : "");
    p = p->next;
  }
  putchar('|');
}
static void frame(pk_snapshot v) {
  assert(v.status == PK_OK || v.status == PK_REJECTED);
  printf("%zu|", v.revision);
  names(v.facets);
  names(v.owners);
  values(pk_read(v, "a"));
  putchar('|');
  values(pk_read(v, "b"));
  printf("|%zu,%zu,%zu|", pk_birth(v, "x"), pk_birth(v, "y"), pk_birth(v, "z"));
  bool first = true;
  for (size_t i = 0; i < pk_size(v); ++i) {
    pk_entry e = pk_at(v, i)->entry;
    if (!e.owner) {
      printf("%s%zu", first ? "" : ",", e.handle);
      first = false;
    }
  }
  putchar('|');
  for (size_t i = 0; i < pk_size(v); ++i) {
    const pk_row *row = pk_at(v, i);
    if (i)
      putchar('/');
    for (size_t j = 0; j < row->length; ++j)
      printf("%s%u", j ? "," : "", (unsigned)row->digits[j]);
  }
  putchar('\n');
}
int main(void) {
  for (size_t i = 0; i < LEN(cases); ++i)
    adaptive(cases[i]);
  pk_store *s = pk_create();
  pk_snapshot versions[LEN(batches)] = {0};
  for (size_t i = 1; i < LEN(batches); ++i)
    versions[i] = pk_commit(s, versions[i - 1], batches[i]);
  for (size_t i = 1; i < LEN(batches); ++i) {
    frame(versions[i]);
    frame(pk_commit(s, versions[i], batches[0]));
  }
  pk_destroy(s);
}
