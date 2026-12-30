import { contribute, Facet, leasedFactory, Registry } from 'plankton'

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

const feed = leasedFactory('Solar feed', (name) => {
  console.log(`${name} connected`)
  return () => console.log(`${name} disconnected`)
})

await using bikes = new Registry()
{
  await using courtyard = new Registry()
  await courtyard.configure([feed, seedSwap])
  console.log('Courtyard |', courtyard.get(notices).join(', '))

  await bikes.configure([feed, seedSwap, freeCharging])
  console.log('Bike co-op |', bikes.get(notices).join(', '))
}

await bikes.configure([feed, seedSwap])
console.log('Bike co-op |', bikes.get(notices).join(', '))
