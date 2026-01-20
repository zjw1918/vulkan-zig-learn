//! Vulkan C bindings and common type definitions
const std = @import("std");

/// Vulkan C bindings with Windows platform support
pub const c = @cImport({
    @cDefine("VK_USE_PLATFORM_WIN32_KHR", "1");
    @cInclude("vulkan/vulkan.h");
    @cInclude("stb_image.h");
});

/// Application configuration constants
pub const Config = struct {
    pub const WIDTH: u32 = 800;
    pub const HEIGHT: u32 = 600;
    pub const APP_NAME = "Vulkan Texture";
    pub const ENGINE_NAME = "No Engine";
    pub const MAX_FRAMES_IN_FLIGHT: u32 = 3;
    pub const ENABLE_VALIDATION_LAYERS = @import("builtin").mode == .Debug;
};

pub const VALIDATION_LAYERS = [_][*:0]const u8{
    "VK_LAYER_KHRONOS_validation",
};

pub fn checkSuccess(result: c.VkResult) !void {
    if (result != c.VK_SUCCESS) {
        return error.VulkanError;
    }
}

/// Vertex structure for textured rendering
pub const Vertex = extern struct {
    pos: [2]f32,
    texCoord: [2]f32,

    pub fn getBindingDescription() c.VkVertexInputBindingDescription {
        return .{
            .binding = 0,
            .stride = @sizeOf(Vertex),
            .inputRate = c.VK_VERTEX_INPUT_RATE_VERTEX,
        };
    }

    pub fn getAttributeDescriptions() [2]c.VkVertexInputAttributeDescription {
        return .{
            .{
                .location = 0,
                .binding = 0,
                .format = c.VK_FORMAT_R32G32_SFLOAT,
                .offset = @offsetOf(Vertex, "pos"),
            },
            .{
                .location = 1,
                .binding = 0,
                .format = c.VK_FORMAT_R32G32_SFLOAT,
                .offset = @offsetOf(Vertex, "texCoord"),
            },
        };
    }
};

/// Full-screen quad vertices (2 triangles)
pub const QUAD_VERTICES = [_]Vertex{
    // First triangle (top-left, bottom-left, bottom-right)
    .{ .pos = .{ -1.0, -1.0 }, .texCoord = .{ 0.0, 0.0 } },
    .{ .pos = .{ -1.0, 1.0 }, .texCoord = .{ 0.0, 1.0 } },
    .{ .pos = .{ 1.0, 1.0 }, .texCoord = .{ 1.0, 1.0 } },
    // Second triangle (top-left, bottom-right, top-right)
    .{ .pos = .{ -1.0, -1.0 }, .texCoord = .{ 0.0, 0.0 } },
    .{ .pos = .{ 1.0, 1.0 }, .texCoord = .{ 1.0, 1.0 } },
    .{ .pos = .{ 1.0, -1.0 }, .texCoord = .{ 1.0, 0.0 } },
};

/// Buffer with associated memory
pub const Buffer = struct {
    buffer: c.VkBuffer,
    memory: c.VkDeviceMemory,

    pub fn destroy(self: Buffer, device: c.VkDevice) void {
        c.vkDestroyBuffer(device, self.buffer, null);
        c.vkFreeMemory(device, self.memory, null);
    }
};

/// Texture with all associated resources
pub const Texture = struct {
    image: c.VkImage,
    memory: c.VkDeviceMemory,
    view: c.VkImageView,
    sampler: c.VkSampler,
    width: u32,
    height: u32,

    pub fn destroy(self: Texture, device: c.VkDevice) void {
        c.vkDestroySampler(device, self.sampler, null);
        c.vkDestroyImageView(device, self.view, null);
        c.vkDestroyImage(device, self.image, null);
        c.vkFreeMemory(device, self.memory, null);
    }
};

/// Queue family indices
pub const QueueFamilyIndices = struct {
    graphics: ?u32 = null,
    present: ?u32 = null,

    pub fn isComplete(self: QueueFamilyIndices) bool {
        return self.graphics != null and self.present != null;
    }

    pub fn areSameFamily(self: QueueFamilyIndices) bool {
        return self.graphics.? == self.present.?;
    }
};

/// Swapchain support details
pub const SwapchainSupportDetails = struct {
    capabilities: c.VkSurfaceCapabilitiesKHR,
    format: c.VkSurfaceFormatKHR,
    extent: c.VkExtent2D,
};
