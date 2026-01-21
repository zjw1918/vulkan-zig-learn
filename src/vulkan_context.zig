//! Vulkan context initialization (instance, device, swapchain)
const std = @import("std");
const builtin = @import("builtin");
const zglfw = @import("zglfw");
const types = @import("vulkan_types.zig");
const c = types.c;

/// Vulkan rendering context containing all core resources
pub const VulkanContext = struct {
    allocator: std.mem.Allocator,

    // Core objects
    instance: c.VkInstance,
    surface: c.VkSurfaceKHR,
    physical_device: c.VkPhysicalDevice,
    device: c.VkDevice,

    // Queues
    graphics_queue: c.VkQueue,
    present_queue: c.VkQueue,
    queue_families: types.QueueFamilyIndices,

    // Swapchain
    swapchain: c.VkSwapchainKHR,
    swapchain_images: []c.VkImage,
    swapchain_image_views: []c.VkImageView,
    swapchain_format: c.VkFormat,
    swapchain_extent: c.VkExtent2D,

    // Render pass
    render_pass: c.VkRenderPass,
    framebuffers: []c.VkFramebuffer,

    // Command pool
    command_pool: c.VkCommandPool,

    // Debug messenger (optional)
    debug_messenger: c.VkDebugUtilsMessengerEXT,

    /// Initialize the Vulkan context with all core resources
    pub fn init(allocator: std.mem.Allocator, window: *zglfw.Window) !VulkanContext {
        // Create instance
        const instance = try createInstance();
        std.debug.print("  Vulkan instance created\n", .{});

        // Setup debug messenger
        var debug_messenger: c.VkDebugUtilsMessengerEXT = null;
        if (types.Config.ENABLE_VALIDATION_LAYERS) {
            debug_messenger = try setupDebugMessenger(instance);
            std.debug.print("  Debug messenger setup\n", .{});
        }

        // Create surface
        const surface = try createSurface(instance, window);
        std.debug.print("  Surface created\n", .{});

        // Pick physical device
        const physical_device = try pickPhysicalDevice(instance, allocator);
        std.debug.print("  Physical device selected\n", .{});

        // Find queue families
        const queue_families = try findQueueFamilies(physical_device, surface, allocator);
        std.debug.print("  Queue families: graphics={d}, present={d}\n", .{ queue_families.graphics.?, queue_families.present.? });

        // Create logical device
        const device = try createLogicalDevice(physical_device, queue_families);
        std.debug.print("  Logical device created\n", .{});

        // Get queues
        var graphics_queue: c.VkQueue = null;
        var present_queue: c.VkQueue = null;
        c.vkGetDeviceQueue(device, queue_families.graphics.?, 0, &graphics_queue);
        c.vkGetDeviceQueue(device, queue_families.present.?, 0, &present_queue);

        // Create swapchain
        const swapchain_result = try createSwapchain(device, physical_device, surface, queue_families, allocator, window);
        std.debug.print("  Swapchain created\n", .{});

        // Create render pass
        const render_pass = try createRenderPass(device, swapchain_result.format);
        std.debug.print("  Render pass created\n", .{});

        // Create framebuffers
        const framebuffers = try createFramebuffers(device, render_pass, swapchain_result.image_views, swapchain_result.extent, allocator);
        std.debug.print("  Framebuffers created\n", .{});

        // Create command pool
        const command_pool = try createCommandPool(device, queue_families.graphics.?);
        std.debug.print("  Command pool created\n", .{});

        return .{
            .allocator = allocator,
            .instance = instance,
            .surface = surface,
            .physical_device = physical_device,
            .device = device,
            .graphics_queue = graphics_queue,
            .present_queue = present_queue,
            .queue_families = queue_families,
            .swapchain = swapchain_result.swapchain,
            .swapchain_images = swapchain_result.images,
            .swapchain_image_views = swapchain_result.image_views,
            .swapchain_format = swapchain_result.format,
            .swapchain_extent = swapchain_result.extent,
            .render_pass = render_pass,
            .framebuffers = framebuffers,
            .command_pool = command_pool,
            .debug_messenger = debug_messenger,
        };
    }

    /// Recreate the swapchain and all dependent resources (image views, framebuffers)
    pub fn recreateSwapchain(self: *VulkanContext, window: *zglfw.Window) !void {
        var size = window.getSize();
        while (size[0] == 0 or size[1] == 0) {
            size = window.getSize();
            zglfw.waitEvents();
        }

        _ = c.vkDeviceWaitIdle(self.device);

        self.cleanupSwapchain();

        // Recreate swapchain
        const swapchain_result = try createSwapchain(self.device, self.physical_device, self.surface, self.queue_families, self.allocator, window);

        // Recreate render pass (format might have changed)
        const render_pass = try createRenderPass(self.device, swapchain_result.format);

        // Recreate framebuffers
        const framebuffers = try createFramebuffers(self.device, render_pass, swapchain_result.image_views, swapchain_result.extent, self.allocator);

        self.swapchain = swapchain_result.swapchain;
        self.swapchain_images = swapchain_result.images;
        self.swapchain_image_views = swapchain_result.image_views;
        self.swapchain_format = swapchain_result.format;
        self.swapchain_extent = swapchain_result.extent;
        self.render_pass = render_pass;
        self.framebuffers = framebuffers;
    }

    fn cleanupSwapchain(self: *VulkanContext) void {
        for (self.framebuffers) |fb| {
            c.vkDestroyFramebuffer(self.device, fb, null);
        }
        self.allocator.free(self.framebuffers);

        c.vkDestroyRenderPass(self.device, self.render_pass, null);

        for (self.swapchain_image_views) |view| {
            c.vkDestroyImageView(self.device, view, null);
        }
        self.allocator.free(self.swapchain_image_views);
        self.allocator.free(self.swapchain_images);

        c.vkDestroySwapchainKHR(self.device, self.swapchain, null);
    }

    /// Cleanup all Vulkan resources
    pub fn deinit(self: *VulkanContext) void {
        _ = c.vkDeviceWaitIdle(self.device);

        self.cleanupSwapchain();
        c.vkDestroyCommandPool(self.device, self.command_pool, null);

        c.vkDestroyDevice(self.device, null);

        if (types.Config.ENABLE_VALIDATION_LAYERS) {
            destroyDebugUtilsMessengerEXT(self.instance, self.debug_messenger, null);
        }

        c.vkDestroySurfaceKHR(self.instance, self.surface, null);
        c.vkDestroyInstance(self.instance, null);
    }
};

// ============================================================
// Private helper functions
// ============================================================

fn createInstance() !c.VkInstance {
    if (types.Config.ENABLE_VALIDATION_LAYERS) {
        if ((try checkValidationLayerSupport()) == false) {
            return error.ValidationLayersRequestedButNotAvailable;
        }
    }

    const glfw_extensions = try zglfw.getRequiredInstanceExtensions();

    // On macOS, we need VK_KHR_portability_enumeration for MoltenVK
    const needs_portability = builtin.os.tag == .macos;
    const extra_ext_count = if (types.Config.ENABLE_VALIDATION_LAYERS) @as(usize, 1) else @as(usize, 0);
    const portability_ext_count = if (needs_portability) @as(usize, 1) else @as(usize, 0);
    const ext_count = glfw_extensions.len + extra_ext_count + portability_ext_count;

    const extensions = try std.heap.page_allocator.alloc([*:0]const u8, ext_count);
    defer std.heap.page_allocator.free(extensions);

    @memcpy(extensions[0..glfw_extensions.len], glfw_extensions);

    var next_ext_idx = glfw_extensions.len;
    if (types.Config.ENABLE_VALIDATION_LAYERS) {
        extensions[next_ext_idx] = c.VK_EXT_DEBUG_UTILS_EXTENSION_NAME;
        next_ext_idx += 1;
    }
    if (needs_portability) {
        extensions[next_ext_idx] = "VK_KHR_portability_enumeration";
    }

    const app_info = c.VkApplicationInfo{
        .sType = c.VK_STRUCTURE_TYPE_APPLICATION_INFO,
        .pNext = null,
        .pApplicationName = types.Config.APP_NAME,
        .applicationVersion = c.VK_MAKE_VERSION(1, 0, 0),
        .pEngineName = types.Config.ENGINE_NAME,
        .engineVersion = c.VK_MAKE_VERSION(1, 0, 0),
        .apiVersion = c.VK_API_VERSION_1_1,
    };

    var debug_create_info: c.VkDebugUtilsMessengerCreateInfoEXT = undefined;
    if (types.Config.ENABLE_VALIDATION_LAYERS) {
        populateDebugMessengerCreateInfo(&debug_create_info);
    }

    const instance_flags: c.VkInstanceCreateFlags = if (builtin.os.tag == .macos)
        c.VK_INSTANCE_CREATE_ENUMERATE_PORTABILITY_BIT_KHR
    else
        0;

    const instance_info = c.VkInstanceCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
        .pNext = if (types.Config.ENABLE_VALIDATION_LAYERS) &debug_create_info else null,
        .flags = instance_flags,
        .pApplicationInfo = &app_info,
        .enabledLayerCount = if (types.Config.ENABLE_VALIDATION_LAYERS) @as(u32, @intCast(types.VALIDATION_LAYERS.len)) else 0,
        .ppEnabledLayerNames = if (types.Config.ENABLE_VALIDATION_LAYERS) &types.VALIDATION_LAYERS else null,
        .enabledExtensionCount = @intCast(extensions.len),
        .ppEnabledExtensionNames = extensions.ptr,
    };

    var instance: c.VkInstance = null;
    if (c.vkCreateInstance(&instance_info, null, &instance) != c.VK_SUCCESS) {
        return error.InstanceCreationFailed;
    }
    return instance;
}

fn checkValidationLayerSupport() !bool {
    var layer_count: u32 = 0;
    _ = c.vkEnumerateInstanceLayerProperties(&layer_count, null);

    const available_layers = try std.heap.page_allocator.alloc(c.VkLayerProperties, layer_count);
    defer std.heap.page_allocator.free(available_layers);
    _ = c.vkEnumerateInstanceLayerProperties(&layer_count, available_layers.ptr);

    for (types.VALIDATION_LAYERS) |layer_name| {
        var layer_found = false;
        for (available_layers) |layer_properties| {
            if (std.mem.eql(u8, std.mem.span(layer_name), std.mem.span(@as([*:0]const u8, @ptrCast(&layer_properties.layerName))))) {
                layer_found = true;
                break;
            }
        }
        if (!layer_found) return false;
    }
    return true;
}

fn populateDebugMessengerCreateInfo(create_info: *c.VkDebugUtilsMessengerCreateInfoEXT) void {
    create_info.* = .{
        .sType = c.VK_STRUCTURE_TYPE_DEBUG_UTILS_MESSENGER_CREATE_INFO_EXT,
        .pNext = null,
        .flags = 0,
        .messageSeverity = c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_VERBOSE_BIT_EXT | c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_WARNING_BIT_EXT | c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT,
        .messageType = c.VK_DEBUG_UTILS_MESSAGE_TYPE_GENERAL_BIT_EXT | c.VK_DEBUG_UTILS_MESSAGE_TYPE_VALIDATION_BIT_EXT | c.VK_DEBUG_UTILS_MESSAGE_TYPE_PERFORMANCE_BIT_EXT,
        .pfnUserCallback = debugCallback,
        .pUserData = null,
    };
}

fn setupDebugMessenger(instance: c.VkInstance) !c.VkDebugUtilsMessengerEXT {
    if (!types.Config.ENABLE_VALIDATION_LAYERS) return null;

    var create_info: c.VkDebugUtilsMessengerCreateInfoEXT = undefined;
    populateDebugMessengerCreateInfo(&create_info);

    var debug_messenger: c.VkDebugUtilsMessengerEXT = null;
    if (createDebugUtilsMessengerEXT(instance, &create_info, null, &debug_messenger) != c.VK_SUCCESS) {
        return error.DebugMessengerSetupFailed;
    }
    return debug_messenger;
}

fn debugCallback(
    messageSeverity: c.VkDebugUtilsMessageSeverityFlagBitsEXT,
    messageType: c.VkDebugUtilsMessageTypeFlagsEXT,
    pCallbackData: ?*const c.VkDebugUtilsMessengerCallbackDataEXT,
    pUserData: ?*anyopaque,
) callconv(.c) c.VkBool32 {
    _ = messageSeverity;
    _ = messageType;
    _ = pUserData;
    if (pCallbackData) |data| {
        std.debug.print("validation layer: {s}\n", .{data.pMessage});
    }
    return c.VK_FALSE;
}

fn createDebugUtilsMessengerEXT(
    instance: c.VkInstance,
    pCreateInfo: *const c.VkDebugUtilsMessengerCreateInfoEXT,
    pAllocator: ?*const c.VkAllocationCallbacks,
    pDebugMessenger: *c.VkDebugUtilsMessengerEXT,
) c.VkResult {
    const func = @as(c.PFN_vkCreateDebugUtilsMessengerEXT, @ptrCast(c.vkGetInstanceProcAddr(instance, "vkCreateDebugUtilsMessengerEXT")));
    if (func) |f| {
        return f(instance, pCreateInfo, pAllocator, pDebugMessenger);
    } else {
        return c.VK_ERROR_EXTENSION_NOT_PRESENT;
    }
}

fn destroyDebugUtilsMessengerEXT(
    instance: c.VkInstance,
    debugMessenger: c.VkDebugUtilsMessengerEXT,
    pAllocator: ?*const c.VkAllocationCallbacks,
) void {
    const func = @as(c.PFN_vkDestroyDebugUtilsMessengerEXT, @ptrCast(c.vkGetInstanceProcAddr(instance, "vkDestroyDebugUtilsMessengerEXT")));
    if (func) |f| {
        f(instance, debugMessenger, pAllocator);
    }
}

fn createSurface(instance: c.VkInstance, window: *zglfw.Window) !c.VkSurfaceKHR {
    var surface: c.VkSurfaceKHR = null;
    const surface_ptr = @as(*anyopaque, @ptrCast(&surface));
    try zglfw.createWindowSurface(instance, window, null, surface_ptr);
    return surface;
}

fn pickPhysicalDevice(instance: c.VkInstance, allocator: std.mem.Allocator) !c.VkPhysicalDevice {
    var device_count: u32 = 0;
    _ = c.vkEnumeratePhysicalDevices(instance, &device_count, null);
    if (device_count == 0) return error.NoVulkanDevices;

    const devices = try allocator.alloc(c.VkPhysicalDevice, device_count);
    defer allocator.free(devices);
    _ = c.vkEnumeratePhysicalDevices(instance, &device_count, devices.ptr);

    return devices[0]; // Just pick the first device
}

fn findQueueFamilies(physical_device: c.VkPhysicalDevice, surface: c.VkSurfaceKHR, allocator: std.mem.Allocator) !types.QueueFamilyIndices {
    var queue_family_count: u32 = 0;
    c.vkGetPhysicalDeviceQueueFamilyProperties(physical_device, &queue_family_count, null);

    const queue_families = try allocator.alloc(c.VkQueueFamilyProperties, queue_family_count);
    defer allocator.free(queue_families);
    c.vkGetPhysicalDeviceQueueFamilyProperties(physical_device, &queue_family_count, queue_families.ptr);

    var indices = types.QueueFamilyIndices{};
    for (queue_families, 0..) |family, i| {
        if (family.queueFlags & c.VK_QUEUE_GRAPHICS_BIT != 0) {
            indices.graphics = @intCast(i);
        }
        var present_support: c.VkBool32 = c.VK_FALSE;
        _ = c.vkGetPhysicalDeviceSurfaceSupportKHR(physical_device, @intCast(i), surface, &present_support);
        if (present_support == c.VK_TRUE) {
            indices.present = @intCast(i);
        }
    }

    if (!indices.isComplete()) return error.NoSuitableQueueFamilies;
    return indices;
}

fn createLogicalDevice(physical_device: c.VkPhysicalDevice, queue_families: types.QueueFamilyIndices) !c.VkDevice {
    const queue_priority: f32 = 1.0;
    var queue_create_infos: [2]c.VkDeviceQueueCreateInfo = undefined;
    var qci_count: u32 = 1;

    queue_create_infos[0] = .{
        .sType = c.VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
        .pNext = null,
        .flags = 0,
        .queueFamilyIndex = queue_families.graphics.?,
        .queueCount = 1,
        .pQueuePriorities = &queue_priority,
    };

    if (!queue_families.areSameFamily()) {
        queue_create_infos[1] = .{
            .sType = c.VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .queueFamilyIndex = queue_families.present.?,
            .queueCount = 1,
            .pQueuePriorities = &queue_priority,
        };
        qci_count = 2;
    }

    // On macOS, we need VK_KHR_portability_subset for MoltenVK devices
    const device_extensions = if (builtin.os.tag == .macos)
        [_][*:0]const u8{ c.VK_KHR_SWAPCHAIN_EXTENSION_NAME, "VK_KHR_portability_subset" }
    else
        [_][*:0]const u8{c.VK_KHR_SWAPCHAIN_EXTENSION_NAME};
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
    if (c.vkCreateDevice(physical_device, &device_info, null, &device) != c.VK_SUCCESS) {
        return error.DeviceCreationFailed;
    }
    return device;
}

const SwapchainResult = struct {
    swapchain: c.VkSwapchainKHR,
    images: []c.VkImage,
    image_views: []c.VkImageView,
    format: c.VkFormat,
    extent: c.VkExtent2D,
};

fn createSwapchain(
    device: c.VkDevice,
    physical_device: c.VkPhysicalDevice,
    surface: c.VkSurfaceKHR,
    queue_families: types.QueueFamilyIndices,
    allocator: std.mem.Allocator,
    window: *zglfw.Window,
) !SwapchainResult {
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

    var extent: c.VkExtent2D = undefined;
    if (capabilities.currentExtent.width != std.math.maxInt(u32)) {
        extent = capabilities.currentExtent;
    } else {
        const size = window.getFramebufferSize();
        const width = size[0];
        const height = size[1];

        extent = .{
            .width = std.math.clamp(@as(u32, @intCast(width)), capabilities.minImageExtent.width, capabilities.maxImageExtent.width),
            .height = std.math.clamp(@as(u32, @intCast(height)), capabilities.minImageExtent.height, capabilities.maxImageExtent.height),
        };
    }
    var image_count = capabilities.minImageCount + 1;
    if (capabilities.maxImageCount > 0 and image_count > capabilities.maxImageCount) {
        image_count = capabilities.maxImageCount;
    }

    const qfi = [_]u32{ queue_families.graphics.?, queue_families.present.? };
    const sharing_mode: c.VkSharingMode = if (!queue_families.areSameFamily()) c.VK_SHARING_MODE_CONCURRENT else c.VK_SHARING_MODE_EXCLUSIVE;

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
        .queueFamilyIndexCount = if (!queue_families.areSameFamily()) 2 else 0,
        .pQueueFamilyIndices = if (!queue_families.areSameFamily()) &qfi else null,
        .preTransform = capabilities.currentTransform,
        .compositeAlpha = c.VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR,
        .presentMode = c.VK_PRESENT_MODE_FIFO_KHR,
        .clipped = c.VK_TRUE,
        .oldSwapchain = null,
    };

    var swapchain: c.VkSwapchainKHR = null;
    if (c.vkCreateSwapchainKHR(device, &swapchain_info, null, &swapchain) != c.VK_SUCCESS) {
        return error.SwapchainCreationFailed;
    }

    // Get images
    var sc_image_count: u32 = 0;
    _ = c.vkGetSwapchainImagesKHR(device, swapchain, &sc_image_count, null);
    const images = try allocator.alloc(c.VkImage, sc_image_count);
    _ = c.vkGetSwapchainImagesKHR(device, swapchain, &sc_image_count, images.ptr);

    // Create image views
    const image_views = try allocator.alloc(c.VkImageView, images.len);
    for (images, 0..) |img, i| {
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

    return .{
        .swapchain = swapchain,
        .images = images,
        .image_views = image_views,
        .format = chosen_format.format,
        .extent = extent,
    };
}

fn createRenderPass(device: c.VkDevice, format: c.VkFormat) !c.VkRenderPass {
    const color_attachment = c.VkAttachmentDescription{
        .flags = 0,
        .format = format,
        .samples = c.VK_SAMPLE_COUNT_1_BIT,
        .loadOp = c.VK_ATTACHMENT_LOAD_OP_CLEAR,
        .storeOp = c.VK_ATTACHMENT_STORE_OP_STORE,
        .stencilLoadOp = c.VK_ATTACHMENT_LOAD_OP_DONT_CARE,
        .stencilStoreOp = c.VK_ATTACHMENT_STORE_OP_DONT_CARE,
        .initialLayout = c.VK_IMAGE_LAYOUT_UNDEFINED,
        .finalLayout = c.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
    };

    const color_ref = c.VkAttachmentReference{
        .attachment = 0,
        .layout = c.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
    };

    const subpass = c.VkSubpassDescription{
        .flags = 0,
        .pipelineBindPoint = c.VK_PIPELINE_BIND_POINT_GRAPHICS,
        .inputAttachmentCount = 0,
        .pInputAttachments = null,
        .colorAttachmentCount = 1,
        .pColorAttachments = &color_ref,
        .pResolveAttachments = null,
        .pDepthStencilAttachment = null,
        .preserveAttachmentCount = 0,
        .pPreserveAttachments = null,
    };

    const dependency = c.VkSubpassDependency{
        .srcSubpass = c.VK_SUBPASS_EXTERNAL,
        .dstSubpass = 0,
        .srcStageMask = c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
        .dstStageMask = c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
        .srcAccessMask = 0,
        .dstAccessMask = c.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT,
        .dependencyFlags = 0,
    };

    const rp_info = c.VkRenderPassCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO,
        .pNext = null,
        .flags = 0,
        .attachmentCount = 1,
        .pAttachments = &color_attachment,
        .subpassCount = 1,
        .pSubpasses = &subpass,
        .dependencyCount = 1,
        .pDependencies = &dependency,
    };

    var render_pass: c.VkRenderPass = null;
    if (c.vkCreateRenderPass(device, &rp_info, null, &render_pass) != c.VK_SUCCESS) {
        return error.RenderPassCreationFailed;
    }
    return render_pass;
}

fn createFramebuffers(
    device: c.VkDevice,
    render_pass: c.VkRenderPass,
    image_views: []c.VkImageView,
    extent: c.VkExtent2D,
    allocator: std.mem.Allocator,
) ![]c.VkFramebuffer {
    const framebuffers = try allocator.alloc(c.VkFramebuffer, image_views.len);

    for (image_views, 0..) |view, i| {
        const fb_info = c.VkFramebufferCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .renderPass = render_pass,
            .attachmentCount = 1,
            .pAttachments = &view,
            .width = extent.width,
            .height = extent.height,
            .layers = 1,
        };
        _ = c.vkCreateFramebuffer(device, &fb_info, null, &framebuffers[i]);
    }

    return framebuffers;
}

fn createCommandPool(device: c.VkDevice, graphics_family: u32) !c.VkCommandPool {
    const pool_info = c.VkCommandPoolCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
        .pNext = null,
        .flags = c.VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT,
        .queueFamilyIndex = graphics_family,
    };

    var pool: c.VkCommandPool = null;
    if (c.vkCreateCommandPool(device, &pool_info, null, &pool) != c.VK_SUCCESS) {
        return error.CommandPoolCreationFailed;
    }
    return pool;
}
