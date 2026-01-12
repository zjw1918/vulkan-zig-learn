//! Texture loading and Vulkan image management
const std = @import("std");
const types = @import("vulkan_types.zig");
const memory = @import("vulkan_memory.zig");
const commands = @import("vulkan_commands.zig");
const c = types.c;

/// Load a texture from file and create Vulkan resources
pub fn loadTexture(
    device: c.VkDevice,
    physical_device: c.VkPhysicalDevice,
    command_pool: c.VkCommandPool,
    graphics_queue: c.VkQueue,
    path: [*:0]const u8,
) !types.Texture {
    // Load image using stb_image
    var tex_width: c_int = 0;
    var tex_height: c_int = 0;
    var tex_channels: c_int = 0;
    const pixels = c.stbi_load(path, &tex_width, &tex_height, &tex_channels, c.STBI_rgb_alpha);
    if (pixels == null) {
        return error.TextureLoadFailed;
    }
    defer c.stbi_image_free(pixels);

    const width: u32 = @intCast(tex_width);
    const height: u32 = @intCast(tex_height);
    const image_size: c.VkDeviceSize = @intCast(width * height * 4);

    std.debug.print("  Texture loaded: {d}x{d}\n", .{ width, height });

    // Create staging buffer and copy pixel data
    const staging = try memory.createBuffer(
        device,
        physical_device,
        image_size,
        c.VK_BUFFER_USAGE_TRANSFER_SRC_BIT,
        c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
    );
    defer staging.destroy(device);

    {
        var data: ?*anyopaque = null;
        _ = c.vkMapMemory(device, staging.memory, 0, image_size, 0, &data);
        @memcpy(@as([*]u8, @ptrCast(data))[0..@intCast(image_size)], pixels[0..@intCast(image_size)]);
        c.vkUnmapMemory(device, staging.memory);
    }

    // Create texture image
    const image = try createImage(device, physical_device, width, height);

    // Transfer data with batched commands
    {
        var ctx = commands.CommandContext.begin(device, command_pool, graphics_queue);
        ctx.transitionImageLayout(image.image, c.VK_IMAGE_LAYOUT_UNDEFINED, c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
        ctx.copyBufferToImage(staging.buffer, image.image, width, height);
        ctx.transitionImageLayout(image.image, c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, c.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL);
        ctx.submitAndWait();
    }

    // Create image view
    const view = try createImageView(device, image.image);

    // Create sampler
    const sampler = try createSampler(device);

    return .{
        .image = image.image,
        .memory = image.memory,
        .view = view,
        .sampler = sampler,
        .width = width,
        .height = height,
    };
}

/// Create a Vulkan image for texture storage
fn createImage(device: c.VkDevice, physical_device: c.VkPhysicalDevice, width: u32, height: u32) !struct { image: c.VkImage, memory: c.VkDeviceMemory } {
    const image_info = c.VkImageCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
        .pNext = null,
        .flags = 0,
        .imageType = c.VK_IMAGE_TYPE_2D,
        .format = c.VK_FORMAT_R8G8B8A8_SRGB,
        .extent = .{ .width = width, .height = height, .depth = 1 },
        .mipLevels = 1,
        .arrayLayers = 1,
        .samples = c.VK_SAMPLE_COUNT_1_BIT,
        .tiling = c.VK_IMAGE_TILING_OPTIMAL,
        .usage = c.VK_IMAGE_USAGE_TRANSFER_DST_BIT | c.VK_IMAGE_USAGE_SAMPLED_BIT,
        .sharingMode = c.VK_SHARING_MODE_EXCLUSIVE,
        .queueFamilyIndexCount = 0,
        .pQueueFamilyIndices = null,
        .initialLayout = c.VK_IMAGE_LAYOUT_UNDEFINED,
    };

    var image: c.VkImage = null;
    if (c.vkCreateImage(device, &image_info, null, &image) != c.VK_SUCCESS) {
        return error.ImageCreationFailed;
    }

    // Allocate memory
    var mem_reqs: c.VkMemoryRequirements = undefined;
    c.vkGetImageMemoryRequirements(device, image, &mem_reqs);

    const mem_type = memory.findMemoryType(physical_device, mem_reqs.memoryTypeBits, c.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT) orelse {
        c.vkDestroyImage(device, image, null);
        return error.NoSuitableMemoryType;
    };

    const alloc_info = c.VkMemoryAllocateInfo{
        .sType = c.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
        .pNext = null,
        .allocationSize = mem_reqs.size,
        .memoryTypeIndex = mem_type,
    };

    var image_memory: c.VkDeviceMemory = null;
    if (c.vkAllocateMemory(device, &alloc_info, null, &image_memory) != c.VK_SUCCESS) {
        c.vkDestroyImage(device, image, null);
        return error.MemoryAllocationFailed;
    }

    _ = c.vkBindImageMemory(device, image, image_memory, 0);

    return .{ .image = image, .memory = image_memory };
}

/// Create an image view for shader access
fn createImageView(device: c.VkDevice, image: c.VkImage) !c.VkImageView {
    const view_info = c.VkImageViewCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
        .pNext = null,
        .flags = 0,
        .image = image,
        .viewType = c.VK_IMAGE_VIEW_TYPE_2D,
        .format = c.VK_FORMAT_R8G8B8A8_SRGB,
        .components = .{
            .r = c.VK_COMPONENT_SWIZZLE_IDENTITY,
            .g = c.VK_COMPONENT_SWIZZLE_IDENTITY,
            .b = c.VK_COMPONENT_SWIZZLE_IDENTITY,
            .a = c.VK_COMPONENT_SWIZZLE_IDENTITY,
        },
        .subresourceRange = .{
            .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT,
            .baseMipLevel = 0,
            .levelCount = 1,
            .baseArrayLayer = 0,
            .layerCount = 1,
        },
    };

    var view: c.VkImageView = null;
    if (c.vkCreateImageView(device, &view_info, null, &view) != c.VK_SUCCESS) {
        return error.ImageViewCreationFailed;
    }
    return view;
}

/// Create a texture sampler with linear filtering
fn createSampler(device: c.VkDevice) !c.VkSampler {
    const sampler_info = c.VkSamplerCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO,
        .pNext = null,
        .flags = 0,
        .magFilter = c.VK_FILTER_LINEAR,
        .minFilter = c.VK_FILTER_LINEAR,
        .mipmapMode = c.VK_SAMPLER_MIPMAP_MODE_LINEAR,
        .addressModeU = c.VK_SAMPLER_ADDRESS_MODE_REPEAT,
        .addressModeV = c.VK_SAMPLER_ADDRESS_MODE_REPEAT,
        .addressModeW = c.VK_SAMPLER_ADDRESS_MODE_REPEAT,
        .mipLodBias = 0,
        .anisotropyEnable = c.VK_FALSE,
        .maxAnisotropy = 1,
        .compareEnable = c.VK_FALSE,
        .compareOp = c.VK_COMPARE_OP_ALWAYS,
        .minLod = 0,
        .maxLod = 0,
        .borderColor = c.VK_BORDER_COLOR_INT_OPAQUE_BLACK,
        .unnormalizedCoordinates = c.VK_FALSE,
    };

    var sampler: c.VkSampler = null;
    if (c.vkCreateSampler(device, &sampler_info, null, &sampler) != c.VK_SUCCESS) {
        return error.SamplerCreationFailed;
    }
    return sampler;
}
