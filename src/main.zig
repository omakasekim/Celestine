const std = @import("std");
pub const osc = @import("oscillator.zig");
pub const filter = @import("filter.zig");
pub const envelope = @import("envelope.zig");
pub const lfo = @import("lfo.zig");
pub const effects = @import("effects.zig");
pub const fft = @import("fft.zig");
pub const synth = @import("synth.zig");
pub const poly = @import("poly.zig");
pub const wav = @import("wav.zig");
pub const wasm = @import("wasm.zig");

const VERSION = "0.4.0";

pub fn main(init: std.process.Init) !void {
    var out_buf: [4096]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writerStreaming(init.io, &out_buf);
    const out = &stdout_writer.interface;

    run(init, out) catch |err| fail(init.io, 1, "{t}", .{stdout_writer.err orelse err});
    out.flush() catch |err| fail(init.io, 1, "cannot write output: {t}", .{stdout_writer.err orelse err});
}

/// Prints one line to stderr and exits: 2 for a bad command line, 1 for a failed operation.
fn fail(io: std.Io, code: u8, comptime fmt: []const u8, params: anytype) noreturn {
    var buf: [1024]u8 = undefined;
    var stderr_writer = std.Io.File.stderr().writerStreaming(io, &buf);
    stderr_writer.interface.print("celestine: " ++ fmt ++ "\n", params) catch {};
    stderr_writer.interface.flush() catch {};
    std.process.exit(code);
}

/// The value after an option; a missing one is an error, not a silent default.
fn valueOf(io: std.Io, args: *std.process.Args.Iterator, option: []const u8) []const u8 {
    return args.next() orelse fail(io, 2, "{s} needs a value", .{option});
}

fn intOption(comptime T: type, io: std.Io, args: *std.process.Args.Iterator, option: []const u8, min: T, max: T) T {
    const text = valueOf(io, args, option);
    const n = std.fmt.parseInt(T, text, 10) catch fail(io, 2, "{s}: '{s}' is not a whole number from {d} to {d}", .{ option, text, min, max });
    if (n < min or n > max) fail(io, 2, "{s}: '{s}' is not a whole number from {d} to {d}", .{ option, text, min, max });
    return n;
}

fn presetOption(io: std.Io, args: *std.process.Args.Iterator) synth.PresetId {
    const text = valueOf(io, args, "--preset");
    return synth.PresetId.fromName(text) orelse fail(io, 2, "unknown preset '{s}' (see 'celestine presets')", .{text});
}

/// Highest frequency the oscillators produce; `Oscillator.setFrequency` clamps to it.
fn maxFrequency(sample_rate: u32) f32 {
    return @as(f32, @floatFromInt(sample_rate)) * 0.49;
}

fn requireNoteInRange(io: std.Io, note: u8, sample_rate: u32) void {
    const freq = synth.midiNoteToFreq(note);
    if (freq > maxFrequency(sample_rate)) {
        fail(io, 2, "note {d} ({d:.1} Hz) is above the {d:.0} Hz that a sample rate of {d} Hz can carry", .{ note, freq, maxFrequency(sample_rate), sample_rate });
    }
}

fn run(init: std.process.Init, out: *std.Io.Writer) !void {
    var args = init.minimal.args.iterate();
    _ = args.next(); // skip program name

    const cmd = args.next() orelse {
        try printUsage(out);
        return;
    };

    if (std.mem.eql(u8, cmd, "--help") or std.mem.eql(u8, cmd, "-h") or std.mem.eql(u8, cmd, "help")) {
        try printUsage(out);
        return;
    }

    if (std.mem.eql(u8, cmd, "--version") or std.mem.eql(u8, cmd, "-v") or std.mem.eql(u8, cmd, "version")) {
        try out.print("Celestine v{s} (Audio DSP Modular Synthesizer & Oscilloscope)\n", .{VERSION});
        return;
    }

    if (std.mem.eql(u8, cmd, "render")) {
        try runRenderCmd(init.io, out, &args);
        return;
    }

    if (std.mem.eql(u8, cmd, "chord")) {
        try runChordCmd(init.io, out, &args);
        return;
    }

    if (std.mem.eql(u8, cmd, "analyze")) {
        try runAnalyzeCmd(init.io, out, &args);
        return;
    }

    if (std.mem.eql(u8, cmd, "bench")) {
        try runBenchCmd(init.io, out, &args);
        return;
    }

    if (std.mem.eql(u8, cmd, "presets")) {
        var json_mode = false;
        while (args.next()) |arg| {
            if (!std.mem.eql(u8, arg, "--json")) fail(init.io, 2, "presets: unknown argument '{s}'", .{arg});
            json_mode = true;
        }
        try runPresetsCmd(out, json_mode);
        return;
    }

    fail(init.io, 2, "unknown command '{s}' (see 'celestine --help')", .{cmd});
}

fn printUsage(out: *std.Io.Writer) !void {
    try out.writeAll(
        \\Celestine: Audio DSP Modular Synthesizer & Oscilloscope
        \\Usage: celestine <command> [options]
        \\
        \\Commands:
        \\  render [seconds] [opts]   Render mono note, inspect FFT telemetry, optional WAV output
        \\      --note <midi>         MIDI note 0..127 (default: 69 = A4 440 Hz)
        \\      --preset <name>       Patch preset name (default: init_saw)
        \\      --rate <hz>           Sample rate in Hz (default: 44100)
        \\      --out <file.wav>      Write rendered audio to RIFF WAV file
        \\      --float32             Encode WAV as 32-bit IEEE float instead of 16-bit PCM
        \\      --json                Emit machine-readable JSON telemetry
        \\
        \\  chord [seconds] [opts]    Render polyphonic chord via 8-voice PolySynth
        \\      --notes <m1,m2,...>   Comma-separated MIDI notes (default: 60,64,67,72)
        \\      --preset <name>       Patch preset name (default: warm_pad)
        \\      --rate <hz>           Sample rate in Hz (default: 44100)
        \\      --out <file.wav>      Write rendered chord to RIFF WAV file
        \\      --float32             Encode WAV as 32-bit IEEE float instead of 16-bit PCM
        \\      --json                Emit machine-readable JSON telemetry
        \\
        \\  analyze [opts]            Run 1024-point windowed FFT & spectral telemetry on a test tone
        \\      --freq <hz>           Oscillator frequency in Hz (default: 440.0)
        \\      --waveform <name>     sine | saw | square | triangle | noise (default: sine)
        \\      --window <name>       hann | hamming | blackman_harris | rectangular (default: hann)
        \\      --rate <hz>           Sample rate in Hz (default: 44100)
        \\      --json                Emit machine-readable JSON telemetry
        \\
        \\  bench [opts]              Benchmark polyphonic DSP render and 1024-pt FFT throughput
        \\      --frames <n>          Total audio frames to render (default: 441000)
        \\      --voices <1..8>       Active simultaneous voices (default: 4)
        \\      --ffts <n>            Number of 1024-point FFT passes (default: 2000)
        \\      --json                Emit machine-readable JSON metrics
        \\
        \\  presets [--json]          List built-in synthesizer patch presets
        \\  --version, -v             Print engine version
        \\  --help, -h                Print this help message
        \\
    );
}

fn parseWaveformName(str: []const u8) ?osc.Waveform {
    if (std.mem.eql(u8, str, "sine")) return .sine;
    if (std.mem.eql(u8, str, "saw")) return .saw;
    if (std.mem.eql(u8, str, "square")) return .square;
    if (std.mem.eql(u8, str, "triangle") or std.mem.eql(u8, str, "tri")) return .triangle;
    if (std.mem.eql(u8, str, "noise")) return .noise;
    return null;
}

fn parseWindowName(str: []const u8) ?fft.WindowType {
    if (std.mem.eql(u8, str, "hann")) return .hann;
    if (std.mem.eql(u8, str, "hamming")) return .hamming;
    if (std.mem.eql(u8, str, "blackman_harris") or std.mem.eql(u8, str, "bh")) return .blackman_harris;
    if (std.mem.eql(u8, str, "rectangular") or std.mem.eql(u8, str, "rect")) return .rectangular;
    return null;
}

/// Parses "60,64,67". Every entry must be a MIDI note 0..127, and at most
/// `MAX_VOICES` of them fit.
pub fn parseMidiNotesList(csv: []const u8, out_notes: *[poly.MAX_VOICES]u8) error{ BadNote, TooManyNotes }!usize {
    var count: usize = 0;
    var it = std.mem.splitScalar(u8, csv, ',');
    while (it.next()) |token| {
        const note = std.fmt.parseInt(u8, std.mem.trim(u8, token, " \t"), 10) catch return error.BadNote;
        if (note > 127) return error.BadNote;
        if (count >= out_notes.len) return error.TooManyNotes;
        out_notes[count] = note;
        count += 1;
    }
    return count;
}

/// Parses a duration in seconds (fractional allowed) and clamps it to
/// [0.05, 600] so frame counts always fit the u32 WAV header field.
fn parseSeconds(arg: []const u8) error{BadSeconds}!f64 {
    const v = std.fmt.parseFloat(f64, arg) catch return error.BadSeconds;
    if (!std.math.isFinite(v) or v <= 0.0) return error.BadSeconds;
    return std.math.clamp(v, 0.05, 600.0);
}

fn secondsArgument(io: std.Io, command: []const u8, arg: []const u8) f64 {
    if (std.mem.startsWith(u8, arg, "--")) fail(io, 2, "{s}: unknown option '{s}'", .{ command, arg });
    return parseSeconds(arg) catch fail(io, 2, "{s}: '{s}' is not a duration in seconds", .{ command, arg });
}

fn framesFor(seconds: f64, sample_rate: u32) usize {
    const sr: f64 = @floatFromInt(sample_rate);
    return @intFromFloat(@round(seconds * sr));
}

test "parseSeconds accepts fractions, clamps the range and rejects the rest" {
    try std.testing.expectEqual(@as(f64, 0.25), try parseSeconds("0.25"));
    try std.testing.expectEqual(@as(f64, 600.0), try parseSeconds("1e12"));
    try std.testing.expectEqual(@as(f64, 0.05), try parseSeconds("0.001"));
    for ([_][]const u8{ "-3", "0", "nan", "inf", "abc", "", "1s" }) |bad| {
        try std.testing.expectError(error.BadSeconds, parseSeconds(bad));
    }
    try std.testing.expectEqual(@as(usize, 11025), framesFor(0.25, 44100));
}

const RenderStats = struct {
    peak_amp: f32,
    rms: f32,
    /// Spectrum of the last 1024 samples before the notes are released.
    sustain: fft.SpectralMetrics,
};

/// Renders exactly `total_frames`, releasing the notes after three fifths of them.
fn renderNote(engine: anytype, total_frames: usize, writer: ?*wav.StreamWriter) !RenderStats {
    var buffer: [1024]f32 = undefined;
    const release_frame = (total_frames * 3) / 5;
    var stats = RenderStats{ .peak_amp = 0.0, .rms = 0.0, .sustain = engine.getSpectralMetrics() };
    var sum_sq: f64 = 0.0;
    var pos: usize = 0;
    while (pos < total_frames) {
        if (pos == release_frame) {
            stats.sustain = engine.getSpectralMetrics();
            if (@hasDecl(@TypeOf(engine.*), "allNotesOff")) engine.allNotesOff() else engine.noteOff();
        }
        const end = if (pos < release_frame) release_frame else total_frames;
        const chunk = buffer[0..@min(buffer.len, end - pos)];
        engine.render(chunk);
        if (writer) |w| try w.writeFrames(chunk);
        for (chunk) |s| {
            stats.peak_amp = @max(stats.peak_amp, @abs(s));
            sum_sq += @as(f64, s) * @as(f64, s);
        }
        pos += chunk.len;
    }
    stats.rms = @floatCast(@sqrt(sum_sq / @as(f64, @floatFromInt(total_frames))));
    return stats;
}

/// `renderNote` with the optional WAV file around it.
fn renderToFile(io: std.Io, engine: anytype, total_frames: usize, sample_rate: u32, path: ?[]const u8, format: wav.WavFormat) RenderStats {
    const p = path orelse return renderNote(engine, total_frames, null) catch unreachable; // only writing can fail
    var writer = wav.StreamWriter.create(io, p, sample_rate, @intCast(total_frames), format) catch |err|
        fail(io, 1, "cannot create '{s}': {t}", .{ p, err });
    defer writer.close();
    return renderNote(engine, total_frames, &writer) catch |err| fail(io, 1, "cannot write '{s}': {t}", .{ p, err });
}

test "render writes exactly the requested number of frames" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    for ([_]usize{ 1, 400, 1023, 22050 }) |frames| {
        var engine = synth.Synth.init(44100.0);
        engine.noteOn(69, 0.9);
        var writer = wav.StreamWriter{ .io = io, .file = try tmp.dir.createFile(io, "x.raw", .{}), .format = .pcm16 };
        const stats = renderNote(&engine, frames, &writer);
        writer.close();
        _ = try stats;
        try std.testing.expectEqual(@as(u64, frames * 2), (try tmp.dir.statFile(io, "x.raw", .{})).size);
    }
}

fn runRenderCmd(io: std.Io, out: *std.Io.Writer, args: *std.process.Args.Iterator) !void {
    var seconds: f64 = 1.0;
    var midi_note: u8 = 69;
    var preset: synth.PresetId = .init_saw;
    var sample_rate: u32 = 44100;
    var wav_path: ?[]const u8 = null;
    var wav_format: wav.WavFormat = .pcm16;
    var json_mode = false;

    while (args.next()) |arg| {
        if (std.mem.eql(u8, arg, "--note")) {
            midi_note = intOption(u8, io, args, "--note", 0, 127);
        } else if (std.mem.eql(u8, arg, "--preset")) {
            preset = presetOption(io, args);
        } else if (std.mem.eql(u8, arg, "--rate")) {
            sample_rate = intOption(u32, io, args, "--rate", 8000, 192000);
        } else if (std.mem.eql(u8, arg, "--out")) {
            wav_path = valueOf(io, args, "--out");
        } else if (std.mem.eql(u8, arg, "--float32")) {
            wav_format = .float32;
        } else if (std.mem.eql(u8, arg, "--json")) {
            json_mode = true;
        } else {
            seconds = secondsArgument(io, "render", arg);
        }
    }

    requireNoteInRange(io, midi_note, sample_rate);
    const sr_f: f32 = @floatFromInt(sample_rate);
    var engine = synth.Synth.init(sr_f);
    engine.loadPreset(preset);
    engine.noteOn(midi_note, 0.9);

    const total_frames = framesFor(seconds, sample_rate);
    const stats = renderToFile(io, &engine, total_frames, sample_rate, wav_path, wav_format);
    const sustain_metrics = stats.sustain;
    const peak_amp = stats.peak_amp;
    const overall_rms = stats.rms;
    const note_freq = synth.midiNoteToFreq(midi_note);

    if (json_mode) {
        try out.print(
            "{{\"command\":\"render\",\"preset\":\"{s}\",\"midi_note\":{d},\"note_freq_hz\":{d:.2},\"sample_rate\":{d},\"seconds\":{d:.3},\"frames\":{d},\"peak_amplitude\":{d:.5},\"rms\":{d:.5},\"sustain_fft\":{{\"peak_bin\":{d},\"peak_freq_hz\":{d:.2},\"peak_magnitude\":{d:.5},\"centroid_hz\":{d:.2},\"rolloff_85_hz\":{d:.2},\"flatness\":{d:.5}}}}}\n",
            .{
                preset.name(),
                midi_note,
                note_freq,
                sample_rate,
                seconds,
                total_frames,
                peak_amp,
                overall_rms,
                sustain_metrics.peak_bin,
                sustain_metrics.peak_freq_hz,
                sustain_metrics.peak_magnitude,
                sustain_metrics.centroid_hz,
                sustain_metrics.rolloff_85_hz,
                sustain_metrics.flatness,
            },
        );
    } else {
        try out.print("Preset: {s} | Note: MIDI {d} ({d:.2} Hz) | Sample Rate: {d} Hz\n", .{ preset.name(), midi_note, note_freq, sample_rate });
        try out.print("Render complete: {d:.2}s ({d} frames)\n", .{ seconds, total_frames });
        try out.print("Peak Amplitude: {d:.4} | Overall RMS: {d:.4}\n", .{ peak_amp, overall_rms });
        try out.print(
            "Sustain FFT Peak: Bin {d} ({d:.2} Hz, Mag: {d:.4}) | Centroid: {d:.1} Hz | Rolloff85: {d:.1} Hz | Flatness: {d:.4}\n",
            .{
                sustain_metrics.peak_bin,
                sustain_metrics.peak_freq_hz,
                sustain_metrics.peak_magnitude,
                sustain_metrics.centroid_hz,
                sustain_metrics.rolloff_85_hz,
                sustain_metrics.flatness,
            },
        );
        if (wav_path) |p| {
            try out.print("Wrote WAV: {s} ({s})\n", .{ p, if (wav_format == .pcm16) "16-bit PCM" else "32-bit IEEE float" });
        }
    }
}

fn runChordCmd(io: std.Io, out: *std.Io.Writer, args: *std.process.Args.Iterator) !void {
    var seconds: f64 = 2.0;
    var preset: synth.PresetId = .warm_pad;
    var sample_rate: u32 = 44100;
    var wav_path: ?[]const u8 = null;
    var wav_format: wav.WavFormat = .pcm16;
    var json_mode = false;
    var notes: [poly.MAX_VOICES]u8 = .{ 60, 64, 67, 72, 0, 0, 0, 0 };
    var note_count: usize = 4;

    while (args.next()) |arg| {
        if (std.mem.eql(u8, arg, "--notes")) {
            const csv = valueOf(io, args, "--notes");
            note_count = parseMidiNotesList(csv, &notes) catch |err| switch (err) {
                error.BadNote => fail(io, 2, "--notes: '{s}' is not a comma-separated list of MIDI notes 0..127", .{csv}),
                error.TooManyNotes => fail(io, 2, "--notes: at most {d} notes can sound at once", .{poly.MAX_VOICES}),
            };
        } else if (std.mem.eql(u8, arg, "--preset")) {
            preset = presetOption(io, args);
        } else if (std.mem.eql(u8, arg, "--rate")) {
            sample_rate = intOption(u32, io, args, "--rate", 8000, 192000);
        } else if (std.mem.eql(u8, arg, "--out")) {
            wav_path = valueOf(io, args, "--out");
        } else if (std.mem.eql(u8, arg, "--float32")) {
            wav_format = .float32;
        } else if (std.mem.eql(u8, arg, "--json")) {
            json_mode = true;
        } else {
            seconds = secondsArgument(io, "chord", arg);
        }
    }

    for (notes[0..note_count]) |n| requireNoteInRange(io, n, sample_rate);
    const sr_f: f32 = @floatFromInt(sample_rate);
    var ps = poly.PolySynth.init(sr_f);
    ps.loadPreset(preset);
    for (0..note_count) |i| {
        ps.noteOn(notes[i], 0.85);
    }
    const peak_voices = ps.activeVoiceCount();

    const total_frames = framesFor(seconds, sample_rate);
    const stats = renderToFile(io, &ps, total_frames, sample_rate, wav_path, wav_format);
    const sustain_metrics = stats.sustain;
    const peak_amp = stats.peak_amp;
    const overall_rms = stats.rms;

    if (json_mode) {
        try out.print(
            "{{\"command\":\"chord\",\"preset\":\"{s}\",\"voices\":{d},\"sample_rate\":{d},\"frames\":{d},\"peak_amplitude\":{d:.5},\"rms\":{d:.5},\"sustain_fft\":{{\"peak_bin\":{d},\"peak_freq_hz\":{d:.2},\"peak_magnitude\":{d:.5},\"centroid_hz\":{d:.2},\"rolloff_85_hz\":{d:.2},\"flatness\":{d:.5}}}}}\n",
            .{
                preset.name(),
                peak_voices,
                sample_rate,
                total_frames,
                peak_amp,
                overall_rms,
                sustain_metrics.peak_bin,
                sustain_metrics.peak_freq_hz,
                sustain_metrics.peak_magnitude,
                sustain_metrics.centroid_hz,
                sustain_metrics.rolloff_85_hz,
                sustain_metrics.flatness,
            },
        );
    } else {
        try out.print("PolySynth Chord | Preset: {s} | Voices: {d} | Frames: {d}\n", .{ preset.name(), peak_voices, total_frames });
        try out.print("Peak Amplitude: {d:.4} | Overall RMS: {d:.4}\n", .{ peak_amp, overall_rms });
        try out.print(
            "Sustain FFT Peak: Bin {d} ({d:.2} Hz, Mag: {d:.4}) | Centroid: {d:.1} Hz | Rolloff85: {d:.1} Hz | Flatness: {d:.4}\n",
            .{
                sustain_metrics.peak_bin,
                sustain_metrics.peak_freq_hz,
                sustain_metrics.peak_magnitude,
                sustain_metrics.centroid_hz,
                sustain_metrics.rolloff_85_hz,
                sustain_metrics.flatness,
            },
        );
        if (wav_path) |p| {
            try out.print("Wrote WAV: {s} ({s})\n", .{ p, if (wav_format == .pcm16) "16-bit PCM" else "32-bit IEEE float" });
        }
    }
}

fn runAnalyzeCmd(io: std.Io, out: *std.Io.Writer, args: *std.process.Args.Iterator) !void {
    var freq: f32 = 440.0;
    var waveform: osc.Waveform = .sine;
    var window: fft.WindowType = .hann;
    var sample_rate: u32 = 44100;
    var json_mode = false;

    while (args.next()) |arg| {
        if (std.mem.eql(u8, arg, "--freq")) {
            const v = valueOf(io, args, "--freq");
            freq = std.fmt.parseFloat(f32, v) catch fail(io, 2, "--freq: '{s}' is not a frequency in Hz", .{v});
        } else if (std.mem.eql(u8, arg, "--waveform")) {
            const v = valueOf(io, args, "--waveform");
            waveform = parseWaveformName(v) orelse fail(io, 2, "unknown waveform '{s}'", .{v});
        } else if (std.mem.eql(u8, arg, "--window")) {
            const v = valueOf(io, args, "--window");
            window = parseWindowName(v) orelse fail(io, 2, "unknown window '{s}'", .{v});
        } else if (std.mem.eql(u8, arg, "--rate")) {
            sample_rate = intOption(u32, io, args, "--rate", 8000, 192000);
        } else if (std.mem.eql(u8, arg, "--json")) {
            json_mode = true;
        } else fail(io, 2, "analyze: unknown argument '{s}'", .{arg});
    }
    if (!(freq > 0.0 and freq <= maxFrequency(sample_rate))) {
        fail(io, 2, "--freq must be above 0 and at most {d:.0} Hz at a sample rate of {d} Hz", .{ maxFrequency(sample_rate), sample_rate });
    }

    const sr_f: f32 = @floatFromInt(sample_rate);
    var gen = osc.Oscillator.init(sr_f);
    gen.setWaveform(waveform);
    gen.setFrequency(freq);

    var frame: [fft.FFT_SIZE]f32 = undefined;
    for (0..fft.FFT_SIZE) |i| {
        frame[i] = gen.nextSample(0.0);
    }

    const analyzer = fft.FftAnalyzer.initWithWindow(window);
    const m = analyzer.analyze(&frame, sr_f);

    if (json_mode) {
        try out.print(
            "{{\"command\":\"analyze\",\"waveform\":\"{s}\",\"window\":\"{s}\",\"target_freq_hz\":{d:.2},\"sample_rate\":{d},\"fft_size\":{d},\"peak_bin\":{d},\"peak_freq_hz\":{d:.2},\"peak_magnitude\":{d:.5},\"centroid_hz\":{d:.2},\"rolloff_85_hz\":{d:.2},\"flatness\":{d:.5},\"rms\":{d:.5},\"peak_amplitude\":{d:.5},\"peak_dbfs\":{d:.2},\"crest_factor\":{d:.4},\"zero_crossing_hz\":{d:.2}}}\n",
            .{
                @tagName(waveform),
                @tagName(window),
                freq,
                sample_rate,
                fft.FFT_SIZE,
                m.peak_bin,
                m.peak_freq_hz,
                m.peak_magnitude,
                m.centroid_hz,
                m.rolloff_85_hz,
                m.flatness,
                m.rms,
                m.peak_amplitude,
                m.peak_dbfs,
                m.crest_factor,
                m.zero_crossing_hz,
            },
        );
    } else {
        try out.print("FFT Analysis ({d}-pt, window={s}, waveform={s}, target={d:.2} Hz @ {d} Hz)\n", .{
            fft.FFT_SIZE,
            @tagName(window),
            @tagName(waveform),
            freq,
            sample_rate,
        });
        try out.print("  Peak Bin:       {d} ({d:.2} Hz interpolated, Mag {d:.4})\n", .{ m.peak_bin, m.peak_freq_hz, m.peak_magnitude });
        try out.print("  Centroid:       {d:.2} Hz | Rolloff (85%): {d:.2} Hz | Flatness: {d:.4}\n", .{ m.centroid_hz, m.rolloff_85_hz, m.flatness });
        try out.print("  RMS:            {d:.4} | Peak: {d:.4} ({d:.2} dBFS) | Crest: {d:.3} | ZCR: {d:.1} Hz\n", .{
            m.rms,
            m.peak_amplitude,
            m.peak_dbfs,
            m.crest_factor,
            m.zero_crossing_hz,
        });
    }
}

fn runBenchCmd(io: std.Io, out: *std.Io.Writer, args: *std.process.Args.Iterator) !void {
    var total_frames: usize = 441000; // 10 seconds at 44.1 kHz
    var num_voices: usize = 4;
    var fft_iters: usize = 2000;
    var json_mode = false;

    while (args.next()) |arg| {
        if (std.mem.eql(u8, arg, "--frames")) {
            total_frames = intOption(usize, io, args, "--frames", 1024, 10_000_000_000);
        } else if (std.mem.eql(u8, arg, "--voices")) {
            num_voices = intOption(usize, io, args, "--voices", 1, poly.MAX_VOICES);
        } else if (std.mem.eql(u8, arg, "--ffts")) {
            fft_iters = intOption(usize, io, args, "--ffts", 10, 1_000_000_000);
        } else if (std.mem.eql(u8, arg, "--json")) {
            json_mode = true;
        } else fail(io, 2, "bench: unknown argument '{s}'", .{arg});
    }

    const sr: f32 = 44100.0;
    var ps = poly.PolySynth.init(sr);
    ps.loadPreset(.warm_pad);
    const chord = [_]u8{ 48, 55, 60, 64, 67, 71, 74, 79 };
    for (0..num_voices) |i| {
        ps.noteOn(chord[i], 0.85);
    }

    var buf: [1024]f32 = undefined;
    const blocks = @max(@as(usize, 1), total_frames / buf.len);
    const actual_frames = blocks * buf.len;

    const synth_t0 = std.Io.Clock.awake.now(io);
    var sink: f64 = 0.0;
    for (0..blocks) |_| {
        ps.render(&buf);
        sink += @as(f64, buf[0]) + @as(f64, buf[buf.len - 1]);
    }
    const synth_ns: f64 = @floatFromInt(@max(@as(i96, 1), synth_t0.untilNow(io, .awake).nanoseconds));
    const synth_sec = synth_ns / 1.0e9;
    const frames_per_sec = @as(f64, @floatFromInt(actual_frames)) / synth_sec;
    const realtime_x = frames_per_sec / @as(f64, sr);
    const ns_per_sample = synth_ns / @as(f64, @floatFromInt(actual_frames));

    var bins: [fft.NUM_BINS]f32 = undefined;
    const fft_t0 = std.Io.Clock.awake.now(io);
    for (0..fft_iters) |_| {
        ps.analyzer.computeSpectrum(&buf, &bins);
        sink += @as(f64, bins[10]);
    }
    const fft_ns: f64 = @floatFromInt(@max(@as(i96, 1), fft_t0.untilNow(io, .awake).nanoseconds));
    const fft_sec = fft_ns / 1.0e9;
    const ffts_per_sec = @as(f64, @floatFromInt(fft_iters)) / fft_sec;
    const us_per_fft = (fft_ns / 1.0e3) / @as(f64, @floatFromInt(fft_iters));

    if (json_mode) {
        try out.print(
            "{{\"command\":\"bench\",\"sample_rate\":44100,\"voices\":{d},\"frames\":{d},\"synth_elapsed_ms\":{d:.3},\"frames_per_sec\":{d:.1},\"ns_per_sample\":{d:.2},\"realtime_multiplier\":{d:.2},\"fft_iterations\":{d},\"fft_elapsed_ms\":{d:.3},\"ffts_per_sec\":{d:.1},\"us_per_fft\":{d:.2},\"checksum\":{d:.6}}}\n",
            .{
                num_voices,
                actual_frames,
                synth_sec * 1000.0,
                frames_per_sec,
                ns_per_sample,
                realtime_x,
                fft_iters,
                fft_sec * 1000.0,
                ffts_per_sec,
                us_per_fft,
                sink,
            },
        );
    } else {
        try out.print("Celestine DSP Benchmark (44.1 kHz, {d} poly voices + ZDF SVF + LFO + ChorusDelay)\n", .{num_voices});
        try out.print("  Synth Render: {d} frames in {d:.2} ms ({d:.0} frames/s, {d:.1} ns/sample, {d:.1}x realtime)\n", .{
            actual_frames,
            synth_sec * 1000.0,
            frames_per_sec,
            ns_per_sample,
            realtime_x,
        });
        try out.print("  1024-pt FFT:  {d} transforms in {d:.2} ms ({d:.0} FFTs/s, {d:.2} us/FFT)\n", .{
            fft_iters,
            fft_sec * 1000.0,
            ffts_per_sec,
            us_per_fft,
        });
        try out.print("  Checksum:     {d:.6}\n", .{sink});
    }
}

fn runPresetsCmd(out: *std.Io.Writer, json_mode: bool) !void {
    const all_presets = [_]synth.PresetId{
        .init_saw,
        .warm_pad,
        .acid_bass,
        .fm_bell,
        .pluck_lead,
        .ambient_chord,
    };

    if (json_mode) {
        try out.writeAll("[");
        for (all_presets, 0..) |id, i| {
            const p = synth.PatchConfig.fromPreset(id);
            if (i > 0) try out.writeAll(",");
            try out.print(
                "{{\"id\":{d},\"name\":\"{s}\",\"osc1\":\"{s}\",\"osc2\":\"{s}\",\"fm_depth\":{d:.2},\"cutoff_hz\":{d:.1},\"resonance\":{d:.2},\"lfo_target\":\"{s}\",\"delay_mix\":{d:.2}}}",
                .{
                    @backingInt(id),
                    id.name(),
                    @tagName(p.osc1_waveform),
                    @tagName(p.osc2_waveform),
                    p.fm_depth,
                    p.filter_cutoff,
                    p.filter_resonance,
                    @tagName(p.lfo_target),
                    p.delay_mix,
                },
            );
        }
        try out.writeAll("]\n");
    } else {
        try out.writeAll("Built-in Celestine Presets:\n");
        for (all_presets) |id| {
            const p = synth.PatchConfig.fromPreset(id);
            try out.print(
                "  [{d}] {s:<14} osc={s}+{s} fm={d:.2} fc={d:.0}Hz Q={d:.1} lfo={s} delay={d:.0}%\n",
                .{
                    @backingInt(id),
                    id.name(),
                    @tagName(p.osc1_waveform),
                    @tagName(p.osc2_waveform),
                    p.fm_depth,
                    p.filter_cutoff,
                    p.filter_resonance,
                    @tagName(p.lfo_target),
                    p.delay_mix * 100.0,
                },
            );
        }
    }
}

test "CLI MIDI chord parser" {
    var notes: [poly.MAX_VOICES]u8 = undefined;
    const count = try parseMidiNotesList("60, 64, 67, 72, 127", &notes);
    try std.testing.expectEqual(@as(usize, 5), count);
    try std.testing.expectEqualSlices(u8, &.{ 60, 64, 67, 72, 127 }, notes[0..count]);
    for ([_][]const u8{ "", "60,", "60,abc", "60,200", "-1", "60 64" }) |bad| {
        try std.testing.expectError(error.BadNote, parseMidiNotesList(bad, &notes));
    }
    try std.testing.expectError(error.TooManyNotes, parseMidiNotesList("1,2,3,4,5,6,7,8,9", &notes));
}

test {
    _ = @import("oscillator.zig");
    _ = @import("fmath.zig");
    _ = @import("filter.zig");
    _ = @import("envelope.zig");
    _ = @import("lfo.zig");
    _ = @import("effects.zig");
    _ = @import("fft.zig");
    _ = @import("synth.zig");
    _ = @import("poly.zig");
    _ = @import("wav.zig");
    _ = @import("wasm.zig");
}
