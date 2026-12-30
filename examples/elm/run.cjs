const { Elm } = require('./main.js')
Elm.Main.init().ports.report.subscribe((lines) => console.log(lines.join('\n')))
