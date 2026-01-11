# Vulkan Triangle with Zig

A simple Vulkan application written in Zig that renders a colored triangle. 
This project demonstrates how to set up a Vulkan rendering pipeline from scratch using ZGLFW for window management and direct Vulkan C bindings.

## Features

- **Vulkan 1.0 Integration**: Uses direct C bindings via `@cImport`.
- **ZGLFW Integration**: Handles window creation and Win32 surface management.
- **Shader Compilation**: Automatically compiles GLSL shaders (`.vert`, `.frag`) to SPIR-V during the build process using the Vulkan SDK's `glslc`.
- **Auto-Detection**: `build.zig` automatically detects the Vulkan SDK path from the `VULKAN_SDK` environment variable.
- **Rendering Pipeline**:
  - Instance & Surface creation
  - Physical Device selection
  - Logical Device & Queue creation
  - Swapchain setup (FIFO, sRGB)
  - Render Pass & Framebuffers
  - Graphics Pipeline (Vertex Input, Rasterization, Blending)
  - Vertex Buffer (Host Visible)
  - Command Buffer Recording & Submission
  - Synchronization (Semaphores & Fences)

## Prerequisites

- **Zig Compiler**: 0.13.0 or later (tested with 0.15.2)
- **Vulkan SDK**: Installed and `VULKAN_SDK` environment variable set.
- **Git**: For version control.

## Building and Running

1. **Clone the repository**:
   ```bash
   git clone https://github.com/zjw1918/vulkan-zig-learn.git
   cd vulkan-zig-learn
   ```

2. **Run the application**:
   ```bash
   zig build run
   ```
   This will:
   - Compile the shaders.
   - Build the Zig executable.
   - Run the application.

3. **Just build**:
   ```bash
   zig build
   ```

## Controls

- **ESC**: Close the window.
- **Close Button**: Close the window.

## Project Structure

- `src/main.zig`: core application logic (Vulkan initialization and render loop).
- `build.zig`: Build configuration and shader compilation logic.
- `shaders/`: GLSL shader source files.