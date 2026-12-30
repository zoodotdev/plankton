#include "plankton.h"
#include <assert.h>
#include <string.h>

static pk_registry app;
static char events[64];
static size_t used;
static bool acquire(void *ctx) {
  char id = *(char *)ctx;
  events[used++] = id;
  assert(pk_dispose(&app) == PK_BUSY);
  return id != 'X';
}
static void release(void *ctx) {
  events[used++] = *(char *)ctx + ('a' - 'A');
  assert(pk_dispose(&app) == PK_BUSY);
}

int main(void) {
  pk_resource base = {"A", acquire, release, NULL};
  const pk_resource *deps[] = {&base, NULL};
  pk_resource first = {"B", acquire, release, deps};
  pk_resource second = {"C", acquire, release, deps};
  pk_resource failed = {"X", acquire, release, deps};
  const pk_resource *left[] = {&first, NULL}, *right[] = {&second, NULL};
  const pk_resource *bad[] = {&second, &failed, NULL};
  pk_entry rows[] = {
      {.name = "actions",
       .handle = 0,
       .key = "",
       .rank = PK_NORMAL,
       .value = 1},
      {.name = "actions", .handle = 1, .key = "", .rank = PK_HIGH, .value = 2}};
  pk_factory roots[] = {{left, rows, 1}, {right, rows + 1, 1}};
  assert(pk_configure(&app, roots, 1) == PK_OK);
  assert(!strcmp(events, "AB"));
  pk_factory reject = {bad, rows + 1, 1};
  assert(pk_configure(&app, &reject, 1) == PK_REJECTED);
  assert(!strcmp(events, "ABCXc"));
  pk_values xs = pk_get(&app, "actions");
  assert(xs.count == 1 && xs.data[0] == 1);
  pk_factory duplicate[] = {roots[0], {right, rows, 1}};
  assert(pk_configure(&app, duplicate, 2) == PK_REJECTED);
  pk_resource cyclic = {0};
  cyclic.needs = (const pk_resource *[]){&cyclic, NULL};
  assert(pk_configure(&app, &(pk_factory){.needs = cyclic.needs}, 1) ==
         PK_CYCLE);
  assert(!strcmp(events, "ABCXc"));
  assert(pk_configure(&app, roots, 2) == PK_OK);
  xs = pk_get(&app, "actions");
  assert(xs.count == 1 && xs.data[0] == 2);
  assert(pk_configure(&app, roots + 1, 1) == PK_OK);
  assert(!strcmp(events, "ABCXcCb"));
  assert(pk_dispose(&app) == PK_OK);
  assert(pk_dispose(&app) == PK_OK);
  assert(!strcmp(events, "ABCXcCbca"));
  assert(!pk_get(&app, "actions").count);

  pk_store *s = pk_create();
  assert(s);
  pk_splice edit = {0, 0, rows, 2};
  pk_batch batch = {&edit, 1};
  pk_snapshot initial = pk_commit(s, (pk_snapshot){0}, &batch);
  assert(initial.status == PK_OK);
  edit.insert = NULL;
  pk_snapshot invalid = pk_commit(s, initial, &batch);
  assert(invalid.status == PK_INVALID && invalid.revision == 1);
  assert(pk_read(invalid, "actions").data[0] == 2);
  assert(!pk_at(initial, 2));
  pk_destroy(s);
}
