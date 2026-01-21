const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Auto-detect Vulkan SDK from environment variable
    const vulkan_sdk = std.process.getEnvVarOwned(b.allocator, "VULKAN_SDK") catch |err| {
        std.log.err("VULKAN_SDK environment variable not set. Please install the Vulkan SDK.", .{});
        std.log.err("Error: {}", .{err});
        return;
    };
    defer b.allocator.free(vulkan_sdk);

    // Construct paths - macOS uses different directory structure than Windows
    const is_windows = target.result.os.tag == .windows;
    const glslc_name = if (is_windows) "glslc.exe" else "glslc";
    const bin_dir = if (is_windows) "Bin" else "macOS/bin";
    const include_dir = if (is_windows) "Include" else "macOS/include";
    const lib_dir = if (is_windows) "Lib" else "macOS/lib";

    const glslc_path = std.fs.path.join(b.allocator, &.{ vulkan_sdk, bin_dir, glslc_name }) catch @panic("OOM");
    const include_path = std.fs.path.join(b.allocator, &.{ vulkan_sdk, include_dir }) catch @panic("OOM");
    const lib_path = std.fs.path.join(b.allocator, &.{ vulkan_sdk, lib_dir }) catch @panic("OOM");

    // Get zglfw dependency
    const zglfw = b.dependency("zglfw", .{
        .target = target,
        .optimize = optimize,
    });

    // Compile shaders to SPIR-V using glslc from Vulkan SDK
    const vert_cmd = b.addSystemCommand(&.{glslc_path});
    vert_cmd.addFileArg(b.path("shaders/texture.vert"));
    vert_cmd.addArg("-o");
    const vert_spv = vert_cmd.addOutputFileArg("texture.vert.spv");

    const frag_cmd = b.addSystemCommand(&.{glslc_path});
    frag_cmd.addFileArg(b.path("shaders/texture.frag"));
    frag_cmd.addArg("-o");
    const frag_spv = frag_cmd.addOutputFileArg("texture.frag.spv");

    // Create the executable
    const exe = b.addExecutable(.{
        .name = "learn01",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "zglfw", .module = zglfw.module("root") },
            },
        }),
    });

    // Add Vulkan SDK include path for @cImport
    exe.addIncludePath(.{ .cwd_relative = include_path });

    // Add stb_image include path and compile stb_image.c
    exe.addIncludePath(b.path("src"));
    exe.addCSourceFile(.{
        .file = b.path("src/stb_image.c"),
        .flags = &.{"-std=c99"},
    });
    exe.linkLibC();

    // Embed compiled shaders
    exe.root_module.addAnonymousImport("vertex_shader", .{ .root_source_file = vert_spv });
    exe.root_module.addAnonymousImport("fragment_shader", .{ .root_source_file = frag_spv });

    // Link the glfw library
    exe.linkLibrary(zglfw.artifact("glfw"));

    // Link Vulkan loader
    exe.addLibraryPath(.{ .cwd_relative = lib_path });
    const vulkan_lib = if (is_windows) "vulkan-1" else "vulkan";
    exe.linkSystemLibrary(vulkan_lib);

    // Link System libraries
    if (target.result.os.tag == .windows) {
        exe.linkSystemLibrary("gdi32");
        exe.linkSystemLibrary("user32");
    }

    // Install the executable
    b.installArtifact(exe);

    // Install assets directory
    b.installDirectory(.{
        .source_dir = b.path("assets"),
        .install_dir = .bin,
        .install_subdir = "assets",
    });

    // Create run step
    const run_step = b.step("run", "Run the app");
    const run_cmd = b.addRunArtifact(exe);
    run_step.dependOn(&run_cmd.step);
    run_cmd.step.dependOn(b.getInstallStep());

    if (b.args) |args| {
        run_cmd.addArgs(args);
    }

    // Create test step
    const test_step = b.step("test", "Run unit tests with memory leak detection");

    // Create test executable with same configuration as main
    const unit_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main_test.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "zglfw", .module = zglfw.module("root") },
            },
        }),
    });

    // Same configuration as exe
    unit_tests.addIncludePath(.{ .cwd_relative = include_path });
    unit_tests.addIncludePath(b.path("src"));
    unit_tests.addCSourceFile(.{
        .file = b.path("src/stb_image.c"),
        .flags = &.{"-std=c99"},
    });
    unit_tests.linkLibC();

    unit_tests.root_module.addAnonymousImport("vertex_shader", .{ .root_source_file = vert_spv });
    unit_tests.root_module.addAnonymousImport("fragment_shader", .{ .root_source_file = frag_spv });

    unit_tests.linkLibrary(zglfw.artifact("glfw"));
    unit_tests.addLibraryPath(.{ .cwd_relative = lib_path });
    unit_tests.linkSystemLibrary(vulkan_lib);

    if (target.result.os.tag == .windows) {
        unit_tests.linkSystemLibrary("gdi32");
        unit_tests.linkSystemLibrary("user32");
    }

    const run_unit_tests = b.addRunArtifact(unit_tests);
    run_unit_tests.setCwd(b.path(".")); // Run tests from project root for asset access
    test_step.dependOn(&run_unit_tests.step);
}
