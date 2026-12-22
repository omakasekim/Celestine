const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Native CLI tool
    const exe = b.addExecutable(.{
        .name = "celestine",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    b.installArtifact(exe);

    // Freestanding WebAssembly artifact
    const wasm_optimize = b.option(
        std.builtin.OptimizeMode,
        "wasm-optimize",
        "Optimization mode of celestine.wasm: debug, safe, fast or small (default small)",
    ) orelse std.builtin.OptimizeMode.ReleaseSmall;
    const wasm_simd = b.option(
        bool,
        "wasm-simd",
        "Let LLVM use WebAssembly SIMD128 in celestine.wasm (default false)",
    ) orelse false;
    var wasm_query: std.Target.Query = .{
        .cpu_arch = .wasm32,
        .os_tag = .freestanding,
    };
    if (wasm_simd) wasm_query.cpu_features_add = std.Target.wasm.featureSet(&.{.simd128});
    const wasm_target = b.resolveTargetQuery(wasm_query);
    const wasm = b.addExecutable(.{
        .name = "celestine",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/wasm.zig"),
            .target = wasm_target,
            .optimize = wasm_optimize,
            // ReleaseFast would otherwise ship ~750 KB of debug info.
            .strip = wasm_optimize != std.builtin.OptimizeMode.Debug,
        }),
    });
    wasm.entry = .disabled;
    wasm.root_module.export_symbol_names = &.{
        "celestine_init",
        "celestine_note_on",
        "celestine_note_off",
        "celestine_set_param",
        "celestine_render",
        "celestine_get_spectrum",
        "celestine_get_spectrum_size",
        "celestine_get_buffer_ptr",
        "celestine_get_buffer_size",
        "celestine_poly_note_on",
        "celestine_poly_note_off",
        "celestine_all_notes_off",
        "celestine_load_preset",
        "celestine_get_active_voices",
        "celestine_get_peak_freq",
        "celestine_get_spectral_centroid",
        "celestine_get_rms",
    };
    b.installArtifact(wasm);

    // Test runner
    const unit_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const run_unit_tests = b.addRunArtifact(unit_tests);
    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_unit_tests.step);
}
