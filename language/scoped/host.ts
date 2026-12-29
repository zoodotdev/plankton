import { effect } from '@preact/signals-core'
import { leaseLog } from '../leases'
import type { Feed } from './platform'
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

export const frames: string[] = []
export let starts = 0
export let stops = 0
export function paint(_: View, panels: Feed<Panels>) {
  starts++
  timeline.push('+watch')
  const stop = effect(() => {
    const frame = panels.value.join(' | ')
    frames.push(frame)
    timeline.push(frame)
  })
  return () => {
    stops++
    timeline.push('-watch')
    stop()
  }
}

export const { events, timeline, connect, display } = leaseLog<Document, View>()
