//! Vulkan Texture Display Application
//!
//! A modular Vulkan application demonstrating texture rendering.
//! The codebase is organized into the following modules:
//!
//! - vulkan_types.zig    : Common types, constants, and C bindings
//! - vulkan_memory.zig   : Buffer creation and memory management
//! - vulkan_commands.zig : Command buffer utilities for transfers
//! - vulkan_texture.zig  : Texture loading and image management
//! - vulkan_pipeline.zig : Graphics pipeline and descriptors
//! - vulkan_context.zig  : Core Vulkan initialization
//!
const std = @import("std");
const zglfw = @import("zglfw");

// Import Vulkan modules
const types = @import("vulkan_types.zig");
const memory = @import("vulkan_memory.zig");
const commands = @import("vulkan_commands.zig");
const texture = @import("vulkan_texture.zig");
const pipeline = @import("vulkan_pipeline.zig");
const context = @import("vulkan_context.zig");

const c = types.c;
const Config = types.Config;

// Embedded shaders (compiled by build.zig)
const vert_spv align(@alignOf(u32)) = @embedFile("vertex_shader").*;
const frag_spv align(@alignOf(u32)) = @embedFile("fragment_shader").*;

/// Synchronization objects for frame rendering
const SyncObjects = struct {
    image_available: c.VkSemaphore,
    render_finished: c.VkSemaphore,
    in_flight: c.VkFence,

    fn init(device: c.VkDevice) !SyncObjects {
        const sem_info = c.VkSemaphoreCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO,
            .pNext = null,
            .flags = 0,
        };
        const fence_info = c.VkFenceCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_FENCE_CREATE_INFO,
            .pNext = null,
            .flags = c.VK_FENCE_CREATE_SIGNALED_BIT,
        };

        var image_available: c.VkSemaphore = null;
        var render_finished: c.VkSemaphore = null;
        var in_flight: c.VkFence = null;

        if (c.vkCreateSemaphore(device, &sem_info, null, &image_available) != c.VK_SUCCESS) {
            return error.SemaphoreCreationFailed;
        }
        if (c.vkCreateSemaphore(device, &sem_info, null, &render_finished) != c.VK_SUCCESS) {
            c.vkDestroySemaphore(device, image_available, null);
            return error.SemaphoreCreationFailed;
        }
        if (c.vkCreateFence(device, &fence_info, null, &in_flight) != c.VK_SUCCESS) {
            c.vkDestroySemaphore(device, render_finished, null);
            c.vkDestroySemaphore(device, image_available, null);
            return error.FenceCreationFailed;
        }

        return .{
            .image_available = image_available,
            .render_finished = render_finished,
            .in_flight = in_flight,
        };
    }

    fn deinit(self: *SyncObjects, device: c.VkDevice) void {
        c.vkDestroyFence(device, self.in_flight, null);
        c.vkDestroySemaphore(device, self.render_finished, null);
        c.vkDestroySemaphore(device, self.image_available, null);
    }
};

/// Application state containing all resources
const Application = struct {
    allocator: std.mem.Allocator,
    window: *zglfw.Window,

    // Vulkan context
    vk: context.VulkanContext,

    // Resources
    tex: types.Texture,
    descriptors: pipeline.DescriptorResources,
    graphics_pipeline: pipeline.Pipeline,
    vertex_buffer: types.Buffer,
    command_buffers: []c.VkCommandBuffer,
    sync: SyncObjects,

    // Animation state
    start_time: i128,

    /// Initialize the application
    pub fn init(allocator: std.mem.Allocator) !Application {
        std.debug.print("Initializing application...\n", .{});

        // Initialize GLFW
        try zglfw.init();
        errdefer zglfw.terminate();

        if (!zglfw.isVulkanSupported()) {
            return error.VulkanNotSupported;
        }

        zglfw.windowHint(.client_api, .no_api);
        zglfw.windowHint(.resizable, false);

        const window = try zglfw.createWindow(Config.WIDTH, Config.HEIGHT, "Vulkan Texture (Modular)", null);
        errdefer window.destroy();

        // Initialize Vulkan context
        std.debug.print("Creating Vulkan context...\n", .{});
        var vk = try context.VulkanContext.init(allocator, window);
        errdefer vk.deinit();

        // Load texture
        std.debug.print("Loading texture...\n", .{});
        const tex = try texture.loadTexture(
            vk.device,
            vk.physical_device,
            vk.command_pool,
            vk.graphics_queue,
            "assets/texture.jpg",
        );

        // Create descriptors
        std.debug.print("Creating descriptors...\n", .{});
        const descriptors = try pipeline.createDescriptorResources(vk.device, tex);

        // Create pipeline
        std.debug.print("Creating pipeline...\n", .{});
        const graphics_pipeline = try pipeline.createGraphicsPipeline(
            vk.device,
            vk.render_pass,
            descriptors.layout,
            vk.swapchain_extent,
            &vert_spv,
            &frag_spv,
        );

        // Create vertex buffer
        std.debug.print("Creating vertex buffer...\n", .{});
        const vertex_buffer = try createVertexBuffer(vk.device, vk.physical_device, vk.command_pool, vk.graphics_queue);

        // Create command buffers
        std.debug.print("Creating command buffers...\n", .{});
        const command_buffers = try allocateCommandBuffers(allocator, vk.device, vk.command_pool, vk.framebuffers.len);

        // Create sync objects
        std.debug.print("Creating sync objects...\n", .{});
        const sync = try SyncObjects.init(vk.device);

        std.debug.print("Application initialized!\n", .{});

        return .{
            .allocator = allocator,
            .window = window,
            .vk = vk,
            .tex = tex,
            .descriptors = descriptors,
            .graphics_pipeline = graphics_pipeline,
            .vertex_buffer = vertex_buffer,
            .command_buffers = command_buffers,
            .sync = sync,
            .start_time = std.time.nanoTimestamp(),
        };
    }

    /// Cleanup all resources
    pub fn deinit(self: *Application) void {
        _ = c.vkDeviceWaitIdle(self.vk.device);

        self.sync.deinit(self.vk.device);
        self.allocator.free(self.command_buffers);
        self.vertex_buffer.destroy(self.vk.device);
        self.graphics_pipeline.destroy(self.vk.device);
        self.descriptors.destroy(self.vk.device);
        self.tex.destroy(self.vk.device);
        self.vk.deinit();
        self.window.destroy();
        zglfw.terminate();
    }

    /// Main render loop with FPS display
    pub fn run(self: *Application) void {
        std.debug.print("Press ESC or close the window to exit.\n", .{});

        // FPS tracking
        var frame_count: u32 = 0;
        var last_time = std.time.nanoTimestamp();
        var title_buffer: [64:0]u8 = undefined;

        while (!self.window.shouldClose()) {
            zglfw.pollEvents();
            if (self.window.getKey(.escape) == .press) {
                self.window.setShouldClose(true);
            }
            self.drawFrame();
            frame_count += 1;

            // Update FPS every 0.5 seconds
            const current_time = std.time.nanoTimestamp();
            const elapsed_ns = current_time - last_time;
            if (elapsed_ns >= 500_000_000) { // 0.5 seconds in nanoseconds
                const elapsed_sec = @as(f64, @floatFromInt(elapsed_ns)) / 1_000_000_000.0;
                const fps = @as(f64, @floatFromInt(frame_count)) / elapsed_sec;

                // Format and set window title (null-terminated)
                const title = std.fmt.bufPrintZ(&title_buffer, "Vulkan Texture | FPS: {d:.1}", .{fps}) catch "Vulkan Texture";
                self.window.setTitle(title);

                frame_count = 0;
                last_time = current_time;
            }
        }

        _ = c.vkDeviceWaitIdle(self.vk.device);
        std.debug.print("Window closed. Goodbye!\n", .{});
    }

    /// Draw a single frame
    fn drawFrame(self: *Application) void {
        // Wait for previous frame
        _ = c.vkWaitForFences(self.vk.device, 1, &self.sync.in_flight, c.VK_TRUE, std.math.maxInt(u64));
        _ = c.vkResetFences(self.vk.device, 1, &self.sync.in_flight);

        // Acquire image
        var image_index: u32 = 0;
        _ = c.vkAcquireNextImageKHR(self.vk.device, self.vk.swapchain, std.math.maxInt(u64), self.sync.image_available, null, &image_index);

        // Record command buffer
        self.recordCommandBuffer(image_index);

        // Submit
        const wait_stages = [_]c.VkPipelineStageFlags{c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT};
        const cmd = self.command_buffers[image_index];
        const submit = c.VkSubmitInfo{
            .sType = c.VK_STRUCTURE_TYPE_SUBMIT_INFO,
            .pNext = null,
            .waitSemaphoreCount = 1,
            .pWaitSemaphores = &self.sync.image_available,
            .pWaitDstStageMask = &wait_stages,
            .commandBufferCount = 1,
            .pCommandBuffers = &cmd,
            .signalSemaphoreCount = 1,
            .pSignalSemaphores = &self.sync.render_finished,
        };
        _ = c.vkQueueSubmit(self.vk.graphics_queue, 1, &submit, self.sync.in_flight);

        // Present
        const present = c.VkPresentInfoKHR{
            .sType = c.VK_STRUCTURE_TYPE_PRESENT_INFO_KHR,
            .pNext = null,
            .waitSemaphoreCount = 1,
            .pWaitSemaphores = &self.sync.render_finished,
            .swapchainCount = 1,
            .pSwapchains = &self.vk.swapchain,
            .pImageIndices = &image_index,
            .pResults = null,
        };
        _ = c.vkQueuePresentKHR(self.vk.present_queue, &present);
    }

    /// Record commands for rendering a frame
    fn recordCommandBuffer(self: *Application, image_index: u32) void {
        const cmd = self.command_buffers[image_index];
        _ = c.vkResetCommandBuffer(cmd, 0);

        const begin_info = c.VkCommandBufferBeginInfo{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
            .pNext = null,
            .flags = 0,
            .pInheritanceInfo = null,
        };
        _ = c.vkBeginCommandBuffer(cmd, &begin_info);

        const clear_color = c.VkClearValue{
            .color = .{ .float32 = .{ 0.0, 0.0, 0.0, 1.0 } },
        };
        const rp_begin = c.VkRenderPassBeginInfo{
            .sType = c.VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO,
            .pNext = null,
            .renderPass = self.vk.render_pass,
            .framebuffer = self.vk.framebuffers[image_index],
            .renderArea = .{
                .offset = .{ .x = 0, .y = 0 },
                .extent = self.vk.swapchain_extent,
            },
            .clearValueCount = 1,
            .pClearValues = &clear_color,
        };

        c.vkCmdBeginRenderPass(cmd, &rp_begin, c.VK_SUBPASS_CONTENTS_INLINE);
        c.vkCmdBindPipeline(cmd, c.VK_PIPELINE_BIND_POINT_GRAPHICS, self.graphics_pipeline.pipeline);
        c.vkCmdBindDescriptorSets(cmd, c.VK_PIPELINE_BIND_POINT_GRAPHICS, self.graphics_pipeline.layout, 0, 1, &self.descriptors.set, 0, null);

        // Calculate time in seconds since start
        const current_time = std.time.nanoTimestamp();
        const elapsed_ns = current_time - self.start_time;
        const time: f32 = @as(f32, @floatFromInt(elapsed_ns)) / 1_000_000_000.0;

        // Calculate aspect ratios
        const texture_aspect: f32 = @as(f32, @floatFromInt(self.tex.width)) / @as(f32, @floatFromInt(self.tex.height));
        const window_aspect: f32 = @as(f32, @floatFromInt(self.vk.swapchain_extent.width)) / @as(f32, @floatFromInt(self.vk.swapchain_extent.height));

        // Push constants: time, texture aspect ratio, window aspect ratio
        const push_constants = [3]f32{ time, texture_aspect, window_aspect };
        c.vkCmdPushConstants(
            cmd,
            self.graphics_pipeline.layout,
            c.VK_SHADER_STAGE_VERTEX_BIT,
            0,
            @sizeOf(@TypeOf(push_constants)),
            &push_constants,
        );

        const vb = [_]c.VkBuffer{self.vertex_buffer.buffer};
        const offsets = [_]c.VkDeviceSize{0};
        c.vkCmdBindVertexBuffers(cmd, 0, 1, &vb, &offsets);
        c.vkCmdDraw(cmd, types.QUAD_VERTICES.len, 1, 0, 0);

        c.vkCmdEndRenderPass(cmd);
        _ = c.vkEndCommandBuffer(cmd);
    }
};

// ============================================================
// Helper functions
// ============================================================

fn createVertexBuffer(
    device: c.VkDevice,
    physical_device: c.VkPhysicalDevice,
    command_pool: c.VkCommandPool,
    graphics_queue: c.VkQueue,
) !types.Buffer {
    const vertices = &types.QUAD_VERTICES;
    const size: c.VkDeviceSize = @sizeOf(@TypeOf(vertices.*));

    // Create staging buffer
    const staging = try memory.createBuffer(
        device,
        physical_device,
        size,
        c.VK_BUFFER_USAGE_TRANSFER_SRC_BIT,
        c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
    );
    defer staging.destroy(device);

    // Copy data to staging
    {
        var data: ?*anyopaque = null;
        _ = c.vkMapMemory(device, staging.memory, 0, size, 0, &data);
        @memcpy(@as([*]u8, @ptrCast(data))[0..size], std.mem.asBytes(vertices));
        c.vkUnmapMemory(device, staging.memory);
    }

    // Create device-local buffer
    const vertex_buffer = try memory.createDeviceLocalBuffer(
        device,
        physical_device,
        size,
        c.VK_BUFFER_USAGE_VERTEX_BUFFER_BIT,
    );

    // Copy to device memory
    {
        var ctx = commands.CommandContext.begin(device, command_pool, graphics_queue);
        ctx.copyBuffer(staging.buffer, vertex_buffer.buffer, size);
        ctx.submitAndWait();
    }

    return vertex_buffer;
}

pub fn allocateCommandBuffers(
    allocator: std.mem.Allocator,
    device: c.VkDevice,
    command_pool: c.VkCommandPool,
    count: usize,
) ![]c.VkCommandBuffer {
    const buffers = try allocator.alloc(c.VkCommandBuffer, count);

    const alloc_info = c.VkCommandBufferAllocateInfo{
        .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
        .pNext = null,
        .commandPool = command_pool,
        .level = c.VK_COMMAND_BUFFER_LEVEL_PRIMARY,
        .commandBufferCount = @intCast(count),
    };

    if (c.vkAllocateCommandBuffers(device, &alloc_info, buffers.ptr) != c.VK_SUCCESS) {
        allocator.free(buffers);
        return error.CommandBufferAllocationFailed;
    }

    return buffers;
}

// ============================================================
// Entry point
// ============================================================

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    var app = try Application.init(allocator);
    defer app.deinit();

    app.run();
}
