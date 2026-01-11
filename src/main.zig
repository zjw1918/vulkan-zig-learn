const std = @import("std");
const zglfw = @import("zglfw");

// Vulkan C bindings
const c = @cImport({
    @cDefine("VK_USE_PLATFORM_WIN32_KHR", "1");
    @cInclude("vulkan/vulkan.h");
});

const WIDTH: u32 = 800;
const HEIGHT: u32 = 600;

// Embedded shaders (compiled by build.zig)
const vert_spv align(@alignOf(u32)) = @embedFile("vertex_shader").*;
const frag_spv align(@alignOf(u32)) = @embedFile("fragment_shader").*;

const Vertex = extern struct {
    pos: [2]f32,
    color: [3]f32,
};

const vertices = [_]Vertex{
    .{ .pos = .{ 0.0, -0.5 }, .color = .{ 1.0, 0.0, 0.0 } }, // Red - top
    .{ .pos = .{ 0.5, 0.5 }, .color = .{ 0.0, 1.0, 0.0 } }, // Green - bottom right
    .{ .pos = .{ -0.5, 0.5 }, .color = .{ 0.0, 0.0, 1.0 } }, // Blue - bottom left
};

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Initialize GLFW
    try zglfw.init();
    defer zglfw.terminate();

    if (!zglfw.isVulkanSupported()) {
        std.log.err("Vulkan not supported!", .{});
        return error.VulkanNotSupported;
    }

    zglfw.windowHint(.client_api, .no_api);
    zglfw.windowHint(.resizable, false);

    const window = try zglfw.createWindow(WIDTH, HEIGHT, "Vulkan Triangle", null);
    defer window.destroy();

    // Get required extensions from GLFW
    const glfw_extensions = try zglfw.getRequiredInstanceExtensions();
    std.debug.print("Required extensions: {d}\n", .{glfw_extensions.len});

    // Create Vulkan instance
    const app_info = c.VkApplicationInfo{
        .sType = c.VK_STRUCTURE_TYPE_APPLICATION_INFO,
        .pNext = null,
        .pApplicationName = "Vulkan Triangle",
        .applicationVersion = c.VK_MAKE_VERSION(1, 0, 0),
        .pEngineName = "No Engine",
        .engineVersion = c.VK_MAKE_VERSION(1, 0, 0),
        .apiVersion = c.VK_API_VERSION_1_0,
    };

    const instance_info = c.VkInstanceCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
        .pNext = null,
        .flags = 0,
        .pApplicationInfo = &app_info,
        .enabledLayerCount = 0,
        .ppEnabledLayerNames = null,
        .enabledExtensionCount = @intCast(glfw_extensions.len),
        .ppEnabledExtensionNames = glfw_extensions.ptr,
    };

    var instance: c.VkInstance = null;
    if (c.vkCreateInstance(&instance_info, null, &instance) != c.VK_SUCCESS) {
        return error.VkInstanceFailed;
    }
    defer c.vkDestroyInstance(instance, null);
    std.debug.print("Vulkan instance created!\n", .{});

    // Create surface using Win32
    const hwnd = zglfw.getWin32Window(window);
    const hinstance = std.os.windows.kernel32.GetModuleHandleW(null);

    // Create surface info - use @bitCast for opaque pointers without alignment checks
    var surface_info: c.VkWin32SurfaceCreateInfoKHR = undefined;
    surface_info.sType = c.VK_STRUCTURE_TYPE_WIN32_SURFACE_CREATE_INFO_KHR;
    surface_info.pNext = null;
    surface_info.flags = 0;
    // Directly assign the opaque handles - both are pointer-sized values
    @as(*usize, @ptrCast(&surface_info.hinstance)).* = @intFromPtr(hinstance);
    @as(*usize, @ptrCast(&surface_info.hwnd)).* = @intFromPtr(hwnd);

    var surface: c.VkSurfaceKHR = null;
    if (c.vkCreateWin32SurfaceKHR(instance, &surface_info, null, &surface) != c.VK_SUCCESS) {
        return error.SurfaceFailed;
    }
    defer c.vkDestroySurfaceKHR(instance, surface, null);
    std.debug.print("Surface created!\n", .{});

    // Find physical device
    var device_count: u32 = 0;
    _ = c.vkEnumeratePhysicalDevices(instance, &device_count, null);
    if (device_count == 0) return error.NoVulkanDevices;

    const devices = try allocator.alloc(c.VkPhysicalDevice, device_count);
    defer allocator.free(devices);
    _ = c.vkEnumeratePhysicalDevices(instance, &device_count, devices.ptr);

    const physical_device = devices[0];
    var props: c.VkPhysicalDeviceProperties = undefined;
    c.vkGetPhysicalDeviceProperties(physical_device, &props);
    std.debug.print("Found physical device\n", .{});

    // Find queue families
    var queue_family_count: u32 = 0;
    c.vkGetPhysicalDeviceQueueFamilyProperties(physical_device, &queue_family_count, null);
    const queue_families = try allocator.alloc(c.VkQueueFamilyProperties, queue_family_count);
    defer allocator.free(queue_families);
    c.vkGetPhysicalDeviceQueueFamilyProperties(physical_device, &queue_family_count, queue_families.ptr);

    var graphics_family: ?u32 = null;
    var present_family: ?u32 = null;
    for (queue_families, 0..) |family, i| {
        if (family.queueFlags & c.VK_QUEUE_GRAPHICS_BIT != 0) graphics_family = @intCast(i);
        var present_support: c.VkBool32 = c.VK_FALSE;
        _ = c.vkGetPhysicalDeviceSurfaceSupportKHR(physical_device, @intCast(i), surface, &present_support);
        if (present_support == c.VK_TRUE) present_family = @intCast(i);
    }
    if (graphics_family == null or present_family == null) return error.NoSuitableQueueFamilies;
    std.debug.print("Queue families: graphics={d}, present={d}\n", .{ graphics_family.?, present_family.? });

    // Create logical device
    const queue_priority: f32 = 1.0;
    var queue_create_infos: [2]c.VkDeviceQueueCreateInfo = undefined;
    var qci_count: u32 = 1;
    queue_create_infos[0] = .{ .sType = c.VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, .pNext = null, .flags = 0, .queueFamilyIndex = graphics_family.?, .queueCount = 1, .pQueuePriorities = &queue_priority };
    if (graphics_family.? != present_family.?) {
        queue_create_infos[1] = .{ .sType = c.VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, .pNext = null, .flags = 0, .queueFamilyIndex = present_family.?, .queueCount = 1, .pQueuePriorities = &queue_priority };
        qci_count = 2;
    }

    const device_extensions = [_][*:0]const u8{c.VK_KHR_SWAPCHAIN_EXTENSION_NAME};
    const device_features = std.mem.zeroes(c.VkPhysicalDeviceFeatures);
    const device_info = c.VkDeviceCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
        .pNext = null,
        .flags = 0,
        .queueCreateInfoCount = qci_count,
        .pQueueCreateInfos = &queue_create_infos,
        .enabledLayerCount = 0,
        .ppEnabledLayerNames = null,
        .enabledExtensionCount = device_extensions.len,
        .ppEnabledExtensionNames = &device_extensions,
        .pEnabledFeatures = &device_features,
    };

    var device: c.VkDevice = null;
    if (c.vkCreateDevice(physical_device, &device_info, null, &device) != c.VK_SUCCESS) return error.DeviceFailed;
    defer c.vkDestroyDevice(device, null);

    var graphics_queue: c.VkQueue = null;
    var present_queue: c.VkQueue = null;
    c.vkGetDeviceQueue(device, graphics_family.?, 0, &graphics_queue);
    c.vkGetDeviceQueue(device, present_family.?, 0, &present_queue);
    std.debug.print("Device and queues created!\n", .{});

    // Create swapchain
    var capabilities: c.VkSurfaceCapabilitiesKHR = undefined;
    _ = c.vkGetPhysicalDeviceSurfaceCapabilitiesKHR(physical_device, surface, &capabilities);

    var format_count: u32 = 0;
    _ = c.vkGetPhysicalDeviceSurfaceFormatsKHR(physical_device, surface, &format_count, null);
    const formats = try allocator.alloc(c.VkSurfaceFormatKHR, format_count);
    defer allocator.free(formats);
    _ = c.vkGetPhysicalDeviceSurfaceFormatsKHR(physical_device, surface, &format_count, formats.ptr);

    var chosen_format = formats[0];
    for (formats) |fmt| {
        if (fmt.format == c.VK_FORMAT_B8G8R8A8_SRGB and fmt.colorSpace == c.VK_COLOR_SPACE_SRGB_NONLINEAR_KHR) {
            chosen_format = fmt;
            break;
        }
    }

    const extent = c.VkExtent2D{ .width = WIDTH, .height = HEIGHT };
    var image_count = capabilities.minImageCount + 1;
    if (capabilities.maxImageCount > 0 and image_count > capabilities.maxImageCount) image_count = capabilities.maxImageCount;

    const qfi = [_]u32{ graphics_family.?, present_family.? };
    const sharing_mode: c.VkSharingMode = if (graphics_family.? != present_family.?) c.VK_SHARING_MODE_CONCURRENT else c.VK_SHARING_MODE_EXCLUSIVE;

    const swapchain_info = c.VkSwapchainCreateInfoKHR{
        .sType = c.VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR,
        .pNext = null,
        .flags = 0,
        .surface = surface,
        .minImageCount = image_count,
        .imageFormat = chosen_format.format,
        .imageColorSpace = chosen_format.colorSpace,
        .imageExtent = extent,
        .imageArrayLayers = 1,
        .imageUsage = c.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT,
        .imageSharingMode = sharing_mode,
        .queueFamilyIndexCount = if (graphics_family.? != present_family.?) 2 else 0,
        .pQueueFamilyIndices = if (graphics_family.? != present_family.?) &qfi else null,
        .preTransform = capabilities.currentTransform,
        .compositeAlpha = c.VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR,
        .presentMode = c.VK_PRESENT_MODE_FIFO_KHR,
        .clipped = c.VK_TRUE,
        .oldSwapchain = null,
    };

    var swapchain: c.VkSwapchainKHR = null;
    if (c.vkCreateSwapchainKHR(device, &swapchain_info, null, &swapchain) != c.VK_SUCCESS) return error.SwapchainFailed;
    defer c.vkDestroySwapchainKHR(device, swapchain, null);
    std.debug.print("Swapchain created!\n", .{});

    // Get swapchain images
    var sc_image_count: u32 = 0;
    _ = c.vkGetSwapchainImagesKHR(device, swapchain, &sc_image_count, null);
    const swapchain_images = try allocator.alloc(c.VkImage, sc_image_count);
    defer allocator.free(swapchain_images);
    _ = c.vkGetSwapchainImagesKHR(device, swapchain, &sc_image_count, swapchain_images.ptr);

    // Create image views
    const image_views = try allocator.alloc(c.VkImageView, swapchain_images.len);
    defer allocator.free(image_views);
    for (swapchain_images, 0..) |img, i| {
        const view_info = c.VkImageViewCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .image = img,
            .viewType = c.VK_IMAGE_VIEW_TYPE_2D,
            .format = chosen_format.format,
            .components = .{ .r = c.VK_COMPONENT_SWIZZLE_IDENTITY, .g = c.VK_COMPONENT_SWIZZLE_IDENTITY, .b = c.VK_COMPONENT_SWIZZLE_IDENTITY, .a = c.VK_COMPONENT_SWIZZLE_IDENTITY },
            .subresourceRange = .{ .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT, .baseMipLevel = 0, .levelCount = 1, .baseArrayLayer = 0, .layerCount = 1 },
        };
        _ = c.vkCreateImageView(device, &view_info, null, &image_views[i]);
    }
    defer for (image_views) |view| c.vkDestroyImageView(device, view, null);

    // Create render pass
    const color_attachment = c.VkAttachmentDescription{ .flags = 0, .format = chosen_format.format, .samples = c.VK_SAMPLE_COUNT_1_BIT, .loadOp = c.VK_ATTACHMENT_LOAD_OP_CLEAR, .storeOp = c.VK_ATTACHMENT_STORE_OP_STORE, .stencilLoadOp = c.VK_ATTACHMENT_LOAD_OP_DONT_CARE, .stencilStoreOp = c.VK_ATTACHMENT_STORE_OP_DONT_CARE, .initialLayout = c.VK_IMAGE_LAYOUT_UNDEFINED, .finalLayout = c.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR };
    const color_ref = c.VkAttachmentReference{ .attachment = 0, .layout = c.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL };
    const subpass = c.VkSubpassDescription{ .flags = 0, .pipelineBindPoint = c.VK_PIPELINE_BIND_POINT_GRAPHICS, .inputAttachmentCount = 0, .pInputAttachments = null, .colorAttachmentCount = 1, .pColorAttachments = &color_ref, .pResolveAttachments = null, .pDepthStencilAttachment = null, .preserveAttachmentCount = 0, .pPreserveAttachments = null };
    const dependency = c.VkSubpassDependency{ .srcSubpass = c.VK_SUBPASS_EXTERNAL, .dstSubpass = 0, .srcStageMask = c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, .dstStageMask = c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, .srcAccessMask = 0, .dstAccessMask = c.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT, .dependencyFlags = 0 };
    const rp_info = c.VkRenderPassCreateInfo{ .sType = c.VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO, .pNext = null, .flags = 0, .attachmentCount = 1, .pAttachments = &color_attachment, .subpassCount = 1, .pSubpasses = &subpass, .dependencyCount = 1, .pDependencies = &dependency };
    var render_pass: c.VkRenderPass = null;
    _ = c.vkCreateRenderPass(device, &rp_info, null, &render_pass);
    defer c.vkDestroyRenderPass(device, render_pass, null);
    std.debug.print("Render pass created!\n", .{});

    // Create shader modules
    const vert_module = blk: {
        const info = c.VkShaderModuleCreateInfo{ .sType = c.VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, .pNext = null, .flags = 0, .codeSize = vert_spv.len, .pCode = @ptrCast(@alignCast(&vert_spv)) };
        var m: c.VkShaderModule = null;
        _ = c.vkCreateShaderModule(device, &info, null, &m);
        break :blk m;
    };
    defer c.vkDestroyShaderModule(device, vert_module, null);

    const frag_module = blk: {
        const info = c.VkShaderModuleCreateInfo{ .sType = c.VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, .pNext = null, .flags = 0, .codeSize = frag_spv.len, .pCode = @ptrCast(@alignCast(&frag_spv)) };
        var m: c.VkShaderModule = null;
        _ = c.vkCreateShaderModule(device, &info, null, &m);
        break :blk m;
    };
    defer c.vkDestroyShaderModule(device, frag_module, null);
    std.debug.print("Shaders loaded!\n", .{});

    // Create pipeline layout
    const layout_info = c.VkPipelineLayoutCreateInfo{ .sType = c.VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, .pNext = null, .flags = 0, .setLayoutCount = 0, .pSetLayouts = null, .pushConstantRangeCount = 0, .pPushConstantRanges = null };
    var pipeline_layout: c.VkPipelineLayout = null;
    _ = c.vkCreatePipelineLayout(device, &layout_info, null, &pipeline_layout);
    defer c.vkDestroyPipelineLayout(device, pipeline_layout, null);

    // Create graphics pipeline
    const binding_desc = c.VkVertexInputBindingDescription{ .binding = 0, .stride = @sizeOf(Vertex), .inputRate = c.VK_VERTEX_INPUT_RATE_VERTEX };
    const attr_descs = [_]c.VkVertexInputAttributeDescription{
        .{ .location = 0, .binding = 0, .format = c.VK_FORMAT_R32G32_SFLOAT, .offset = @offsetOf(Vertex, "pos") },
        .{ .location = 1, .binding = 0, .format = c.VK_FORMAT_R32G32B32_SFLOAT, .offset = @offsetOf(Vertex, "color") },
    };
    const stages = [_]c.VkPipelineShaderStageCreateInfo{
        .{ .sType = c.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .pNext = null, .flags = 0, .stage = c.VK_SHADER_STAGE_VERTEX_BIT, .module = vert_module, .pName = "main", .pSpecializationInfo = null },
        .{ .sType = c.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .pNext = null, .flags = 0, .stage = c.VK_SHADER_STAGE_FRAGMENT_BIT, .module = frag_module, .pName = "main", .pSpecializationInfo = null },
    };
    const vertex_input = c.VkPipelineVertexInputStateCreateInfo{ .sType = c.VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO, .pNext = null, .flags = 0, .vertexBindingDescriptionCount = 1, .pVertexBindingDescriptions = &binding_desc, .vertexAttributeDescriptionCount = attr_descs.len, .pVertexAttributeDescriptions = &attr_descs };
    const input_assembly = c.VkPipelineInputAssemblyStateCreateInfo{ .sType = c.VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO, .pNext = null, .flags = 0, .topology = c.VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST, .primitiveRestartEnable = c.VK_FALSE };
    const viewport_vp = c.VkViewport{ .x = 0, .y = 0, .width = @floatFromInt(extent.width), .height = @floatFromInt(extent.height), .minDepth = 0, .maxDepth = 1 };
    const scissor = c.VkRect2D{ .offset = .{ .x = 0, .y = 0 }, .extent = extent };
    const viewport_state = c.VkPipelineViewportStateCreateInfo{ .sType = c.VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO, .pNext = null, .flags = 0, .viewportCount = 1, .pViewports = &viewport_vp, .scissorCount = 1, .pScissors = &scissor };
    const rasterizer = c.VkPipelineRasterizationStateCreateInfo{ .sType = c.VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO, .pNext = null, .flags = 0, .depthClampEnable = c.VK_FALSE, .rasterizerDiscardEnable = c.VK_FALSE, .polygonMode = c.VK_POLYGON_MODE_FILL, .cullMode = c.VK_CULL_MODE_BACK_BIT, .frontFace = c.VK_FRONT_FACE_CLOCKWISE, .depthBiasEnable = c.VK_FALSE, .depthBiasConstantFactor = 0, .depthBiasClamp = 0, .depthBiasSlopeFactor = 0, .lineWidth = 1 };
    const multisample = c.VkPipelineMultisampleStateCreateInfo{ .sType = c.VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO, .pNext = null, .flags = 0, .rasterizationSamples = c.VK_SAMPLE_COUNT_1_BIT, .sampleShadingEnable = c.VK_FALSE, .minSampleShading = 1, .pSampleMask = null, .alphaToCoverageEnable = c.VK_FALSE, .alphaToOneEnable = c.VK_FALSE };
    const blend_attach = c.VkPipelineColorBlendAttachmentState{ .blendEnable = c.VK_FALSE, .srcColorBlendFactor = c.VK_BLEND_FACTOR_ONE, .dstColorBlendFactor = c.VK_BLEND_FACTOR_ZERO, .colorBlendOp = c.VK_BLEND_OP_ADD, .srcAlphaBlendFactor = c.VK_BLEND_FACTOR_ONE, .dstAlphaBlendFactor = c.VK_BLEND_FACTOR_ZERO, .alphaBlendOp = c.VK_BLEND_OP_ADD, .colorWriteMask = c.VK_COLOR_COMPONENT_R_BIT | c.VK_COLOR_COMPONENT_G_BIT | c.VK_COLOR_COMPONENT_B_BIT | c.VK_COLOR_COMPONENT_A_BIT };
    const color_blend = c.VkPipelineColorBlendStateCreateInfo{ .sType = c.VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO, .pNext = null, .flags = 0, .logicOpEnable = c.VK_FALSE, .logicOp = c.VK_LOGIC_OP_COPY, .attachmentCount = 1, .pAttachments = &blend_attach, .blendConstants = .{ 0, 0, 0, 0 } };

    const pipeline_info = c.VkGraphicsPipelineCreateInfo{ .sType = c.VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO, .pNext = null, .flags = 0, .stageCount = 2, .pStages = &stages, .pVertexInputState = &vertex_input, .pInputAssemblyState = &input_assembly, .pTessellationState = null, .pViewportState = &viewport_state, .pRasterizationState = &rasterizer, .pMultisampleState = &multisample, .pDepthStencilState = null, .pColorBlendState = &color_blend, .pDynamicState = null, .layout = pipeline_layout, .renderPass = render_pass, .subpass = 0, .basePipelineHandle = null, .basePipelineIndex = -1 };

    var pipeline: c.VkPipeline = null;
    _ = c.vkCreateGraphicsPipelines(device, null, 1, &pipeline_info, null, &pipeline);
    defer c.vkDestroyPipeline(device, pipeline, null);
    std.debug.print("Graphics pipeline created!\n", .{});

    // Create framebuffers
    const framebuffers = try allocator.alloc(c.VkFramebuffer, image_views.len);
    defer allocator.free(framebuffers);
    for (image_views, 0..) |view, i| {
        const fb_info = c.VkFramebufferCreateInfo{ .sType = c.VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO, .pNext = null, .flags = 0, .renderPass = render_pass, .attachmentCount = 1, .pAttachments = &view, .width = extent.width, .height = extent.height, .layers = 1 };
        _ = c.vkCreateFramebuffer(device, &fb_info, null, &framebuffers[i]);
    }
    defer for (framebuffers) |fb| c.vkDestroyFramebuffer(device, fb, null);

    // Create command pool
    const pool_info = c.VkCommandPoolCreateInfo{ .sType = c.VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO, .pNext = null, .flags = c.VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT, .queueFamilyIndex = graphics_family.? };
    var command_pool: c.VkCommandPool = null;
    _ = c.vkCreateCommandPool(device, &pool_info, null, &command_pool);
    defer c.vkDestroyCommandPool(device, command_pool, null);

    // Create vertex buffer
    const vb_size: c.VkDeviceSize = @sizeOf(@TypeOf(vertices));
    const vb_info = c.VkBufferCreateInfo{ .sType = c.VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, .pNext = null, .flags = 0, .size = vb_size, .usage = c.VK_BUFFER_USAGE_VERTEX_BUFFER_BIT, .sharingMode = c.VK_SHARING_MODE_EXCLUSIVE, .queueFamilyIndexCount = 0, .pQueueFamilyIndices = null };
    var vertex_buffer: c.VkBuffer = null;
    _ = c.vkCreateBuffer(device, &vb_info, null, &vertex_buffer);
    defer c.vkDestroyBuffer(device, vertex_buffer, null);

    var mem_reqs: c.VkMemoryRequirements = undefined;
    c.vkGetBufferMemoryRequirements(device, vertex_buffer, &mem_reqs);

    var mem_props: c.VkPhysicalDeviceMemoryProperties = undefined;
    c.vkGetPhysicalDeviceMemoryProperties(physical_device, &mem_props);

    var mem_type_index: u32 = 0;
    for (0..mem_props.memoryTypeCount) |i| {
        if ((mem_reqs.memoryTypeBits & (@as(u32, 1) << @intCast(i))) != 0 and
            (mem_props.memoryTypes[i].propertyFlags & (c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT)) == (c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT))
        {
            mem_type_index = @intCast(i);
            break;
        }
    }

    const mem_alloc_info = c.VkMemoryAllocateInfo{ .sType = c.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .pNext = null, .allocationSize = mem_reqs.size, .memoryTypeIndex = mem_type_index };
    var vertex_memory: c.VkDeviceMemory = null;
    _ = c.vkAllocateMemory(device, &mem_alloc_info, null, &vertex_memory);
    defer c.vkFreeMemory(device, vertex_memory, null);
    _ = c.vkBindBufferMemory(device, vertex_buffer, vertex_memory, 0);

    // Copy vertex data
    var data: ?*anyopaque = null;
    _ = c.vkMapMemory(device, vertex_memory, 0, vb_size, 0, &data);
    @memcpy(@as([*]u8, @ptrCast(data))[0..vb_size], std.mem.asBytes(&vertices));
    c.vkUnmapMemory(device, vertex_memory);

    // Create command buffers
    const cmd_buffers = try allocator.alloc(c.VkCommandBuffer, framebuffers.len);
    defer allocator.free(cmd_buffers);
    const cmd_alloc_info = c.VkCommandBufferAllocateInfo{ .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO, .pNext = null, .commandPool = command_pool, .level = c.VK_COMMAND_BUFFER_LEVEL_PRIMARY, .commandBufferCount = @intCast(cmd_buffers.len) };
    _ = c.vkAllocateCommandBuffers(device, &cmd_alloc_info, cmd_buffers.ptr);

    // Create sync objects
    const sem_info = c.VkSemaphoreCreateInfo{ .sType = c.VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO, .pNext = null, .flags = 0 };
    const fence_info = c.VkFenceCreateInfo{ .sType = c.VK_STRUCTURE_TYPE_FENCE_CREATE_INFO, .pNext = null, .flags = c.VK_FENCE_CREATE_SIGNALED_BIT };
    var image_available: c.VkSemaphore = null;
    var render_finished: c.VkSemaphore = null;
    var in_flight: c.VkFence = null;
    _ = c.vkCreateSemaphore(device, &sem_info, null, &image_available);
    _ = c.vkCreateSemaphore(device, &sem_info, null, &render_finished);
    _ = c.vkCreateFence(device, &fence_info, null, &in_flight);
    defer c.vkDestroySemaphore(device, image_available, null);
    defer c.vkDestroySemaphore(device, render_finished, null);
    defer c.vkDestroyFence(device, in_flight, null);

    std.debug.print("Vulkan setup complete! Rendering triangle...\n", .{});
    std.debug.print("Press ESC or close the window to exit.\n", .{});

    // Main render loop
    while (!window.shouldClose()) {
        zglfw.pollEvents();
        if (window.getKey(.escape) == .press) window.setShouldClose(true);

        // Wait for previous frame
        _ = c.vkWaitForFences(device, 1, &in_flight, c.VK_TRUE, std.math.maxInt(u64));
        _ = c.vkResetFences(device, 1, &in_flight);

        // Acquire image
        var image_index: u32 = 0;
        _ = c.vkAcquireNextImageKHR(device, swapchain, std.math.maxInt(u64), image_available, null, &image_index);

        // Record command buffer
        const cmd = cmd_buffers[image_index];
        _ = c.vkResetCommandBuffer(cmd, 0);

        const begin_info = c.VkCommandBufferBeginInfo{ .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO, .pNext = null, .flags = 0, .pInheritanceInfo = null };
        _ = c.vkBeginCommandBuffer(cmd, &begin_info);

        const clear_color = c.VkClearValue{ .color = .{ .float32 = .{ 0.0, 0.0, 0.0, 1.0 } } };
        const rp_begin = c.VkRenderPassBeginInfo{ .sType = c.VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO, .pNext = null, .renderPass = render_pass, .framebuffer = framebuffers[image_index], .renderArea = .{ .offset = .{ .x = 0, .y = 0 }, .extent = extent }, .clearValueCount = 1, .pClearValues = &clear_color };

        c.vkCmdBeginRenderPass(cmd, &rp_begin, c.VK_SUBPASS_CONTENTS_INLINE);
        c.vkCmdBindPipeline(cmd, c.VK_PIPELINE_BIND_POINT_GRAPHICS, pipeline);

        const vb = [_]c.VkBuffer{vertex_buffer};
        const offsets = [_]c.VkDeviceSize{0};
        c.vkCmdBindVertexBuffers(cmd, 0, 1, &vb, &offsets);
        c.vkCmdDraw(cmd, vertices.len, 1, 0, 0);
        c.vkCmdEndRenderPass(cmd);
        _ = c.vkEndCommandBuffer(cmd);

        // Submit
        const wait_stages = [_]c.VkPipelineStageFlags{c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT};
        const submit = c.VkSubmitInfo{ .sType = c.VK_STRUCTURE_TYPE_SUBMIT_INFO, .pNext = null, .waitSemaphoreCount = 1, .pWaitSemaphores = &image_available, .pWaitDstStageMask = &wait_stages, .commandBufferCount = 1, .pCommandBuffers = &cmd, .signalSemaphoreCount = 1, .pSignalSemaphores = &render_finished };
        _ = c.vkQueueSubmit(graphics_queue, 1, &submit, in_flight);

        // Present
        const present = c.VkPresentInfoKHR{ .sType = c.VK_STRUCTURE_TYPE_PRESENT_INFO_KHR, .pNext = null, .waitSemaphoreCount = 1, .pWaitSemaphores = &render_finished, .swapchainCount = 1, .pSwapchains = &swapchain, .pImageIndices = &image_index, .pResults = null };
        _ = c.vkQueuePresentKHR(present_queue, &present);
    }

    _ = c.vkDeviceWaitIdle(device);
    std.debug.print("Window closed. Goodbye!\n", .{});
}
