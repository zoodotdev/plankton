export type Command = (document: string) => string
export type Listener = (revision: number) => string

export const localSave = (): Command => (doc) => `local-${doc}`
export const cloudSave = (): Command => (doc) => `cloud-${doc}`
export const revert = (): Command => (doc) => `undo-${doc}`
export const audit = (): Listener => (revision) => `audit-${revision}`
export const refresh = (): Listener => (revision) => `refresh-${revision}`
