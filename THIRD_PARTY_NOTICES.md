# Third-party notices

## siri-llm

This project embeds and executes a snapshot of `siri-llm` 1.6.2
(`BabyBackup/siri-llm`), from:

<https://github.com/githubdulong/Script/tree/master/BabyBackup/siri-llm>

The snapshot is under `第三方源码/siri-llm/` and was taken from commit
`0269e9de4ee4ccc120a6fe1585b68e760e9c0c45` on 2026-12-16. Its author is
credited in its README as `baby`; the directory is maintained in the
`githubdulong/Script` repository as a backup.

License: MIT. The full license is in
[`第三方源码/siri-llm/LICENSE`](</Users/neartop/SiriAIUltra/第三方源码/siri-llm/LICENSE>).

### @nsnanocat/util

The built `siri-llm` bundles (`dist/SiriAIUltra.*.js`) include
`@nsnanocat/util` 2.7.5, by VirgilClyne (NSNanoCat), under the Apache
License 2.0. The notice and full license text shipped with the vendored
snapshot are:

- [`第三方源码/siri-llm/NOTICE`](</Users/neartop/SiriAIUltra/第三方源码/siri-llm/NOTICE>)
- [`第三方源码/siri-llm/licenses/NSNanoCat-util.txt`](</Users/neartop/SiriAIUltra/第三方源码/siri-llm/licenses/NSNanoCat-util.txt>)

The native Swift host (`Native/SiriAIUltraNative/`) runs these
`dist/SiriAIUltra.*.js` bundles in macOS's built-in JavaScriptCore framework.
The snapshot has a small local patch for SiriAIUltra's settings panel: a
sixth page "聊天记录" and its `chatHistory` field in the state API
(`src/web-client.mjs`, `src/web-api.mjs`, `src/session.mjs`,
`src/web-style.mjs`, and the rebuilt `dist/SiriAIUltra.web.js`). Its original
license and notices are unchanged.
It links only system frameworks (Foundation, Network, Security,
JavaScriptCore); no Node.js, npm module, or other third-party runtime is
needed by the native version. The Swift host and install/restore code are
original to SiriAIUltra and are released under the project's MIT license.
