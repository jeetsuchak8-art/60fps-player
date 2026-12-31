# 60fps Video Player

Play a local video smoothly at 60fps using real-time motion interpolation in your browser. Nothing is uploaded — your video never leaves your device.

Live site: https://jeetsuchak8-art.github.io/60fps-player/

MKV files are demuxed in-browser (WebCodecs video/audio). AC-3/E-AC-3
(Dolby Digital / Digital Plus) audio, which no browser decodes natively,
is handled by a lazily loaded WASM decoder in `vendor/` — see
`vendor/README-ac3-decoder.md` for provenance and licenses.
