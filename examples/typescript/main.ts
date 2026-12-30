import { contribute, Facet, Registry } from 'plankton'

const notices = new Facet('notices', (items: readonly string[]) => items)
const seedSwap = contribute(notices, () => 'Seed swap in the courtyard', {
  key: 'marquee',
})
const freeCharging = contribute(
  notices,
  () => 'Surplus solar! Charge your bike for free',
  {
    key: 'marquee',
    precedence: 'high',
  }
)

const app = new Registry()
try {
  for (const extensions of [[seedSwap], [seedSwap, freeCharging], [seedSwap]]) {
    await app.configure(extensions)
    console.log(app.get(notices).join(', '))
  }
} finally {
  await app.dispose()
}
