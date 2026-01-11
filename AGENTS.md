# AGENTS.md

This file contains guidelines and commands for agentic coding agents working in this Zig project.

## Build Commands

### Core Commands
- `zig build` - Build the project (default: install step)
- `zig build run` - Build and run the executable
- `zig build test` - Run all tests (both module and executable tests)
- `zig build install` - Install build artifacts to zig-out/

### Testing Commands
- `zig test src/main.zig` - Run tests in main.zig only
- `zig test src/root.zig` - Run tests in root.zig only
- `zig build test` - Run all tests via build system
- `zig test --fuzz` - Run tests with fuzzing enabled

### Development Commands
- `zig fmt` - Format all Zig source files
- `zig fmt src/` - Format files in src directory only
- `zig build-exe src/main.zig` - Direct compilation without build system
- `zig run src/main.zig` - Run main.zig directly

## Project Structure

```
learn01/
├── build.zig          # Build configuration
├── build.zig.zon      # Package metadata and dependencies
├── src/
│   ├── main.zig       # Executable entry point with main() function
│   └── root.zig       # Library module root (exposed as "learn01")
└── zig-out/           # Build output directory
```

## Code Style Guidelines

### General Conventions
- Use 4-space indentation (Zig standard)
- Prefer snake_case for variable and function names
- Use PascalCase for struct/enum/union types
- Keep lines under 100 characters when possible
- Use `const` by default, only use `var` when mutability is required

### Import Organization
- Standard library imports first: `const std = @import("std");`
- Local module imports second: `const learn01 = @import("learn01");`
- Group related imports together
- No blank lines between import groups unless for clarity

### Function and Type Definitions
- Use explicit return types: `pub fn add(a: i32, b: i32) i32`
- Mark public functions with `pub`
- Use `!void` for functions that can fail but don't return values
- Prefer error unions over try-catch patterns when appropriate

### Error Handling
- Use `try` for simple error propagation
- Use `catch` for specific error handling
- Use `defer` for cleanup operations
- Always handle allocation errors with proper error propagation

### Memory Management
- Use `defer allocator.free(arr)` for heap allocations
- Prefer stack allocation when possible
- Use `std.testing.allocator` in tests
- Always pair alloc/free calls correctly

### Testing Patterns
- Use `test` blocks for unit tests
- Name tests descriptively: `test "basic add functionality"`
- Use `std.testing.expect` for assertions
- Use `std.testing.allocator` for memory leak detection
- Include fuzz tests for input validation: `test "fuzz example"`

### Module Organization
- Separate library code (root.zig) from executable code (main.zig)
- Expose public API from root.zig
- Keep main.zig focused on application entry point
- Use nested structs for related functionality

### Documentation
- Use doc comments (`//!`) for module-level documentation
- Use regular comments for implementation details
- Document public functions and types
- Include usage examples in doc comments when helpful

## Build System Notes

- This project uses Zig's build system with separate modules for library and executable
- The "learn01" module is exposed for import by consumers
- Tests are configured for both the library module and executable module
- Standard target and optimization options are supported

## Development Workflow

1. Make changes to source files
2. Run `zig build test` to verify all tests pass
3. Run `zig fmt` to format code
4. Use `zig build run` to test the application
5. Check for memory leaks using `std.testing.allocator` in tests

## Common Patterns

### Struct Initialization
```zig
const User = struct {
    id: u64,
    power: i32,
    
    fn init(id: u64, power: i32) User {
        return User{
            .id = id,
            .power = power,
        };
    }
};
```

### Error Handling with Allocation
```zig
var gpa = std.heap.GeneralPurposeAllocator(.{}){};
const allocator = gpa.allocator();
var arr = try allocator.alloc(usize, count);
defer allocator.free(arr);
```

### Testing with Memory Safety
```zig
test "allocation test" {
    const gpa = std.testing.allocator;
    var list = std.ArrayList(i32).init(gpa);
    defer list.deinit();
    // test code here
}
```