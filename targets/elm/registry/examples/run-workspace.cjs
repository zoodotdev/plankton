const { Elm } = require('../document-workspace.js')

Elm.DocumentWorkspace.init().ports.report.subscribe(({ success, lines }) => {
  if (success) {
    console.log(lines.join('\n'))
  } else {
    console.error(lines.join('\n'))
    process.exitCode = 1
  }
})
