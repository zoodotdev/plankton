// The example host records acquisition and release without opening external connections.
export function leaseLog<Document extends { readonly title: string }, View>() {
  const events: string[] = []
  const timeline: string[] = []
  let views = 0
  function acquire(label: string, name = label) {
    timeline.push(`+${name}`)
    events.push(`+${label}`)
    return () => {
      timeline.push(`-${name}`)
      events.push(`-${label}`)
    }
  }
  return {
    events,
    timeline,
    connect: (document: Document) => acquire(document.title),
    display: (_: View) => acquire(`view${++views}`, 'view'),
  }
}
