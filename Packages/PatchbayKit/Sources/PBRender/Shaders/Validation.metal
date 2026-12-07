#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Pipeline check: proves .metal files in this package compile into the
// module's default.metallib and are reachable from SwiftUI's ShaderLibrary.
// Real shaders (rim light, dither, holographic sweep, DotField) land in M1.
[[ stitchable ]] half4 pbPassthrough(float2 position, half4 color) {
    return color;
}
