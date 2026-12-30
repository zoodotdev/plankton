import { contribute, Facet, Registry } from 'plankton'

const panels = new Facet('panels', (items: readonly string[]) => items)
const help = contribute(panels, () => 'Help', { key: 'sidebar' })
const outline = contribute(panels, () => 'Outline', {
  key: 'sidebar',
  precedence: 'high',
})

const app = new Registry()
try {
  for (const extensions of [[help], [help, outline], [help]]) {
    await app.configure(extensions)
    console.log(app.get(panels).join(', '))
  }
} finally {
  await app.dispose()
}
