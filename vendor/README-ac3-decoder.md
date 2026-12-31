# Vendored AC-3 / E-AC-3 decoder

`mediabunny-ac3.worker.js` is the unmodified worker bundle from
`@mediabunny/ac3` version 1.66.8 (https://mediabunny.dev/guide/extensions/ac3),
a WebAssembly build of FFmpeg's AC-3/E-AC-3 decoders. It is loaded lazily,
only when an MKV with an AC-3/E-AC-3 audio track is opened, because no
browser exposes AC-3/E-AC-3 through WebCodecs.

Licenses: the Mediabunny AC3 package is MPL-2.0 (see
`LICENSE-mediabunny-ac3.txt`); the bundled FFmpeg code is LGPL-2.1
(see `licenses/ffmpeg/`).
