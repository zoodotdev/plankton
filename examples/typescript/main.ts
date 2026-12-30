import { contribute, Facet, factory, Registry, slot } from '@kittycad/plankton'

const notices = new Facet('notices', (items: readonly string[]) => items)
const grid = factory({
  create: () => ({
    exports: {},
    start() {
      console.log('Microgrid connected')
      return () => console.log('Microgrid disconnected')
    },
  }),
})

const solarFeed = factory({
  dependencies: { grid },
  create: () => ({
    exports: { surplus: true },
    start() {
      console.log('Solar feed connected')
      return () => console.log('Solar feed disconnected')
    },
  }),
})

const courtyard = factory({
  dependencies: { solarFeed },
  create: ({ solarFeed }) => ({
    items: [
      contribute(
        notices,
        () =>
          solarFeed.surplus
            ? 'Seed swap in the courtyard'
            : 'Seed swap indoors',
        { key: 'marquee' }
      ),
    ],
  }),
})

const bikeCoop = factory({
  dependencies: { solarFeed },
  create: ({ solarFeed }) => ({
    items: solarFeed.surplus
      ? [
          contribute(
            notices,
            () => 'Surplus solar! Charge your bike for free',
            {
              key: 'marquee',
              precedence: 'high',
            }
          ),
        ]
      : [],
  }),
})

const neighborhood = slot([courtyard])
await using app = new Registry()
await app.configure([neighborhood])
console.log(app.get(notices).join(', '))
await app.replace(neighborhood, [courtyard, bikeCoop])
console.log(app.get(notices).join(', '))
await app.replace(neighborhood, [courtyard])
console.log(app.get(notices).join(', '))
await app.replace(neighborhood, [])
