import { expect, it } from 'vitest'
import type { Factory } from './algebra.js'
import { disposalOrder } from './lifecycle.generated.js'

// Full reference traversal. Child edges enter each list at registration,
// followed by consumers in the order they were acquired.
function fullOrder(before: number[][]) {
  const result: number[] = []
  const active = new Set<number>()
  function visit(key: number): boolean {
    if (active.has(key)) {
      return false
    }
    if (result.includes(key)) {
      return true
    }
    active.add(key)
    if (!before[key].every(visit)) {
      return false
    }
    active.delete(key)
    result.push(key)
    return true
  }
  return [...before.keys()].reverse().every(visit) ? result : undefined
}

interface Node {
  key: string
  origin: { id: string; path: string }
  instance: { exports: null }
  dependencies: Map<string, Node>
  children: Factory[]
}

it('matches full cleanup order and cyclic rollback for every three-instance graph', () => {
  // Three possible captures of earlier keys and nine possible child edges.
  for (let mask = 0; mask < 4096; mask++) {
    const nodes: Node[] = ['0', '1', '2'].map((key) => ({
      key,
      origin: { id: key, path: key },
      instance: { exports: null },
      dependencies: new Map(),
      children: [],
    }))
    const before: number[][] = [[], [], []]
    let bit = 1
    for (const [i, node] of nodes.entries()) {
      for (let j = 0; j < i; j++) {
        if (mask & bit) {
          node.dependencies.set(nodes[j].key, nodes[j])
          before[j].push(i)
        }
        bit *= 2
      }
      for (const [j, child] of nodes.entries()) {
        if (mask & bit) {
          node.children.push({ key: child.key, create: () => child.instance })
          before[i].push(j)
        }
        bit *= 2
      }
    }
    const mounted = new Map(nodes.map((node) => [node.key, node]))
    const order = fullOrder(before)
    if (order) {
      expect(
        disposalOrder(mounted).map((n) => Number(n.key)),
        String(mask)
      ).toEqual(order)
    } else {
      expect(() => disposalOrder(mounted), String(mask)).toThrow(
        'Cyclic Factory lifetimes'
      )
      expect(
        disposalOrder(mounted, false).map((n) => n.key),
        String(mask)
      ).toEqual(['2', '1', '0'])
    }
  }
})
