import type { Panels, View } from '../tiny/host'

export {
  attach,
  type Document,
  headings,
  help,
  openDoc,
  type Panel,
  type Panels,
  page,
  type View,
} from '../tiny/host'

export const paint = (_: View, panels: Panels) => panels.join(' | ')
