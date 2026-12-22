# Changelog

All notable changes to this project will be documented in this file.

## 0.4.0 - 2026-12-22

### Changed
- WASM rendering about 1.5x faster with bit-identical output. On wasm32, `@min`, `@max` and `std.math.clamp` on f32 compiled to calls into compiler_rt `fminf`/`fmaxf` (WebAssembly's own min/max propagate NaN, Zig's do not); about 28% of render time was in `fmaxf`. The new `src/fmath.zig` inlines the compiler_rt rules on wasm32 and is the builtin on other targets, so native output and speed are unchanged. 8 voices in Node: 337-412 -> 226-260 ns/sample (ReleaseSmall, 31 -> 32 KB). The filter's `@tan` is unchanged.

### Added
- Build options `-Dwasm-optimize=small|fast|safe|debug` (default `small`, as before) and `-Dwasm-simd=true` (SIMD128). Non-debug WASM builds are stripped, so ReleaseFast is 43 KB instead of about 770 KB. ReleaseFast + SIMD128: 179-227 ns/sample with the same output hash.
- Test that the inline wasm32 min/max rules equal compiler_rt `fminf`/`fmaxf` bit for bit (NaN, signed zeros, infinities, subnormals, random bit patterns).
- CI builds the ReleaseFast + SIMD128 WASM variant.

## [0.3.0] - 2026-12-22

### Changed
- `PolySynth.render` processes voice-major blocks of 128 frames (shared LFO modulation per block, then each voice over the block, summed into the bus in voice order) instead of looping over voices inside every sample. Output is bit-identical. `celestine bench --voices 8` (ReleaseFast, Apple M-series) went from 211.6 to 149.2 ns/sample, `--voices 4` from 96.7 to 82.4 ns/sample; one voice and the WebAssembly build are unchanged in speed.
- README: the WebAssembly artifact is about 31 KB (ReleaseSmall), not 12 KB; it grew with the 0.2.0 features.

### Added
- Test that compares the block renderer sample-for-sample (bitwise) with the previous loop across all presets, block-crossing lengths, note-ons and releases that end mid-block (30 tests).

## [0.2.0] - 2026-11-20

### Added
- 8-voice `PolySynth` with priority voice stealing (releasing voices first, then oldest) and sustain pedal handling.
- Effects: chorus and feedback delay line with exact echo timing and bounded feedback.
- LFO module (sine, triangle, saw, square, sample-and-hold) for pitch, filter and amplitude modulation.
- RIFF WAV writer with 16-bit PCM and 32-bit IEEE float encodings, streamed to disk.
- Patch presets, selectable from the CLI and through `celestine_load_preset`.
- FFT analysis windows (Hann, Hamming, Blackman-Harris, rectangular), parabolic sub-bin peak interpolation, spectral centroid, 85 percent rolloff and spectral flatness.
- CLI subcommands `render`, `chord`, `analyze`, `bench` and `presets`, each with `--json` output. Durations accept fractional seconds and are clamped to 0.05 to 600 s.
- WASM exports for polyphonic note on and off, all-notes-off, presets, parameter setting, active voice count, peak frequency, spectral centroid and RMS.

### Changed
- State variable filter rewritten as a topology-preserving (zero-delay feedback) SVF, which stays stable near Nyquist at high resonance.
- Triangle oscillator uses PolyBLAMP correction, and pulse width modulation is DC-neutral.
- ADSR stages use exponential curves, and a zero-sustain percussive release can no longer stall.
- Soft clipper is C1-continuous.

## 0.1.0 - 2026-11-08

### Added
- Initial release of Celestine audio DSP modular synthesizer and oscilloscope engine.
- Band-limited oscillator waveforms (Sine, Saw, Square, Triangle, Noise) with PolyBLEP anti-aliasing.
- State Variable Filter (SVF) with resonant Low-pass, High-pass, Band-pass, and Notch responses.
- Dual ADSR envelope generators for amplitude and filter cutoff modulation.
- In-place Radix-2 Cooley-Tukey 1024-point FFT with Hann windowing for real-time spectral visualization.
- Freestanding WebAssembly compilation target yielding a 12 KB binary for WebAudio worklets.
