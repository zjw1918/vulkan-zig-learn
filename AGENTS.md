# Agent Guidelines for Vulkan Zig Project

This document provides instructions and context for AI agents operating in this repository.

## 1. Build, Run, and Test

The project uses the standard Zig build system (`build.zig`).

### Commands
- **Build**: `zig build`
  - Compiles shaders (`shaders/*.vert/frag` -> `*.spv`) using `glslc` (requires Vulkan SDK).
  - Links GLFW (`zglfw`), Vulkan, and `stb_image`.
  - Output: `zig-out/bin/learn01.exe` (Windows).
- **Run**: `zig build run`
  - Builds and executes the main application.
- **Test**: `zig build test`
  - Runs unit tests defined in `src/main_test.zig`.
  - **Note**: The build script does not currently forward arguments to the test runner, so filtering tests via command line might not work. Run all tests to ensure stability.
- **Format**: `zig fmt .`
  - Applies standard Zig formatting to all files.

### Dependencies
- **Zig**: Latest stable or nightly (check `build.zig.zon` if available, otherwise assume recent).
- **Vulkan SDK**: Must be installed. `VULKAN_SDK` environment variable is required.
- **GLFW**: Managed via `zglfw` dependency.

## 2. Code Style & Conventions

Adhere strictly to standard Zig idioms and the existing project style.

### Naming
- **Files**: `snake_case.zig` (e.g., `vulkan_pipeline.zig`, `vulkan_context.zig`).
- **Structs/Types**: `PascalCase` (e.g., `Application`, `SyncObjects`, `VulkanContext`).
- **Functions**: `camelCase` (e.g., `createGraphicsPipeline`, `recordCommandBuffer`).
- **Variables**: `snake_case` (e.g., `vertex_buffer`, `image_index`).
- **Constants**: `snake_case` generally, or `UPPER_CASE` for C-style constants or fixed data (e.g., `QUAD_VERTICES`).

### Structure & Organization
- **Imports**: Group imports at the top.
  ```zig
  const std = @import("std");
  const zglfw = @import("zglfw");
  const types = @import("vulkan_types.zig"); // Local modules
  const c = types.c; // C bindings alias
  ```
- **Modules**: The project is modular.
  - `main.zig`: Entry point, application loop, high-level orchestration.
  - `vulkan_context.zig`: Core instance/device setup.
  - `vulkan_types.zig`: Common types, C-imports.
  - `vulkan_pipeline.zig`: Pipeline creation.
- **Memory**:
  - Pass `allocator: std.mem.Allocator` to `init` functions.
  - Use `errdefer` for cleanup during initialization.
  - Provide a `deinit` method for structs that own resources.
  - Vulkan resources often require `device` for destruction (e.g., `obj.destroy(device)`).

### Error Handling
- Use Zig's error unions (`!T`).
- Propagate errors with `try`.
- Create specific error sets if necessary, or use inferred error sets.
- Example:
  ```zig
  pub fn init(device: c.VkDevice) !SyncObjects {
      // ...
      if (result != c.VK_SUCCESS) return error.SemaphoreCreationFailed;
      return .{ ... };
  }
  ```

### Vulkan Interop
- Use the C bindings exposed via `vulkan_types.zig` (aliased as `c`).
- Initialize Vulkan structs explicitly, often setting `sType` and `pNext`.
- Use `null` for optional pointers (Zig `?*T` -> C pointer).
- Check return codes (typically `c.VK_SUCCESS`).

## 3. Project Specifics
- **Shaders**: Located in `shaders/`. When adding new shaders, update `build.zig` to compile them to SPIR-V.
- **Assets**: Located in `assets/`. Copied to `zig-out/bin/assets/` during build.
- **Windowing**: Uses `zglfw` (Zig bindings for GLFW).
