# Celestine

Audio DSP Modular Synthesizer & Oscilloscope

An audio DSP modular synthesizer engine and 1024-point real-time FFT spectrum analyzer compiled to native binaries and a freestanding WebAssembly artifact of about 33 KB (ReleaseSmall) (`-target wasm32-freestanding`), written in Zig.

## Architecture

- Band-Limited Oscillators: PolyBLEP (polynomial band-limited step) corrects Sawtooth and Square, PolyBLAMP corrects Triangle. Aliasing is reduced, not removed; see the measurements below.
- State Variable Filter (SVF): Provides continuous low-pass, high-pass, band-pass, and notch outputs with resonance (Q) and envelope tracking.
- Modular Modulation: Dual-operator Frequency Modulation (FM) and additive routing with ADSR amplitude and filter cutoff envelopes.
- Real-Time FFT Analyzer: In-place Radix-2 Cooley-Tukey 1024-point FFT with Hann windowing extracts 512 magnitude bins. Magnitudes are corrected for the window, so a bin-centred sine of amplitude 0.8 reads 0.8 with every window.
- Zero Runtime Allocation: The render loop uses only the engine's own fixed buffers and the stack; it never allocates.

## Measured Oscillator Quality

Rendered through the WebAssembly build at 44.1 kHz with the filter opened to 21 kHz, analysed with an independent 32768-point FFT. Aliasing is the energy outside the harmonics relative to the energy in them; "naive" is the same waveform without correction. Pitch is within 0.07 cents of equal temperament for all of them.

| Note | Saw | naive | Square | naive | Triangle | naive |
|---|---|---|---|---|---|---|
| A2 (110 Hz) | -42.9 dB | -25.3 dB | -44.6 dB | -27.1 dB | -87.6 dB | -76.7 dB |
| A4 (440 Hz) | -36.6 dB | -19.1 dB | -38.4 dB | -20.9 dB | -73.2 dB | -58.8 dB |
| C7 (2093 Hz) | -29.2 dB | -12.1 dB | -31.1 dB | -13.8 dB | -52.1 dB | -37.9 dB |
| C8 (4186 Hz) | -25.7 dB | -9.1 dB | -31.8 dB | -11.4 dB | -48.8 dB | -31.4 dB |

## 0.4.0: Faster WebAssembly

WebAssembly's `f32.min`/`f32.max` return NaN when an operand is NaN, while Zig's `@min`/`@max` return the other operand, so on wasm32 every `@min`, `@max` and `std.math.clamp` on the per-sample paths compiled to a call into compiler_rt's `fminf`/`fmaxf`; a profile in Node put about 28% of render time in `fmaxf` alone. `src/fmath.zig` inlines the same rules on wasm32 (a NaN operand loses, -0.0 orders below +0.0) and is the plain builtin elsewhere, so native code is unchanged and WASM output is bit-identical. The filter's per-sample `@tan` is untouched.

The WASM build also takes two options: `-Dwasm-optimize=` (`small` by default, or `fast`, `safe`, `debug`; non-debug builds are stripped) and `-Dwasm-simd=true` to let LLVM use SIMD128.

Node 26, Apple M-series, 8 voices, 1024-frame blocks, CPU time, three interleaved rounds (the machine was loaded, so absolute numbers are noisy). Every build renders the same SHA-256 over all six presets, poly and mono, with parameter changes and releases:

| Build | Size | 0.3.0 | 0.4.0 |
|---|---|---|---|
| ReleaseSmall (default) | 31-32 KB | 337-412 ns/sample | 226-260 ns/sample |
| ReleaseFast | 43 KB stripped | 288-363 ns/sample | 202-251 ns/sample |
| ReleaseFast + SIMD128 | 43 KB stripped | 297-359 ns/sample | 179-227 ns/sample |

```bash
zig build                                            # zig-out/bin/celestine.wasm, ReleaseSmall
zig build -Dwasm-optimize=fast -Dwasm-simd=true      # fastest; needs a SIMD128-capable runtime
```

## 0.3.0: Faster Polyphonic Rendering

`PolySynth.render` now works in voice-major blocks of 128 frames: the shared LFO modulation for the block is computed first, then each active voice runs over the whole block and adds into a block bus in voice order. Each sample goes through the same floating-point operations in the same order as before, so the output is bit-identical (a test compares every sample against the 0.2.0 loop for all six presets, with notes starting and releasing mid-block), and rendered WAV files are byte-for-byte unchanged.

`celestine bench` (ReleaseFast, Apple M-series, `warm_pad`, 2,000,000 frames, median of six interleaved runs):

| Voices | 0.2.0 | 0.3.0 |
|---|---|---|
| 8 | 211.6 ns/sample | 149.2 ns/sample (1.42x) |
| 4 | 96.7 ns/sample | 82.4 ns/sample |
| 1 | 27.7 ns/sample | 27.6 ns/sample |

The WebAssembly build (ReleaseSmall, run in Node) rendered at the same speed as before in 0.3.0 (about 270 ns/sample with 8 voices); 0.4.0 speeds it up (see above).

## 0.2.0 Additions

- 8-voice polyphony with voice stealing and sustain pedal, chorus and delay effects, an LFO, and named presets.
- Zero-delay-feedback state variable filter that remains stable near Nyquist at high resonance.
- Spectral telemetry: windowed FFT (Hann, Hamming, Blackman-Harris, rectangular), sub-bin peak interpolation, centroid, rolloff and flatness.
- WAV export as 16-bit PCM or 32-bit float.

```bash
./zig-out/bin/celestine render 0.5 --preset init_saw --note 57 --out a3.wav
./zig-out/bin/celestine chord --notes 60,64,67,71 --preset warm_pad --out cmaj7.wav --float32
./zig-out/bin/celestine analyze --freq 1000 --waveform square --window blackman_harris --json
./zig-out/bin/celestine bench --voices 8 --json
./zig-out/bin/celestine presets
```

New WASM exports (the 0.1.0 exports are unchanged):

```c
void     celestine_poly_note_on(uint8_t midi_note, float velocity);
void     celestine_poly_note_off(uint8_t midi_note);
void     celestine_all_notes_off(void);
void     celestine_load_preset(uint32_t preset_id);
void     celestine_set_param(uint32_t param_id, float value);
uint32_t celestine_get_active_voices(void);
float    celestine_get_peak_freq(void);
float    celestine_get_spectral_centroid(void);
float    celestine_get_rms(void);
```

## WebAssembly Exported API

```c
void celestine_init(float sample_rate);
void celestine_note_on(uint8_t midi_note, float velocity);
void celestine_note_off(void);
void celestine_set_param(uint32_t param_id, float value);
float* celestine_render(uint32_t frames);
float* celestine_get_spectrum(void);
uint32_t celestine_get_spectrum_size(void);
float* celestine_get_buffer_ptr(void);
uint32_t celestine_get_buffer_size(void);
```

`celestine_render` writes at most 2048 frames per call. Notes above 127 are treated as 127.

### Parameters of `celestine_set_param`

Values outside the range are clamped; NaN and infinity are ignored.

| Id | Parameter | Range |
|---|---|---|
| 0 | Master volume | 0 to 1 |
| 1, 2 | Oscillator 1 / 2 waveform | 0 sine, 1 saw, 2 square, 3 triangle, 4 noise |
| 3 | FM depth (oscillator 2 into 1), in cycles | 0 to 10 |
| 4 | Filter cutoff, Hz | 20 to 0.49 x sample rate |
| 5 | Filter resonance (Q) | 0.5 to 20 |
| 6 | Filter type | 0 low-pass, 1 high-pass, 2 band-pass, 3 notch, 4 peak, 5 all-pass |
| 7 | Oscillator mix (0 = oscillator 1 only) | 0 to 1 |
| 8 | Oscillator 2 detune, cents | -2400 to 2400 |
| 9 | Pulse width | 0.02 to 0.98 |
| 10 | Filter envelope amount, Hz | -10000 to 15000 |
| 11, 12, 13, 14 | Amplitude attack, decay (s), sustain, release (s) | 0.001 to 5, 0.001 to 5, 0 to 1, 0.001 to 10 |
| 15, 16, 17, 18 | Filter attack, decay, sustain, release | as above |
| 19, 20 | LFO rate (Hz), depth | 0.05 to 50, 0 to 1 |
| 21 | LFO waveform | 0 sine, 1 triangle, 2 saw up, 3 saw down, 4 square, 5 sample and hold |
| 22 | LFO target | 0 none, 1 pitch, 2 cutoff, 3 amplitude, 4 pulse width, 5 FM depth |
| 23 | Drive | 0.5 to 8 |
| 24 | Glide (mono mode), s | 0 to 2 |
| 25, 26, 27 | Delay time (ms), feedback, wet mix | 0.5 to 371 at 44.1 kHz, 0 to 0.9, 0 to 1 |
| 28 | Polyphony | below 0.5 mono, otherwise 8 voices |
| 29 | Envelope curve | 0 linear, 1 exponential |
| 30 | FFT window | 0 Hann, 1 Hamming, 2 Blackman-Harris, 3 rectangular |
| 31 | Pitch bend, semitones | -12 to 12 |
| 32 | Sustain pedal | below 0.5 up, otherwise down |
| 33, 34 | Chorus rate (Hz), depth (ms) | 0.05 to 10, 0 to 10 |
| 35 | Delay feedback damping | 0 to 0.95 |

## CLI Usage

```bash
# Render 2 seconds of synthesized audio and display spectral telemetry
celestine render 2
```

Durations are clamped to 0.05 to 600 seconds, and the file holds exactly the requested length. The notes are released after three fifths of it; the reported spectrum is taken just before. An unknown option, preset or value ends with a message on stderr and exit code 2, a failed write with exit code 1.

## Building and Testing

```bash
# Run unit tests
zig build test

# Compile freestanding WebAssembly artifact and native CLI
zig build -Doptimize=ReleaseSmall
```

## License

MIT License - Copyright (c) 2026 Jeong Hoon Kim
