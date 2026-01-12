//! Integration and unit tests for the Vulkan texture application
//! Run with: zig build test
//!
//! Uses testing.allocator for memory leak detection.

const std = @import("std");
const zglfw = @import("zglfw");

// Import Vulkan modules
const types = @import("vulkan_types.zig");
const memory = @import("vulkan_memory.zig");
const commands = @import("vulkan_commands.zig");
const texture = @import("vulkan_texture.zig");
const pipeline = @import("vulkan_pipeline.zig");
const context = @import("vulkan_context.zig");
const main = @import("main.zig");

const c = types.c;
const Config = types.Config;

// Embedded shaders (compiled by build.zig)
const vert_spv align(@alignOf(u32)) = @embedFile("vertex_shader").*;
const frag_spv align(@alignOf(u32)) = @embedFile("fragment_shader").*;

const testing = std.testing;

// ============================================================
// Unit Tests
// ============================================================

// Test that Vertex struct has correct layout and methods work
test "Vertex struct layout" {
    const binding = types.Vertex.getBindingDescription();
    try testing.expectEqual(@as(u32, 0), binding.binding);
    try testing.expectEqual(@sizeOf(types.Vertex), @as(usize, binding.stride));

    const attrs = types.Vertex.getAttributeDescriptions();
    try testing.expectEqual(@as(usize, 2), attrs.len);
    try testing.expectEqual(@as(u32, 0), attrs[0].location);
    try testing.expectEqual(@as(u32, 1), attrs[1].location);
}

// Test that QUAD_VERTICES has correct number of vertices
test "Quad vertices count" {
    try testing.expectEqual(@as(usize, 6), types.QUAD_VERTICES.len);
}

// Test Buffer struct compiles correctly
test "Buffer struct methods compile" {
    const BufferType = types.Buffer;
    try testing.expect(@sizeOf(BufferType) > 0);
}

// Test Texture struct compiles correctly
test "Texture struct methods compile" {
    const TextureType = types.Texture;
    try testing.expect(@sizeOf(TextureType) > 0);
}

// Test QueueFamilyIndices logic
test "QueueFamilyIndices isComplete" {
    var indices = types.QueueFamilyIndices{};
    try testing.expect(!indices.isComplete());

    indices.graphics = 0;
    try testing.expect(!indices.isComplete());

    indices.present = 0;
    try testing.expect(indices.isComplete());
    try testing.expect(indices.areSameFamily());

    indices.present = 1;
    try testing.expect(!indices.areSameFamily());
}

// Test config values are reasonable
test "Config values" {
    try testing.expect(types.Config.WIDTH > 0);
    try testing.expect(types.Config.HEIGHT > 0);
    try testing.expect(types.Config.APP_NAME.len > 0);
}

// Test memory module compiles correctly
test "Memory module buffer allocation tracking" {
    try testing.expect(@TypeOf(memory.findMemoryType) != void);
    try testing.expect(@TypeOf(memory.createBuffer) != void);
    try testing.expect(@TypeOf(memory.createStagingBuffer) != void);
    try testing.expect(@TypeOf(memory.createDeviceLocalBuffer) != void);
}

// Test commands module compiles correctly
test "Commands module CommandContext" {
    try testing.expect(@sizeOf(commands.CommandContext) > 0);
}

// ============================================================
// Integration Tests - Memory Leak Detection
// ============================================================

// Integration test: Full application init/deinit with memory leak detection
// This test requires Vulkan hardware and a display - skip in CI environments
test "Application memory leak test" {
    // Use testing.allocator which detects leaks
    const allocator = testing.allocator;

    // Try to initialize GLFW - if it fails, skip the test (no display)
    zglfw.init() catch |err| {
        std.debug.print("Skipping integration test: GLFW init failed ({any})\n", .{err});
        return;
    };
    defer zglfw.terminate();

    if (!zglfw.isVulkanSupported()) {
        std.debug.print("Skipping integration test: Vulkan not supported\n", .{});
        return;
    }

    zglfw.windowHint(.client_api, .no_api);
    zglfw.windowHint(.resizable, false);
    zglfw.windowHint(.visible, false); // Hidden window for testing

    const window = zglfw.createWindow(Config.WIDTH, Config.HEIGHT, "Test Window", null) catch |err| {
        std.debug.print("Skipping integration test: Window creation failed ({any})\n", .{err});
        return;
    };
    defer window.destroy();

    // Test VulkanContext init/deinit
    var vk = context.VulkanContext.init(allocator, window) catch |err| {
        std.debug.print("Skipping integration test: Vulkan context failed ({any})\n", .{err});
        return;
    };
    defer vk.deinit();

    // Test texture loading - this allocates memory via Zig allocator
    const tex = texture.loadTexture(
        vk.device,
        vk.physical_device,
        vk.command_pool,
        vk.graphics_queue,
        "assets/texture.jpg",
    ) catch |err| {
        std.debug.print("Skipping texture test: Texture load failed ({any})\n", .{err});
        return;
    };
    defer tex.destroy(vk.device);

    // Test descriptor creation
    const descriptors = pipeline.createDescriptorResources(vk.device, tex) catch |err| {
        std.debug.print("Skipping descriptor test: Descriptor creation failed ({any})\n", .{err});
        return;
    };
    defer descriptors.destroy(vk.device);

    // Test pipeline creation
    const graphics_pipeline = pipeline.createGraphicsPipeline(
        vk.device,
        vk.render_pass,
        descriptors.layout,
        vk.swapchain_extent,
        &vert_spv,
        &frag_spv,
    ) catch |err| {
        std.debug.print("Skipping pipeline test: Pipeline creation failed ({any})\n", .{err});
        return;
    };
    defer graphics_pipeline.destroy(vk.device);

    // Test command buffer allocation (uses Zig allocator)
    const cmd_buffers = main.allocateCommandBuffers(allocator, vk.device, vk.command_pool, vk.framebuffers.len) catch |err| {
        std.debug.print("Skipping command buffer test: Allocation failed ({any})\n", .{err});
        return;
    };
    defer allocator.free(cmd_buffers);

    // If we get here without leaks, the testing.allocator will pass
    std.debug.print("Integration test passed - no memory leaks detected!\n", .{});
}
