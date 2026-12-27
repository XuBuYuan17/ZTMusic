# Third-party notices

The `arrow-up`, `disc`, `queue-music`, `library-music`, `audio-quality`, and
`palette` icons in `src/lib/components/ui/Icon.svelte` are from
[Material Symbols](https://github.com/google/material-design-icons), copyright Google LLC,
licensed under the [Apache License, Version 2.0](public/licenses/Material-Symbols-LICENSE.txt).
They correspond to the Rounded `arrow_upward`, `album`, `queue_music`,
`library_music`, `graphic_eq`, and `palette` symbols.

## Bili Music

The WBI permutation and test vectors in `src/lib/player/bilibili-search.ts` and
its test are adapted from [Bili Music](https://github.com/Jmiao11/bili-music),
commit `4ba24178dd8626fc1322cf38a296b731ecf650a0`, `src-tauri/src/wbi.rs`.

MIT License

Copyright (c) 2026 Jmiao11

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

## RustMusic (NetEase WEAPI protocol layer)

The encryption chain and the API request/response handling in
`src-tauri/src/sources/netease/` are adapted from
[RustMusic](https://github.com/LingyunStudio/RustMusic), commit
`94627ec362cae1f1912e72ccf9a597fad02f9da4`, files
`src-tauri/src/netease/{crypto,url,search,lyric,playlists}.rs`.

Copyright 2026 LingyunStudio (RustMusic)

Licensed under the Apache License, Version 2.0 (the "License"); you may not use
these files except in compliance with the License. A copy of the License is
vendored in
[`public/licenses/RustMusic-LICENSE.txt`](public/licenses/RustMusic-LICENSE.txt)
and is also available at <https://www.apache.org/licenses/LICENSE-2.0>.
Unless required by applicable law or agreed to in writing, software distributed
under the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR
CONDITIONS OF ANY KIND, either express or implied. See the License for the
specific language governing permissions and limitations under the License.

Changes made in this repository:

- Transport rewritten from synchronous `ureq` to the existing asynchronous
  `reqwest` + `rustls` client, connecting to `music.163.com` directly with no
  relay server and no local HTTP proxy.
- `String` errors replaced by the `SourceError` enum the source registry uses to
  decide whether switching source can help.
- Removed EAPI, word-level YRC lyrics, login, charts and search suggestions; only
  the four contract capabilities remain.
- Quality ladder trimmed to the four tiers the app exposes
  (`lossless` / `exhigh` / `higher` / `standard`).
- Upstream JSON mapped into `TrackMeta` / `StreamInfo` / `LyricPayload` instead of
  re-exporting NetEase field names, and covered by known-value tests whose
  reference vectors were produced with an independent implementation.
