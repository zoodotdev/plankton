import type { Owner, Snapshot } from './runtime'

export type Panel = string
export type Panels = readonly Panel[]
export type Document = { readonly title: string }
export type View = { readonly document: Owner<Document> }

export const openDoc = (): Document => ({ title: 'Sketch' })
export const attach = (document: Owner<Document>): View => ({ document })
export const page = (view: View, graph: Snapshot) =>
  `Editor: ${view.document.read(graph).title}`
export const headings = (view: View, graph: Snapshot) =>
  `Outline: ${view.document.read(graph).title}`
export const help = () => 'Help'
export const paint = (_: View, panels: Panels) => panels.join(' | ')
