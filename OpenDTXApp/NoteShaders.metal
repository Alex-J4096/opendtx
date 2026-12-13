#include <metal_stdlib>
using namespace metal;

struct NoteInstance {
    float2 center;
    float2 size;
    float4 color;
    float4 uv;
};

struct NoteVertexOut {
    float4 position [[position]];
    float4 color;
    float4 uv;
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
    float2 corner = quad[vertexID] * float2(0.5, -0.5) + 0.5;
    output.uv = float4(instance.uv.xy + corner * instance.uv.zw, instance.uv.zw);
    return output;
}

fragment float4 noteFragment(NoteVertexOut input [[stage_in]],
                             texture2d<float> atlas [[texture(0)]]) {
    constexpr sampler linearSampler(coord::pixel, filter::linear);
    float4 color = float4(input.color.rgb * input.color.a, input.color.a);
    if (input.uv.z > 0 && !is_null_texture(atlas)) {
        color *= atlas.sample(linearSampler, input.uv.xy);
    }
    return color;
}
