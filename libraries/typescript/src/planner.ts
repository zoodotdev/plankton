import type { Binding, Extension, Key, Factory } from './algebra.js'
import { formatPath, type ItemPath } from './path.js'
import { traverse } from './planner.generated.js'

/** A unique executable item and the path where planning first encountered it. */
interface PlannedItem {
  readonly item: Binding | Factory
  readonly path: ItemPath
}

/** Paths describe the active traversal from a repeated identity back to itself. */
export class DependencyCycleError extends Error {
  constructor(readonly paths: readonly ItemPath[]) {
    super(`Cyclic item dependency: ${paths.map(formatPath).join(' -> ')}`)
    this.name = 'DependencyCycleError'
  }
}

/** Expand declared dependencies, without installing bindings or acquiring children. */
export function plan(
  items: readonly Extension[],
  selected: ReadonlyMap<Key, Extension> = new Map()
): readonly PlannedItem[] {
  return traverse(items, selected, (paths) => new DependencyCycleError(paths))
}
