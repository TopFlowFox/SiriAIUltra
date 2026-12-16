# Third-party notices

## siri-llm

This project embeds and executes an unmodified snapshot of `siri-llm` 1.6.2
(`BabyBackup/siri-llm`), from:

<https://github.com/githubdulong/Script/tree/master/BabyBackup/siri-llm>

The snapshot is under `第三方源码/siri-llm/` and was taken from commit
`0269e9de4ee4ccc120a6fe1585b68e760e9c0c45` on 2026-12-16. Its author is
credited in its README as `baby`; the directory is maintained in the
`githubdulong/Script` repository as a backup.

License: MIT. The full license is in
[`第三方源码/siri-llm/LICENSE`](</Users/neartop/SiriAIUltra/第三方源码/siri-llm/LICENSE>).

### @nsnanocat/util

The built `siri-llm` bundles (`dist/SiriLLM.*.js`) include
`@nsnanocat/util` 2.7.5, by VirgilClyne (NSNanoCat), under the Apache
License 2.0. The notice and full license text shipped with the vendored
snapshot are:

- [`第三方源码/siri-llm/NOTICE`](</Users/neartop/SiriAIUltra/第三方源码/siri-llm/NOTICE>)
- [`第三方源码/siri-llm/licenses/NSNanoCat-util.txt`](</Users/neartop/SiriAIUltra/第三方源码/siri-llm/licenses/NSNanoCat-util.txt>)

The host compatibility layer in `src/` is original to SiriAIUltra and is
released under the project's MIT license.

## Node.js runtime copy

macOS does not ship Node.js. On the machine where SiriAIUltra is installed
from this checkout, `install` copies the currently running Node.js executable
(this Mac: Node.js v24.14.0, installed by the official `org.nodejs.node.pkg`
package) into the installed app at `runtime/node`. After that, the
LaunchDaemon and `/usr/local/bin/siriaiultra` use the copy, not the system
Node installation.

Node.js is distributed under the MIT license and includes third-party
components. See <https://github.com/nodejs/node/blob/v24.14.0/LICENSE> for
the complete license text of the runtime version used here.
