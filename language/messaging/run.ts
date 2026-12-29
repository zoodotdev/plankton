import { Registry } from '../tiny/platform'
import {
  p_app,
  p_changed,
  p_plugin,
  p_plugins,
  p_save,
  p_undo,
} from './generated'

const graph = new Registry()
function dispatch(command: typeof p_save, doc: string) {
  const handler = graph.get(command)
  return handler.kind === 'some' ? handler.value(doc) : 'missing'
}

function publish(revision: number) {
  return graph.get(p_changed).map((listener) => listener(revision))
}

function sample() {
  console.log(
    [
      dispatch(p_save, 'A'),
      dispatch(p_undo, 'A'),
      ...publish(7),
      ...publish(7),
    ].join(' ')
  )
}

graph.configure(p_app)
sample()
graph.replace(p_plugins, [])
sample()
graph.replace(p_plugins, p_plugin)
sample()
graph.configure([])
sample()
