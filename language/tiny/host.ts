import type { Feed } from './platform'

export type Panel = string
export type Panels = readonly Panel[]
export type Document = { title: string }
export type View = { document: Document }
export const frames: string[] = []
export const openDoc = () => ({ exports: { title: 'Sketch' } })
export const attach = (document: Document) => ({ exports: { document } })
export const page = (view: View) => `Editor: ${view.document.title}`
export const headings = (view: View) => `Outline: ${view.document.title}`
export const help = () => 'Help'
export const paint = (_: View, panels: Feed<Panels>) =>
  panels((values) => frames.push(values.join(' | ')))
