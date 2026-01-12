//! Vulkan memory management and buffer operations
const std = @import("std");
const types = @import("vulkan_types.zig");
const c = types.c;

/// Find a suitable memory type index for the given requirements
pub fn findMemoryType(physical_device: c.VkPhysicalDevice, type_filter: u32, properties: c.VkMemoryPropertyFlags) ?u32 {
    var mem_props: c.VkPhysicalDeviceMemoryProperties = undefined;
    c.vkGetPhysicalDeviceMemoryProperties(physical_device, &mem_props);

    for (0..mem_props.memoryTypeCount) |i| {
        if ((type_filter & (@as(u32, 1) << @intCast(i))) != 0 and
            (mem_props.memoryTypes[i].propertyFlags & properties) == properties)
        {
            return @intCast(i);
        }
    }
    return null;
}

/// Create a buffer with specified usage and memory properties
pub fn createBuffer(
    device: c.VkDevice,
    physical_device: c.VkPhysicalDevice,
    size: c.VkDeviceSize,
    usage: c.VkBufferUsageFlags,
    properties: c.VkMemoryPropertyFlags,
) !types.Buffer {
    const buffer_info = c.VkBufferCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,
        .pNext = null,
        .flags = 0,
        .size = size,
        .usage = usage,
        .sharingMode = c.VK_SHARING_MODE_EXCLUSIVE,
        .queueFamilyIndexCount = 0,
        .pQueueFamilyIndices = null,
    };

    var buffer: c.VkBuffer = null;
    if (c.vkCreateBuffer(device, &buffer_info, null, &buffer) != c.VK_SUCCESS) {
        return error.BufferCreationFailed;
    }

    var mem_reqs: c.VkMemoryRequirements = undefined;
    c.vkGetBufferMemoryRequirements(device, buffer, &mem_reqs);

    const mem_type_index = findMemoryType(physical_device, mem_reqs.memoryTypeBits, properties) orelse {
        c.vkDestroyBuffer(device, buffer, null);
        return error.NoSuitableMemoryType;
    };

    const alloc_info = c.VkMemoryAllocateInfo{
        .sType = c.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
        .pNext = null,
        .allocationSize = mem_reqs.size,
        .memoryTypeIndex = mem_type_index,
    };

    var memory: c.VkDeviceMemory = null;
    if (c.vkAllocateMemory(device, &alloc_info, null, &memory) != c.VK_SUCCESS) {
        c.vkDestroyBuffer(device, buffer, null);
        return error.MemoryAllocationFailed;
    }

    _ = c.vkBindBufferMemory(device, buffer, memory, 0);

    return .{ .buffer = buffer, .memory = memory };
}

/// Create a staging buffer and upload data to it
pub fn createStagingBuffer(
    device: c.VkDevice,
    physical_device: c.VkPhysicalDevice,
    data: []const u8,
) !types.Buffer {
    const size: c.VkDeviceSize = @intCast(data.len);
    const staging = try createBuffer(
        device,
        physical_device,
        size,
        c.VK_BUFFER_USAGE_TRANSFER_SRC_BIT,
        c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
    );

    // Map and copy data
    var mapped: ?*anyopaque = null;
    _ = c.vkMapMemory(device, staging.memory, 0, size, 0, &mapped);
    @memcpy(@as([*]u8, @ptrCast(mapped))[0..data.len], data);
    c.vkUnmapMemory(device, staging.memory);

    return staging;
}

/// Create a device-local buffer (requires staging transfer)
pub fn createDeviceLocalBuffer(
    device: c.VkDevice,
    physical_device: c.VkPhysicalDevice,
    size: c.VkDeviceSize,
    usage: c.VkBufferUsageFlags,
) !types.Buffer {
    return createBuffer(
        device,
        physical_device,
        size,
        usage | c.VK_BUFFER_USAGE_TRANSFER_DST_BIT,
        c.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT,
    );
}
