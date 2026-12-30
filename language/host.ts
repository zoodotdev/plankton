import type { Signal } from '@kittycad/plankton'
import { effect, signal } from '@preact/signals-core'

export type Panel = string
export type Panels = readonly Panel[]
export interface Document {
  title: Signal<string>
  rename(next: string): void
}
export type View = { document: Document }
type Resource<T> = { exports: T; dispose?(): void }

export const frames: string[] = []
export const lifetime: string[] = []

export function openDoc(): Resource<Document> {
  lifetime.push('open')
  const title = signal('Sketch')
  return {
    exports: {
      title,
      rename(next) {
        title.value = next
      },
    },
    dispose() {
      lifetime.push('close')
    },
  }
}

export function attach(document: Document): Resource<View> {
  lifetime.push('attach')
  return {
    exports: { document },
    dispose() {
      lifetime.push('detach')
    },
  }
}

export const page = (v: View) => `Editor: ${v.document.title.value}`
export const headings = (v: View) => `Outline: ${v.document.title.value}`
export const help = () => 'Help'

export function paint(_view: View, panels: Signal<Panels>) {
  const stop = effect(() => {
    frames.push(panels.value.join(' | '))
  })
  return () => {
    stop()
    lifetime.push('stop')
  }
}
