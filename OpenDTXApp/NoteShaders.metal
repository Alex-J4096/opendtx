#include <metal_stdlib>
using namespace metal;

struct NoteInstance {
    float2 center;
    float2 size;
    float4 color;
};

struct NoteVertexOut {
    float4 position [[position]];
    float4 color;
};

vertex NoteVertexOut noteVertex(
    uint vertexID [[vertex_id]],
    uint instanceID [[instance_id]],
    constant float2 *quad [[buffer(0)]],
    constant NoteInstance *instances [[buffer(1)]]) {
    NoteInstance instance = instances[instanceID];
    float2 position = instance.center + quad[vertexID] * instance.size;

    NoteVertexOut output;
    output.position = float4(position, 0.0, 1.0);
    output.color = instance.color;
    return output;
}

fragment float4 noteFragment(NoteVertexOut input [[stage_in]]) {
    return input.color;
}
