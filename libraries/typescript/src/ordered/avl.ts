// Persistent AVL dictionary. Rotations copy the search path and share
// unchanged subtrees, including raw inputs hidden by binding keys.
type Link<K, V> = Node<K, V> | undefined
type Node<K, V> = {
  key: K
  value: V
  height: number
  size: number
  left: Link<K, V>
  right: Link<K, V>
}
function height<K, V>(t: Link<K, V>) {
  return t?.height ?? 0
}
function node<K, V>(
  x: { key: K; value: V },
  l: Link<K, V>,
  r: Link<K, V>
): Node<K, V> {
  return {
    key: x.key,
    value: x.value,
    left: l,
    right: r,
    height: 1 + Math.max(height(l), height(r)),
    size: 1 + (l?.size ?? 0) + (r?.size ?? 0),
  }
}
function balance<K, V>(
  x: Node<K, V>,
  l: Link<K, V>,
  r: Link<K, V>
): Node<K, V> {
  if (l && l.height > height(r) + 1) {
    const m = l.right
    if (m && m.height > height(l.left)) {
      return node(m, node(l, l.left, m.left), node(x, m.right, r))
    }
    return node(l, l.left, node(x, l.right, r))
  }
  if (r && r.height > height(l) + 1) {
    const m = r.left
    if (m && m.height > height(r.right)) {
      return node(m, node(x, l, m.left), node(r, m.right, r.right))
    }
    return node(r, node(x, l, r.left), r.right)
  }
  return node(x, l, r)
}
function write<K, V>(t: Link<K, V>, key: K, value: V | undefined): Link<K, V> {
  if (!t) {
    return value === undefined
      ? undefined
      : node<K, V>({ key, value }, undefined, undefined)
  }
  if (key < t.key) {
    return balance(t, write(t.left, key, value), t.right)
  }
  if (key > t.key) {
    return balance(t, t.left, write(t.right, key, value))
  }
  if (value !== undefined) {
    return node({ key, value }, t.left, t.right)
  }
  if (!t.left) {
    return t.right
  }
  if (!t.right) {
    return t.left
  }
  let first = t.right
  while (first.left) {
    first = first.left
  }
  return balance(first, t.left, write(t.right, first.key, undefined))
}
function* ordered<K, V>(t: Link<K, V>): Generator<[K, V]> {
  if (t) {
    yield* ordered(t.left)
    yield [t.key, t.value]
    yield* ordered(t.right)
  }
}
export class TreeMap<K extends number | string, V>
  implements ReadonlyMap<K, V>
{
  constructor(private readonly root?: Node<K, V>) {}
  get size() {
    return this.root?.size ?? 0
  }
  // Select by current rank without changing any dictionary key.
  at(rank: number): [K, V] | undefined {
    let t = this.root
    while (t) {
      const left = t.left?.size ?? 0
      if (rank === left) {
        return [t.key, t.value]
      }
      if (rank < left) {
        t = t.left
      } else {
        rank -= left + 1
        t = t.right
      }
    }
    return undefined
  }
  get(key: K) {
    let t = this.root
    while (t) {
      if (t.key === key) {
        return t.value
      }
      t = key < t.key ? t.left : t.right
    }
    return undefined
  }
  has(key: K) {
    return this.get(key) !== undefined
  }
  set(key: K, value: V | undefined) {
    return new TreeMap(write(this.root, key, value))
  }
  entries() {
    return ordered(this.root)
  }
  [Symbol.iterator]() {
    return this.entries()
  }
  *keys(): Generator<K, undefined> {
    for (const [key] of this) {
      yield key
    }
  }
  *values(): Generator<V, undefined> {
    for (const [, v] of this) {
      yield v
    }
  }
  forEach(
    f: (value: V, key: K, map: ReadonlyMap<K, V>) => void,
    context?: unknown
  ) {
    for (const [key, v] of this) {
      f.call(context, v, key, this)
    }
  }
}
