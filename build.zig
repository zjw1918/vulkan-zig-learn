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

    // Construct paths
    const glslc_path = std.fs.path.join(b.allocator, &.{ vulkan_sdk, "Bin", "glslc.exe" }) catch @panic("OOM");
    const include_path = std.fs.path.join(b.allocator, &.{ vulkan_sdk, "Include" }) catch @panic("OOM");
    const lib_path = std.fs.path.join(b.allocator, &.{ vulkan_sdk, "Lib" }) catch @panic("OOM");

    // Get zglfw dependency
    const zglfw = b.dependency("zglfw", .{
        .target = target,
        .optimize = optimize,
    });

    // Compile shaders to SPIR-V using glslc from Vulkan SDK
    const vert_cmd = b.addSystemCommand(&.{glslc_path});
    vert_cmd.addFileArg(b.path("shaders/triangle.vert"));
    vert_cmd.addArg("-o");
    const vert_spv = vert_cmd.addOutputFileArg("triangle.vert.spv");

    const frag_cmd = b.addSystemCommand(&.{glslc_path});
    frag_cmd.addFileArg(b.path("shaders/triangle.frag"));
    frag_cmd.addArg("-o");
    const frag_spv = frag_cmd.addOutputFileArg("triangle.frag.spv");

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

    // Embed compiled shaders
    exe.root_module.addAnonymousImport("vertex_shader", .{ .root_source_file = vert_spv });
    exe.root_module.addAnonymousImport("fragment_shader", .{ .root_source_file = frag_spv });

    // Link the glfw library
    exe.linkLibrary(zglfw.artifact("glfw"));

    // Link Vulkan loader
    exe.addLibraryPath(.{ .cwd_relative = lib_path });
    exe.linkSystemLibrary("vulkan-1");

    // Link Windows libraries
    exe.linkSystemLibrary("gdi32");
    exe.linkSystemLibrary("user32");

    // Install the executable
    b.installArtifact(exe);

    // Create run step
    const run_step = b.step("run", "Run the app");
    const run_cmd = b.addRunArtifact(exe);
    run_step.dependOn(&run_cmd.step);
    run_cmd.step.dependOn(b.getInstallStep());

    if (b.args) |args| {
        run_cmd.addArgs(args);
    }
}
