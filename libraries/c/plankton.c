#include "plankton.h"
#include <setjmp.h>
#include <stdlib.h>
#include <string.h>

/* Pages keep shared paths stable across forks. Each transaction can rewind
   its private allocations without reclaiming any published version. */
typedef struct page {
  struct page *prev;
  size_t used, capacity;
  max_align_t data[];
} page;
struct pk_store {
  page *top;
  jmp_buf failure;
};
pk_store *pk_create(void) { return calloc(1, sizeof(pk_store)); }
static void rewind_to(pk_store *s, page *p, size_t used) {
  while (s->top != p) {
    page *q = s->top;
    s->top = q->prev;
    free(q);
  }
  if (p)
    p->used = used;
}
void pk_destroy(pk_store *s) {
  if (s) {
    rewind_to(s, NULL, 0);
    free(s);
  }
}

static void *alloc_n(pk_store *s, size_t n, size_t bytes) {
  const size_t unit = sizeof(max_align_t);
  if (n > (SIZE_MAX - sizeof(page) - unit) / bytes)
    longjmp(s->failure, PK_NOMEM);
  size_t slots = (n * bytes + unit - 1) / unit;
  page *p = s->top;
  if (!p || slots > p->capacity - p->used) {
    size_t capacity = slots > 1024 ? slots : 1024;
    page *q = malloc(sizeof(page) + capacity * unit);
    if (!q)
      longjmp(s->failure, PK_NOMEM);
    *q = (page){p, 0, capacity};
    s->top = p = q;
  }
  void *ptr = p->data + p->used;
  p->used += slots;
  return ptr;
}
#define NEW(s, T) ((T *)alloc_n(s, 1, sizeof(T)))

/* Path-copying AVL. Subtree sizes support positional splices as well as
   lower-bound searches in the separate name and handle indexes. */
typedef const pk_node *tree;
struct pk_node {
  tree l, r;
  const void *item;
  size_t size, height;
};
static size_t size(tree t) { return t ? t->size : 0; }
static size_t height(tree t) { return t ? t->height : 0; }
static tree node(pk_store *s, tree l, const void *item, tree r) {
  pk_node *t = NEW(s, pk_node);
  *t = (pk_node){l, r, item, 1 + size(l) + size(r),
                 1 + (height(l) > height(r) ? height(l) : height(r))};
  return t;
}
static tree balance(pk_store *s, tree l, const void *v, tree r) {
  if (height(l) > height(r) + 1) {
    tree m = l->r;
    if (height(m) > height(l->l))
      return node(s, node(s, l->l, l->item, m->l), m->item,
                  node(s, m->r, v, r));
    return node(s, l->l, l->item, node(s, m, v, r));
  }
  if (height(r) > height(l) + 1) {
    tree m = r->l;
    if (height(m) > height(r->r))
      return node(s, node(s, l, v, m->l), m->item,
                  node(s, m->r, r->item, r->r));
    return node(s, node(s, l, v, m), r->item, r->r);
  }
  return node(s, l, v, r);
}
static const void *at(tree t, size_t i) {
  while (t) {
    size_t k = size(t->l);
    if (i == k)
      return t->item;
    if (i < k)
      t = t->l;
    else {
      i -= k + 1;
      t = t->r;
    }
  }
  return NULL;
}
/* Insert before i, or replace at i. A NULL replacement deletes the row. */
static tree edit(pk_store *s, tree t, size_t i, const void *v, bool insert) {
  if (!t)
    return node(s, NULL, v, NULL);
  size_t k = size(t->l);
  if (i < k || (insert && i == k))
    return balance(s, edit(s, t->l, i, v, insert), t->item, t->r);
  if (i > k)
    return balance(s, t->l, t->item, edit(s, t->r, i - k - 1, v, insert));
  if (v)
    return node(s, t->l, v, t->r);
  if (!t->l)
    return t->r;
  if (!t->r)
    return t->l;
  return balance(s, t->l, at(t->r, 0), edit(s, t->r, 0, NULL, false));
}

typedef struct {
  const char *name;
  size_t id, count, birth;
  tree inputs;
  pk_values values;
  bool dirty;
} record;
static const record *lookup(tree t, const char *name, size_t id, size_t *i) {
  *i = 0;
  while (t) {
    const record *r = t->item;
    int cmp = name ? strcmp(name, r->name) : (id > r->id) - (id < r->id);
    if (cmp < 0)
      t = t->l;
    else {
      *i += size(t->l);
      if (!cmp)
        return r;
      ++*i;
      t = t->r;
    }
  }
  return NULL;
}
static record *update(pk_store *s, tree *root, const char *name, size_t id) {
  size_t i;
  const record *old = lookup(*root, name, id, &i);
  record *r = NEW(s, record);
  *r = old ? *old : (record){.name = name, .id = id};
  *root = edit(s, *root, i, r, !old);
  return r;
}
size_t pk_size(pk_snapshot v) { return size(v.rows); }
const pk_row *pk_at(pk_snapshot v, size_t i) { return at(v.rows, i); }
pk_values pk_read(pk_snapshot v, const char *name) {
  size_t i;
  const record *r = lookup(v.buckets, name, 0, &i);
  return r ? r->values : (pk_values){0};
}
size_t pk_birth(pk_snapshot v, const char *name) {
  size_t i;
  const record *r = lookup(v.members, name, 0, &i);
  return r ? r->birth : 0;
}

typedef struct {
  pk_snapshot next;
  size_t conflicts;
  pk_names *facets, *owners;
} draft;
static draft begin(pk_snapshot old) {
  old.facets = old.owners = NULL;
  old.status = PK_OK;
  return (draft){.next = old};
}
static pk_snapshot reject(pk_snapshot old) {
  old.facets = old.owners = NULL;
  old.status = PK_REJECTED;
  return old;
}
static pk_names *reverse(pk_names *p) {
  pk_names *tail = NULL;
  while (p) {
    pk_names *next = p->next;
    p->next = tail;
    tail = p;
    p = next;
  }
  return tail;
}
static pk_snapshot publish(draft d) {
  ++d.next.revision;
  d.next.facets = reverse(d.facets);
  d.next.owners = reverse(d.owners);
  return d.next;
}
static void apply(pk_store *, draft *, pk_splice);
static void refresh_facets(pk_store *, draft *);
static void refresh_births(pk_store *, draft *);
static size_t sub(size_t a, size_t b) { return a > b ? a - b : 0; }
static size_t floor_log(size_t n) {
  size_t r = 0;
  while (n > 1) {
    ++r;
    n >>= 1;
  }
  return r;
}
#include "policy.inc"

/* Fractional keys use the same prefix rule as StableOrder.between.
   A missing neighbor denotes the boundary, never an actual row. */
static size_t prefix(const pk_row *a, const pk_row *b) {
  size_t i = 0;
  while (a && b && i < a->length && i < b->length &&
         a->digits[i] == b->digits[i])
    ++i;
  return i;
}
static bool earlier(const pk_row *a, const pk_row *b) {
  size_t i = prefix(a, b);
  return i < b->length && (i == a->length || a->digits[i] < b->digits[i]);
}
static void between(pk_store *s, pk_row *row, const pk_row *a,
                    const pk_row *b) {
  size_t i = prefix(a, b), n = a ? a->length : 0;
  uint16_t *digits;
  if (i == n && b) {
    while (!b->digits[i])
      ++i;
    digits = alloc_n(s, i + 2, sizeof *digits);
    memcpy(digits, b->digits, i * sizeof *digits);
    unsigned x = b->digits[i];
    digits[i++] = x / 2;
    if (x == 1)
      digits[i++] = PIVOT;
  } else {
    if (b)
      ++i;
    while (i < n && a->digits[i] == LIMIT)
      ++i;
    digits = alloc_n(s, i + 1, sizeof *digits);
    if (a && i)
      memcpy(digits, a->digits, i * sizeof *digits);
    digits[i] = i < n ? a->digits[i] + 1 : 1;
    ++i;
  }
  row->digits = digits;
  row->length = i;
}
static size_t position(tree t, const pk_row *row) {
  size_t i = 0;
  while (t) {
    if (earlier(t->item, row)) {
      i += size(t->l) + 1;
      t = t->r;
    } else
      t = t->l;
  }
  return i;
}
static void touch(pk_store *s, record *r, pk_names **names) {
  if (r->dirty)
    return;
  pk_names *n = NEW(s, pk_names);
  *n = (pk_names){r->name, *names};
  *names = n;
  r->dirty = true;
}
static void demand(pk_store *s, draft *d, const char *name, bool add) {
  record *r = update(s, &d->next.members, name, 0);
  touch(s, r, &d->owners);
  if (add)
    ++r->count;
  else
    --r->count;
}
static void index_row(pk_store *s, draft *d, const pk_row *row, bool add) {
  pk_entry e = row->entry;
  if (!e.name)
    longjmp(s->failure, PK_INVALID);
  if (e.owner) {
    if (e.captures)
      for (const char *const *p = e.captures; *p; ++p)
        demand(s, d, *p, add);
    demand(s, d, e.name, add);
    return;
  }
  if ((unsigned)e.rank >= PK_RANKS)
    longjmp(s->failure, PK_INVALID);
  record *h = update(s, &d->next.handles, NULL, e.handle);
  if (add) {
    if (++h->count == 2)
      ++d->conflicts;
  } else {
    if (--h->count == 1)
      --d->conflicts;
    if (!h->count) {
      size_t i;
      lookup(d->next.handles, NULL, e.handle, &i);
      d->next.handles = edit(s, d->next.handles, i, NULL, false);
    }
  }
  record *r = update(s, &d->next.buckets, e.name, 0);
  touch(s, r, &d->facets);
  r->inputs =
      edit(s, r->inputs, position(r->inputs, row), add ? row : NULL, add);
}
static void apply(pk_store *s, draft *d, pk_splice e) {
  if (e.count && !e.insert)
    longjmp(s->failure, PK_INVALID);
  tree t = d->next.rows;
  size_t i = e.offset < size(t) ? e.offset : size(t);
  if (e.remove == 1 && e.count == 1 && i < size(t)) {
    const pk_row *old = at(t, i);
    pk_row *r = NEW(s, pk_row);
    *r = *old;
    r->entry = e.insert[0];
    index_row(s, d, old, false);
    index_row(s, d, r, true);
    d->next.rows = edit(s, t, i, r, false);
    return;
  }
  for (size_t j = 0; j < e.remove && i < size(t); ++j) {
    index_row(s, d, at(t, i), false);
    t = edit(s, t, i, NULL, false);
  }
  const pk_row *left = i ? at(t, i - 1) : NULL, *right = at(t, i);
  for (size_t j = 0; j < e.count; ++j) {
    pk_row *r = NEW(s, pk_row);
    r->entry = e.insert[j];
    between(s, r, left, right);
    index_row(s, d, r, true);
    t = edit(s, t, i++, r, true);
    left = r;
  }
  d->next.rows = t;
}

static void refresh_facets(pk_store *s, draft *d) {
  for (pk_names *p = d->facets; p; p = p->next) {
    record *r = update(s, &d->next.buckets, p->name, 0);
    r->dirty = false;
    size_t n = size(r->inputs), count = 0;
    uintptr_t *values = alloc_n(s, n, sizeof *values);
    tree seen = NULL;
    for (pk_rank rank = PK_HIGHEST; rank < PK_RANKS; ++rank) {
      for (size_t i = 0; i < n; ++i) {
        const pk_row *row = at(r->inputs, i);
        pk_entry e = row->entry;
        if (e.rank != rank)
          continue;
        size_t k;
        if (!keep(e.key != NULL, e.key && lookup(seen, e.key, 0, &k)))
          continue;
        if (e.key)
          update(s, &seen, e.key, 0);
        values[count++] = e.value;
      }
    }
    r->values = (pk_values){values, count};
  }
}
static void refresh_births(pk_store *s, draft *d) {
  for (pk_names *p = d->owners; p; p = p->next) {
    record *r = update(s, &d->next.members, p->name, 0);
    r->dirty = false;
    r->birth = birth(r->count != 0, r->birth, d->next.revision);
  }
}
static pk_snapshot failure(pk_snapshot old, pk_status status) {
  pk_snapshot failed = reject(old);
  failed.status = status;
  return failed;
}

/* Keep the arena checkpoint in the caller, outside the frame that
   receives allocation and validation failures through longjmp. */
static pk_snapshot try_commit(pk_store *s, pk_snapshot old,
                              const pk_batch *batch) {
  switch (setjmp(s->failure)) {
  case 0:
    return commit(s, old, batch);
  case PK_INVALID:
    return failure(old, PK_INVALID);
  default:
    return failure(old, PK_NOMEM);
  }
}

pk_snapshot pk_commit(pk_store *s, pk_snapshot old, const pk_batch *batch) {
  if (!s || old.revision == SIZE_MAX ||
      (batch && batch->count && !batch->edits)) {
    return failure(old, PK_INVALID);
  }
  page *mark = s->top;
  size_t used = mark ? mark->used : 0;
  pk_snapshot out = try_commit(s, old, batch);
  if (out.status != PK_OK)
    rewind_to(s, mark, used);
  return out;
}

/* A persistent zipper promotes once per branch when travel exceeds credit. */
typedef struct cell {
  uintptr_t value;
  const struct cell *next;
} cell;
struct pk_sequence {
  size_t width, pos, credit;
  const cell *left, *right;
  tree root;
};
static const cell *push(pk_store *s, uintptr_t x, const cell *tail) {
  cell *c = NEW(s, cell);
  *c = (cell){x, tail};
  return c;
}
const pk_sequence *pk_sequence_new(pk_store *s, const uintptr_t *xs, size_t n) {
  if (!s || (n && !xs) || n > SIZE_MAX / 4)
    return NULL;
  if (setjmp(s->failure))
    return NULL;
  pk_sequence *v = NEW(s, pk_sequence);
  *v = (pk_sequence){.width = n};
  for (size_t i = n; i > 0; --i)
    v->right = push(s, xs[i - 1], v->right);
  return v;
}
static tree build(pk_store *s, const cell **xs, size_t n) {
  if (!n)
    return NULL;
  tree l = build(s, xs, n / 2);
  const cell *mid = *xs;
  *xs = mid->next;
  tree r = build(s, xs, n - n / 2 - 1);
  return node(s, l, mid, r);
}
const pk_sequence *pk_replace(pk_store *s, const pk_sequence *old, size_t i,
                              uintptr_t x) {
  if (!s || !old || i >= old->width)
    return NULL;
  if (setjmp(s->failure))
    return NULL;
  pk_sequence *v = NEW(s, pk_sequence);
  *v = *old;
  if (!v->root)
    v->credit = decide(v->width, v->pos, i, v->credit);
  if (v->credit == SIZE_MAX) {
    if (!v->root) {
      while (v->left) {
        v->right = push(s, v->left->value, v->right);
        v->left = v->left->next;
      }
      v->root = build(s, &v->right, v->width);
    }
    v->root = edit(s, v->root, i, push(s, x, NULL), false);
  } else {
    while (v->pos > i) {
      v->right = push(s, v->left->value, v->right);
      v->left = v->left->next;
      --v->pos;
    }
    while (v->pos < i) {
      v->left = push(s, v->right->value, v->left);
      v->right = v->right->next;
      ++v->pos;
    }
    v->right = push(s, x, v->right->next);
  }
  return v;
}
size_t pk_credit(const pk_sequence *v) { return v->credit; }
void pk_copy(const pk_sequence *v, uintptr_t *out) {
  if (v->root) {
    for (size_t i = 0; i < v->width; ++i)
      out[i] = ((const cell *)at(v->root, i))->value;
  } else {
    size_t i = v->pos;
    for (const cell *c = v->left; c; c = c->next)
      out[--i] = c->value;
    i = v->pos;
    for (const cell *c = v->right; c; c = c->next)
      out[i++] = c->value;
  }
}

/* A registry keeps one publication. Plan and validate before calling user
   code. Successful opens are unwound in reverse order on rejection. */
typedef struct pk_live {
  pk_store *store;
  pk_snapshot snapshot;
  const pk_resource **order;
  size_t count, capacity;
} live;
static bool contains(const live *v, const pk_resource *resource) {
  if (v)
    for (size_t i = 0; i < v->count; ++i)
      if (v->order[i] == resource)
        return true;
  return false;
}
typedef struct path {
  const pk_resource *resource;
  const struct path *parent;
} path;
static pk_status visit(live *v, const pk_resource *const *list,
                       const path *parent) {
  if (!list)
    return PK_OK;
  for (; *list; ++list) {
    const pk_resource *r = *list;
    if (contains(v, r))
      continue;
    for (const path *p = parent; p; p = p->parent)
      if (p->resource == r)
        return PK_CYCLE;
    pk_status status = visit(v, r->needs, &(path){r, parent});
    if (status != PK_OK)
      return status;
    if (v->count == v->capacity) {
      if (v->capacity > SIZE_MAX / 2 / sizeof(*v->order))
        return PK_NOMEM;
      size_t cap = v->capacity ? v->capacity * 2 : 8;
      void *mem = realloc(v->order, cap * sizeof(*v->order));
      if (!mem)
        return PK_NOMEM;
      v->order = mem;
      v->capacity = cap;
    }
    v->order[v->count++] = r;
  }
  return PK_OK;
}
static void release(live *v, const live *keep_set, size_t opened,
                    bool rollback) {
  if (!v)
    return;
  while (opened) {
    const pk_resource *r = v->order[--opened];
    bool retained = contains(keep_set, r);
    if ((rollback ? should_rollback(retained) : should_retire(retained)) &&
        r->close)
      r->close(r->context);
  }
  pk_destroy(v->store);
  free(v->order);
  free(v);
}
static pk_status prepare(live *v, const pk_factory *roots, size_t n) {
  pk_splice *edits = calloc(n, sizeof(*edits));
  if (!edits)
    return PK_NOMEM;
  pk_status status = PK_OK;
  for (size_t i = 0; i < n; ++i) {
    status = visit(v, roots[i].needs, NULL);
    if (status != PK_OK)
      break;
    edits[i] = (pk_splice){SIZE_MAX, 0, roots[i].entries, roots[i].count};
  }
  if (status == PK_OK) {
    v->store = pk_create();
    if (!v->store)
      status = PK_NOMEM;
    else {
      v->snapshot =
          pk_commit(v->store, (pk_snapshot){0}, &(pk_batch){edits, n});
      status = v->snapshot.status;
    }
  }
  free(edits);
  return status;
}
pk_status pk_configure(pk_registry *app, const pk_factory *roots, size_t n) {
  if (!app || (n && !roots))
    return PK_INVALID;
  if (app->busy)
    return PK_BUSY;
  live *old = app->live, *next = n ? calloc(1, sizeof(live)) : NULL;
  if (n && !next)
    return PK_NOMEM;
  app->busy = true;
  pk_status status = next ? prepare(next, roots, n) : PK_OK;
  size_t opened = 0;
  if (next && status == PK_OK) {
    for (; opened < next->count; ++opened) {
      const pk_resource *r = next->order[opened];
      if (should_start(contains(old, r)) && r->open && !r->open(r->context)) {
        status = PK_REJECTED;
        break;
      }
    }
  }
  if (status == PK_OK) {
    app->live = next;
    release(old, next, old ? old->count : 0, false);
  } else
    release(next, old, opened, true);
  app->busy = false;
  return status;
}
pk_values pk_get(const pk_registry *app, const char *name) {
  return app->live ? pk_read(app->live->snapshot, name) : (pk_values){0};
}
pk_status pk_dispose(pk_registry *app) { return pk_configure(app, NULL, 0); }
