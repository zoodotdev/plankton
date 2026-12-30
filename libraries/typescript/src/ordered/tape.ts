import { decide } from './policy.js'

type Stack<T> = { readonly value: T; readonly tail: Stack<T> } | null
type Tree<T> =
  | { readonly value: T }
  | { readonly left: Tree<T>; readonly right: Tree<T> }

// Fixed width makes each subtree's split implicit in its parent's width.
function build<T>(xs: T[], start: number, n: number): Tree<T> {
  if (n === 1) {
    return { value: xs[start] }
  }
  const m = Math.floor(n / 2)
  return { left: build(xs, start, m), right: build(xs, start + m, n - m) }
}
function put<T>(t: Tree<T>, n: number, i: number, value: T): Tree<T> {
  if ('value' in t) {
    return { value }
  }
  const m = Math.floor(n / 2)
  return i < m
    ? { ...t, left: put(t.left, m, i, value) }
    : { ...t, right: put(t.right, n - m, i - m, value) }
}

type Position<T> =
  | { here: number; credit: number; left: Stack<T>; right: Stack<T> }
  | { tree: Tree<T> }

export class Tape<T> {
  private constructor(
    private readonly width: number,
    private readonly pos: Position<T>
  ) {}
  static from<T>(xs: readonly T[]) {
    const right = xs.reduceRight<Stack<T>>(
      (tail, value) => ({ value, tail }),
      null
    )
    return new Tape<T>(xs.length, { here: 0, credit: 0, left: null, right })
  }
  get credit() {
    return 'tree' in this.pos ? null : this.pos.credit
  }
  get(index: number): T | undefined {
    if (!Number.isInteger(index) || index < 0 || index >= this.width) {
      return undefined
    }
    const p = this.pos
    if ('tree' in p) {
      let t = p.tree,
        n = this.width
      while ('left' in t) {
        const mid = Math.floor(n / 2)
        if (index < mid) {
          t = t.left
          n = mid
        } else {
          t = t.right
          index -= mid
          n -= mid
        }
      }
      return t.value
    }
    let stack = index < p.here ? p.left : p.right
    let distance = index < p.here ? p.here - index - 1 : index - p.here
    while (distance-- > 0 && stack) {
      stack = stack.tail
    }
    return stack?.value
  }
  replace(index: number, value: T): Tape<T> | null {
    if (!Number.isInteger(index) || index < 0 || index >= this.width) {
      return null
    }
    const n = this.width
    const p = this.pos
    if ('tree' in p) {
      return new Tape(n, { tree: put(p.tree, n, index, value) })
    }
    const credit = decide(n, p.here, index, p.credit)
    if (credit === null) {
      return new Tape(n, {
        tree: put(build(this.values(), 0, n), n, index, value),
      })
    }
    let { left, right, here } = p
    while (here > index && left) {
      right = { value: left.value, tail: right }
      left = left.tail
      here--
    }
    while (here < index && right) {
      left = { value: right.value, tail: left }
      right = right.tail
      here++
    }
    if (!right) {
      throw new Error('Missing cursor focus')
    }
    return new Tape(n, {
      here,
      left,
      right: { value, tail: right.tail },
      credit,
    })
  }
  values(): T[] {
    const out: T[] = []
    const p = this.pos
    if ('tree' in p) {
      function visit(t: Tree<T>): void {
        if ('value' in t) {
          out.push(t.value)
        } else {
          visit(t.left)
          visit(t.right)
        }
      }
      visit(p.tree)
    } else {
      for (let l = p.left; l; l = l.tail) {
        out.push(l.value)
      }
      out.reverse()
      for (let r = p.right; r; r = r.tail) {
        out.push(r.value)
      }
    }
    return out
  }
}
