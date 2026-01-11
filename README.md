# Vulkan Triangle in Zig

This project implements a complete Vulkan triangle application in Zig, demonstrating the "Hello World" of Vulkan graphics programming.

## Prerequisites

1. **Vulkan SDK** - Install from https://vulkan.lunarg.com/
   - Download Vulkan SDK for Windows
   - Install to default location (usually `C:\VulkanSDK\<version>\`)
   - Add to system PATH during installation

2. **GLFW** - Install from https://www.glfw.org/download.html
   - Download Windows 64-bit binaries
   - Extract to a location of your choice
   - Add to system PATH or copy libraries to project

## Setup Instructions

### Method 1: System-Wide Installation (Recommended)

1. Install Vulkan SDK with PATH option enabled
2. Install GLFW and add to system PATH
3. Update build.zig:

```zig
// In build.zig, replace the library linking section with:
exe.linkSystemLibrary("vulkan-1");
exe.linkSystemLibrary("glfw3");
```

### Method 2: Manual Library Paths

1. Find your Vulkan SDK path (usually `C:\VulkanSDK\<version>\`)
2. Find your GLFW installation path
3. Update build.zig with explicit paths:

```zig
// In build.zig, replace the library linking section with:
const vulkan_path = "C:\\VulkanSDK\\1.3.280.0\\Lib";
const glfw_path = "C:\\path\\to\\glfw\\lib-mingw-w64";

exe.addLibraryPath(vulkan_path);
exe.addLibraryPath(glfw_path);
exe.linkSystemLibrary("vulkan-1");
exe.linkSystemLibrary("glfw3");
```

### Method 3: Copy Libraries to Project

1. Copy `vulkan-1.lib` from Vulkan SDK to `libs/` folder
2. Copy `glfw3.lib` from GLFW to `libs/` folder
3. Update build.zig:

```zig
// In build.zig, replace the library linking section with:
exe.addLibraryPath("libs");
exe.linkSystemLibrary("vulkan-1");
exe.linkSystemLibrary("glfw3");
```

## Compilation

1. Compile shaders to SPIR-V:
```bash
# If glslc is in PATH (comes with Vulkan SDK)
glslc src/triangle.vert -o src/triangle.vert.spv
glslc src/triangle.frag -o src/triangle.frag.spv
```

2. Build the application:
```bash
zig build run
```

## Implementation

The application includes:
- Complete Vulkan initialization sequence
- Window creation with GLFW
- Physical and logical device setup
- Swap chain creation
- Graphics pipeline with vertex/fragment shaders
- Command buffer recording and submission
- Proper synchronization with semaphores and fences
- Main render loop

## Triangle Details

- **3 vertices** forming a triangle
- **Vertex positions**: Hardcoded in vertex shader
- **Colors**: Red, Green, Blue (interpolated across faces)
- **Rendering**: Direct to screen with Vulkan pipeline

## Shaders

### Vertex Shader (`triangle.vert`)
```glsl
#version 450

vec2 positions[3] = vec2[](
    vec2(0.0, -0.5),  // Bottom center
    vec2(0.5, 0.5),   // Bottom right  
    vec2(-0.5, 0.5)   // Bottom left
);

void main() {
    gl_Position = vec4(positions[gl_VertexIndex], 0.0, 1.0);
}
```

### Fragment Shader (`triangle.frag`)
```glsl
#version 450

layout(location = 0) out vec3 fragColor;

vec3 colors[3] = vec3[](
    vec3(1.0, 0.0, 0.0), // Red
    vec3(0.0, 1.0, 0.0), // Green
    vec3(0.0, 0.0, 1.0)  // Blue
);

void main() {
    fragColor = colors[gl_VertexIndex];
}
```

## Troubleshooting

### "unable to find dynamic system library"
- Verify Vulkan SDK is installed and in PATH
- Verify GLFW is installed and in PATH  
- Try Method 2 or 3 with explicit library paths

### Build succeeds but runtime errors
- Check GPU supports Vulkan
- Update graphics drivers
- Verify shader files are compiled to SPIR-V

### Window doesn't appear
- Check GLFW initialization
- Verify surface creation
- Check device compatibility

## Next Steps

Once the basic triangle is working:
1. Add vertex buffer for dynamic geometry
2. Implement uniform buffers for transformations
3. Add texture mapping
4. Implement proper error handling
5. Add multiple render passes
6. Implement proper cleanup and resource management