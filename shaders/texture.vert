#version 450

layout(location = 0) in vec2 inPosition;
layout(location = 1) in vec2 inTexCoord;

layout(location = 0) out vec2 fragTexCoord;

// Push constant for time-based animation
layout(push_constant) uniform PushConstants {
    float time;
    float aspectRatio;  // texture width / height
    float windowAspect; // window width / height
} pc;

void main() {
    // Calculate rotation angle based on time
    float angle = pc.time * 0.5; // Rotate slowly (0.5 radians per second)
    
    // 3D rotation matrices
    float cosY = cos(angle);
    float sinY = sin(angle);
    
    // Rotate around Y axis for 3D effect
    mat4 rotationY = mat4(
        cosY,  0.0, sinY, 0.0,
        0.0,   1.0, 0.0,  0.0,
        -sinY, 0.0, cosY, 0.0,
        0.0,   0.0, 0.0,  1.0
    );
    
    // Add slight rotation around X axis for more 3D effect
    float angleX = sin(angle * 0.5) * 0.2; // Subtle tilt
    float cosX = cos(angleX);
    float sinX = sin(angleX);
    
    mat4 rotationX = mat4(
        1.0, 0.0,   0.0,  0.0,
        0.0, cosX, -sinX, 0.0,
        0.0, sinX,  cosX, 0.0,
        0.0, 0.0,   0.0,  1.0
    );
    
    // Perspective projection matrix
    float fov = 1.5; // Field of view
    mat4 perspective = mat4(
        fov, 0.0, 0.0, 0.0,
        0.0, fov, 0.0, 0.0,
        0.0, 0.0, 1.0, 0.0,
        0.0, 0.0, 0.5, 1.0  // Move back in Z
    );
    
    // Scale to preserve original image aspect ratio
    vec2 scale;
    if (pc.aspectRatio > pc.windowAspect) {
        // Image is wider than window
        scale = vec2(pc.windowAspect / pc.aspectRatio, 1.0);
    } else {
        // Image is taller than window
        scale = vec2(1.0, pc.aspectRatio / pc.windowAspect);
    }
    
    // Apply scaling to preserve aspect ratio
    vec4 pos = vec4(inPosition * scale * 0.8, 0.0, 1.0); // 0.8 to make it slightly smaller
    
    // Apply 3D transformations
    pos = perspective * rotationX * rotationY * pos;
    
    gl_Position = pos;
    fragTexCoord = inTexCoord;
}
