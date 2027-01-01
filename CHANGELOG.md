# Changelog

All notable changes to this project will be documented in this file.

## 0.5.1 - 2027-01-02

### Fixed
- Changing an envelope time or the sustain level while a note was being released recomputed the linear release from the sustain level instead of the level the release had started at. A note let go during its attack with sustain at 0 then faded for 190 s instead of 0.2 s and kept its voice busy; with sustain at 0.1 it took 1.8 s. The release now keeps its length.
- Changing the sustain level (`celestine_set_param` ids 13 and 17) of a held note stepped its loudness within one sample, which clicks. The level now moves at the speed of the other gain ramps, full scale in 4 ms.

Output is bit-identical to 0.5.0 unless an envelope parameter changes while a note sounds.

## 0.5.0 - 2026-12-24

### Fixed
- Spectrum magnitudes were not corrected for the window: a full-scale sine read 0.5 with Hann and 0.36 with Blackman-Harris (-6 and -9 dB in `computeSpectrumDb`), and bin 0 read twice the constant part. A sine now reads its amplitude with every window.
- `render` and `chord` cut the length down to whole 1024-frame blocks while reporting the requested seconds; the file now has exactly the requested length.
- Turning the delay off and later on again replayed up to 93 ms of old audio.
- Clicks when a sounding voice was retriggered or stolen with another velocity, and when the master volume or mono/poly mode changed during a note. These gains now ramp over 3 to 4 ms.
- Preset delays were silently shortened at high sample rates (65 ms became 21 ms at 192 kHz). The delay line grew from 4096 to 16384 samples.
- The filter became unstable at sample rates below 41 Hz (`celestine_init` accepts any rate from 1 Hz).
- A note number above 127 passed from JavaScript with glide on could leave the voice without a valid pitch for good.
- CLI: output redirected to a file that another command had written to overwrote it from the start. Unknown commands, options, presets and unreadable values were ignored or replaced by defaults with exit code 0; they are now errors (exit code 2). Notes and frequencies the sample rate cannot carry are refused instead of sounding at another pitch.
- WAV: a frame count that does not fit the 32-bit header is refused instead of overflowing.
- README: the oscillators use PolyBLEP and PolyBLAMP, not sinc tables.

### Added
- `celestine_set_param` ids 32 (sustain pedal), 33 and 34 (chorus rate and depth) and 35 (delay damping), and a table of all parameters in the README.
- Measured aliasing and pitch accuracy in the README; FFT test against a direct f64 DFT.

Output for unchanged notes and parameters is bit-identical to 0.4.0.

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
