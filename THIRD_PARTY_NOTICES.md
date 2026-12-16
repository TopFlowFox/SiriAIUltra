# Third-party notices

## siri-llm

This project distributes prebuilt JavaScript runtime bundles
(`runtime/SiriAIUltra.*.js`) produced from a modified snapshot of `siri-llm` 1.6.2
(`BabyBackup/siri-llm`), from:

<https://github.com/githubdulong/Script/tree/master/BabyBackup/siri-llm>

The snapshot was taken from commit
`0269e9de4ee4ccc120a6fe1585b68e760e9c0c45` on 2026-12-16. Its author is
credited in its README as `baby`; the directory is maintained in the
`githubdulong/Script` repository as a backup. The upstream source code itself
is not included in this repository; only the prebuilt runtime and license
files needed to install and run it are kept here.

License: MIT. The full license is in
[`licenses/siri-llm/LICENSE`](licenses/siri-llm/LICENSE).

### @nsnanocat/util

The built `siri-llm` bundles (`runtime/SiriAIUltra.*.js`) include
`@nsnanocat/util` 2.7.5, by VirgilClyne (NSNanoCat), under the Apache
License 2.0. The notice and full license text shipped with the vendored
snapshot are:

- [`licenses/siri-llm/NOTICE`](licenses/siri-llm/NOTICE)
- [`licenses/siri-llm/NSNanoCat-util.txt`](licenses/siri-llm/NSNanoCat-util.txt)

The native Swift host (`Native/SiriAIUltraNative/`) runs these
`runtime/SiriAIUltra.*.js` bundles in macOS's built-in JavaScriptCore
framework. The runtime has local SiriAIUltra modifications: the brand rename,
chat history, multilingual UI, connection page, and Harness bridge
integration. Its original license and notices are unchanged. The Swift host
links only system frameworks (Foundation, Network, Security, JavaScriptCore);
no Node.js or npm runtime is needed by the native version. The Swift host and
install/restore code are original to SiriAIUltra and are released under the
project's MIT license.
