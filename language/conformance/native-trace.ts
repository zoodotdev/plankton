import assert from 'node:assert/strict'
import { timeline as manual } from '../refresh/host'
import * as R from '../refresh/shared.generated'
import { timeline as automatic } from '../scoped/host'
import * as S from '../scoped/shared.generated'

function run<G>(
  session: {
    open(g: G): { publish(g: G): void; close(): void }
    close(): void
  },
  original: G,
  quiet: G,
  renamed: G
) {
  const left = session.open(original)
  const right = session.open(quiet)
  right.publish(renamed)
  left.close()
  right.publish(quiet)
  session.close()
  session.close()
}

const a = S.configure(S.p_app)
const b = S.replace(a, S.p_sidebar, [])
run(S.createSession(), a, b, b.update(S.p_paper, { title: 'Assembly' }))
const x = R.configure(R.p_app)
const y = R.replace(x, R.p_sidebar, [])
run(R.createSession(), x, y, y.update(R.p_paper, { title: 'Assembly' }))
assert.deepEqual(automatic, manual)
console.log(automatic.join('\n'))
