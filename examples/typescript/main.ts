import { contribute, Facet, Lease, Registry } from 'plankton'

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
const feed = new Lease<string>()
const status = {
  start: 'connected',
  keep: 'still live',
  stop: 'disconnected',
  idle: 'offline',
}

function move(scope: string, present: boolean) {
  const action = feed.move(scope, present)
  console.log(
    `${scope} ${present ? 'joins' : 'leaves'} | Solar feed ${status[action]}`
  )
}

try {
  for (const [scope, present, extensions] of [
    ['Courtyard', true, [seedSwap]],
    ['Bike co-op', true, [seedSwap, freeCharging]],
    ['Courtyard', false, [seedSwap]],
  ] as const) {
    await app.configure(extensions)
    move(scope, present)
    console.log(app.get(notices).join(', '))
  }
  move('Bike co-op', false)
} finally {
  await app.dispose()
}
