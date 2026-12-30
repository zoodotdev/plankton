import { it } from 'vitest'
import { runSnapshots } from './scenario'

it('installs snapshots and updates their provider', () => runSnapshots(), 60000)
