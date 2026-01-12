//! Vulkan command buffer utilities for transfer operations
const std = @import("std");
const types = @import("vulkan_types.zig");
const c = types.c;

/// Command context for recording transfer operations
pub const CommandContext = struct {
    device: c.VkDevice,
    command_pool: c.VkCommandPool,
    graphics_queue: c.VkQueue,
    cmd: c.VkCommandBuffer,

    /// Begin a single-use command buffer for transfer operations
    pub fn begin(device: c.VkDevice, command_pool: c.VkCommandPool, graphics_queue: c.VkQueue) CommandContext {
        const alloc_info = c.VkCommandBufferAllocateInfo{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
            .pNext = null,
            .commandPool = command_pool,
            .level = c.VK_COMMAND_BUFFER_LEVEL_PRIMARY,
            .commandBufferCount = 1,
        };

        var cmd: c.VkCommandBuffer = null;
        _ = c.vkAllocateCommandBuffers(device, &alloc_info, &cmd);

        const begin_info = c.VkCommandBufferBeginInfo{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
            .pNext = null,
            .flags = c.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT,
            .pInheritanceInfo = null,
        };
        _ = c.vkBeginCommandBuffer(cmd, &begin_info);

        return .{
            .device = device,
            .command_pool = command_pool,
            .graphics_queue = graphics_queue,
            .cmd = cmd,
        };
    }

    /// End recording, submit with fence-based wait, and cleanup
    pub fn submitAndWait(self: *CommandContext) void {
        _ = c.vkEndCommandBuffer(self.cmd);

        // Create fence for efficient waiting
        const fence_info = c.VkFenceCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_FENCE_CREATE_INFO,
            .pNext = null,
            .flags = 0,
        };
        var fence: c.VkFence = null;
        _ = c.vkCreateFence(self.device, &fence_info, null, &fence);

        const submit = c.VkSubmitInfo{
            .sType = c.VK_STRUCTURE_TYPE_SUBMIT_INFO,
            .pNext = null,
            .waitSemaphoreCount = 0,
            .pWaitSemaphores = null,
            .pWaitDstStageMask = null,
            .commandBufferCount = 1,
            .pCommandBuffers = &self.cmd,
            .signalSemaphoreCount = 0,
            .pSignalSemaphores = null,
        };

        _ = c.vkQueueSubmit(self.graphics_queue, 1, &submit, fence);
        _ = c.vkWaitForFences(self.device, 1, &fence, c.VK_TRUE, std.math.maxInt(u64));

        c.vkDestroyFence(self.device, fence, null);
        c.vkFreeCommandBuffers(self.device, self.command_pool, 1, &self.cmd);
    }

    /// Record an image layout transition barrier
    pub fn transitionImageLayout(self: *CommandContext, image: c.VkImage, old_layout: c.VkImageLayout, new_layout: c.VkImageLayout) void {
        var src_stage: c.VkPipelineStageFlags = undefined;
        var dst_stage: c.VkPipelineStageFlags = undefined;
        var src_access: c.VkAccessFlags = 0;
        var dst_access: c.VkAccessFlags = 0;

        if (old_layout == c.VK_IMAGE_LAYOUT_UNDEFINED and new_layout == c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL) {
            src_access = 0;
            dst_access = c.VK_ACCESS_TRANSFER_WRITE_BIT;
            src_stage = c.VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT;
            dst_stage = c.VK_PIPELINE_STAGE_TRANSFER_BIT;
        } else if (old_layout == c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL and new_layout == c.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL) {
            src_access = c.VK_ACCESS_TRANSFER_WRITE_BIT;
            dst_access = c.VK_ACCESS_SHADER_READ_BIT;
            src_stage = c.VK_PIPELINE_STAGE_TRANSFER_BIT;
            dst_stage = c.VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT;
        }

        const barrier = c.VkImageMemoryBarrier{
            .sType = c.VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
            .pNext = null,
            .srcAccessMask = src_access,
            .dstAccessMask = dst_access,
            .oldLayout = old_layout,
            .newLayout = new_layout,
            .srcQueueFamilyIndex = c.VK_QUEUE_FAMILY_IGNORED,
            .dstQueueFamilyIndex = c.VK_QUEUE_FAMILY_IGNORED,
            .image = image,
            .subresourceRange = .{
                .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT,
                .baseMipLevel = 0,
                .levelCount = 1,
                .baseArrayLayer = 0,
                .layerCount = 1,
            },
        };

        c.vkCmdPipelineBarrier(self.cmd, src_stage, dst_stage, 0, 0, null, 0, null, 1, &barrier);
    }

    /// Record a buffer to image copy
    pub fn copyBufferToImage(self: *CommandContext, buffer: c.VkBuffer, image: c.VkImage, width: u32, height: u32) void {
        const region = c.VkBufferImageCopy{
            .bufferOffset = 0,
            .bufferRowLength = 0,
            .bufferImageHeight = 0,
            .imageSubresource = .{
                .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT,
                .mipLevel = 0,
                .baseArrayLayer = 0,
                .layerCount = 1,
            },
            .imageOffset = .{ .x = 0, .y = 0, .z = 0 },
            .imageExtent = .{ .width = width, .height = height, .depth = 1 },
        };

        c.vkCmdCopyBufferToImage(self.cmd, buffer, image, c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &region);
    }

    /// Record a buffer to buffer copy
    pub fn copyBuffer(self: *CommandContext, src: c.VkBuffer, dst: c.VkBuffer, size: c.VkDeviceSize) void {
        const copy_region = c.VkBufferCopy{
            .srcOffset = 0,
            .dstOffset = 0,
            .size = size,
        };
        c.vkCmdCopyBuffer(self.cmd, src, dst, 1, &copy_region);
    }
};
