# Third-party notices

## siri-llm

This project includes a modified snapshot of `siri-llm` 1.6.2
(`BabyBackup/siri-llm`), originally from:

<https://github.com/githubdulong/Script/tree/master/BabyBackup/siri-llm>

The snapshot was taken from commit
`0269e9de4ee4ccc120a6fe1585b68e760e9c0c45` on 2026-12-16. Its author is
credited in its README as `baby`; the directory is maintained in the
`githubdulong/Script` repository as a backup. The integrated source lives in
`Core/` in this repository.

License: MIT. The full license is in
[`Core/LICENSE`](Core/LICENSE).

### @nsnanocat/util

The built `siri-llm` bundles (`Core/dist/SiriAIUltra.*.js`) include
`@nsnanocat/util` 2.7.5, by VirgilClyne (NSNanoCat), under the Apache
License 2.0. The notice and full license text shipped with the snapshot are:

- [`Core/NOTICE`](Core/NOTICE)
- [`Core/licenses/NSNanoCat-util.txt`](Core/licenses/NSNanoCat-util.txt)

The native Swift host (`Native/SiriAIUltraNative/`) runs these
`Core/dist/SiriAIUltra.*.js` bundles in macOS's built-in JavaScriptCore
framework. The snapshot has local SiriAIUltra modifications: the brand rename,
chat history, multilingual UI, connection page, and Harness bridge
integration. Its original license and notices are unchanged. The Swift host
links only system frameworks (Foundation, Network, Security, JavaScriptCore);
no Node.js or npm runtime is needed by the native version. The Swift host and
install/restore code are original to SiriAIUltra and are released under the
project's MIT license.
