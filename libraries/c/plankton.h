#ifndef PLANKTON_H
#define PLANKTON_H
#include "ranks.h"
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct {
  const char *name;
  size_t handle;
  uintptr_t value;
  pk_rank rank;
  const char *key; /* NULL means unkeyed. "" is a key. */
  bool owner;
  const char *const *captures; /* optional NULL-terminated names */
} pk_entry;

typedef struct {
  const uintptr_t *data;
  size_t count;
} pk_values;

/* Resource identity is its address. Keep descriptors and dependencies
   immutable while mounted. A failed open cleans up its own partial work. */
typedef struct pk_resource {
  void *context;
  bool (*open)(void *);
  void (*close)(void *);
  const struct pk_resource *const *needs; /* NULL-terminated or NULL */
} pk_resource;
typedef struct {
  const pk_resource *const *needs;
  const pk_entry *entries;
  size_t count;
} pk_factory;

typedef struct {
  struct pk_live *live;
  bool busy;
} pk_registry;
typedef enum {
  PK_OK,
  PK_REJECTED,
  PK_INVALID,
  PK_NOMEM,
  PK_CYCLE,
  PK_BUSY
} pk_status;

/* Initialize with {0}. Successful configure replaces the complete root set.
   The returned facet slice is valid until the next successful publication. */
pk_status pk_configure(pk_registry *, const pk_factory *, size_t);
pk_values pk_get(const pk_registry *, const char *);
pk_status pk_dispose(pk_registry *);

/* Persistent ordered API. Snapshots borrow immutable names, keys, capture
   arrays and payloads. The store must outlive every version made from it. */
typedef struct pk_store pk_store;
pk_store *pk_create(void);
void pk_destroy(pk_store *);
typedef struct {
  size_t offset, remove;
  const pk_entry *insert;
  size_t count;
} pk_splice;
typedef struct {
  const pk_splice *edits;
  size_t count;
} pk_batch;
typedef struct pk_names {
  const char *name;
  struct pk_names *next;
} pk_names;
typedef struct pk_node pk_node;
typedef struct {
  size_t revision;
  pk_status status;
  const pk_names *facets, *owners;
  const pk_node *rows, *handles, *buckets, *members;
} pk_snapshot;
typedef struct {
  pk_entry entry;
  size_t length;
  const uint16_t *digits;
} pk_row;

/* Start with (pk_snapshot){0}. NULL batch rejects. Inspect status on return. */
pk_snapshot pk_commit(pk_store *, pk_snapshot, const pk_batch *);
size_t pk_size(pk_snapshot);
const pk_row *pk_at(pk_snapshot, size_t);
pk_values pk_read(pk_snapshot, const char *);
size_t pk_birth(pk_snapshot, const char *);

/* Persistent sequence for fixed-width point edits. SIZE_MAX credit means tree.
 */
typedef struct pk_sequence pk_sequence;
const pk_sequence *pk_sequence_new(pk_store *, const uintptr_t *, size_t);
const pk_sequence *pk_replace(pk_store *, const pk_sequence *, size_t,
                              uintptr_t);
size_t pk_credit(const pk_sequence *);
void pk_copy(const pk_sequence *, uintptr_t *out);
#endif
