// Ultra FP16 TDT decoder. Each SIMD group owns one output row. A thread
// loads four weights, then applies that same register to all lane inputs.
// LANES is a compile-time constant in [1,8]. FP32 sums, FP16 boundaries.
#include <metal_stdlib>
using namespace metal;

constant uint H = 640;
constant uint BLANK = 8192;
constant uint LOGITS = 8198;
struct Cursor { uint frame, limit, token, count; };

kernel void shared_linear(device const half4 *x, device const half4 *weights,
                          device const half *bias, device half *out,
                          constant uint &width, constant uint &rows,
                          uint tid [[thread_position_in_grid]],
                          uint simd_lane [[thread_index_in_simdgroup]]) {
    uint row = tid / 32;
    if (row >= rows) return;
    float acc[LANES] = {};
    uint stride = width / 4;
    for (uint k = simd_lane; k < stride; k += 32) {
        float4 w = float4(weights[row * stride + k]);
        #pragma unroll
        for (uint b = 0; b < LANES; ++b)
            acc[b] += dot(w, float4(x[b * stride + k]));
    }
    #pragma unroll
    for (uint b = 0; b < LANES; ++b) {
        float sum = simd_sum(acc[b]);
        if (simd_lane == 0) out[b * rows + row] = half(sum + float(bias[row]));
    }
}

kernel void embed(device const Cursor *state, device const half *embedding,
                  device const half *hidden, device half *input,
                  uint i [[thread_position_in_grid]]) {
    uint b = i / H, k = i % H;
    input[b*2*H+k] = embedding[state[b].token*H+k];
    input[b*2*H+H+k] = hidden[i];
}

// State advances only on a nonblank emission, except the initial start
// symbol (a blank). The second layer consumes the first layer's new h.
kernel void lstm(device const Cursor *state, device const half *gates,
                 device half *hidden, device half *cell, device half *input,
                 constant uint &layer, uint i [[thread_position_in_grid]]) {
    uint b = i / H, k = i % H;
    uint j = layer*LANES*H + i;
    Cursor s = state[b];
    if (s.frame < s.limit && (s.count == 0 || s.token != BLANK)) {
        device const half *g = gates + b*4*H+k;
        half3 f = half3(1.0f / (1.0f + exp(-float3(g[0], g[H], g[3*H]))));
        half c = f.y * cell[j] + f.x * half(tanh(float(g[2*H])));
        cell[j] = c;
        hidden[j] = f.z * half(tanh(float(c)));
    }
    if (layer == 0) {
        input[b*2*H+k] = hidden[i];
        input[b*2*H+H+k] = hidden[LANES*H+i];
    } else {
        input[i] = hidden[j];
    }
}

kernel void join_frame(device const Cursor *state, device const half *encoded,
                       device const half *prediction, device half *input,
                       constant uint &frames, uint i [[thread_position_in_grid]]) {
    uint b = i / H;
    Cursor s = state[b];
    input[i] = s.frame < s.limit
        ? max(half(0), encoded[(b*frames+s.frame)*H+i%H] + prediction[i])
        : half(0);
}

// One group per lane. Match argmax's first-index tie break for both heads.
// Finished lanes never consume another frame or write another decision.
kernel void choose(device Cursor *state, device const half *scores, device uint2 *trace,
                   constant uint &capacity, uint b [[threadgroup_position_in_grid]],
                   uint t [[thread_position_in_threadgroup]]) {
    Cursor s = state[b];
    if (s.frame >= s.limit || s.count >= 10*s.limit) return;
    device const half *v = scores + b*LOGITS;
    float best = -INFINITY;
    uint token = BLANK;
    for (uint k=t; k<=BLANK; k+=256) {
        float x = float(v[k]);
        if (x > best) { best = x; token = k; }
    }
    threadgroup float values[8];
    threadgroup uint indices[8];
    float peak = simd_max(best);
    uint id = simd_min(best == peak ? token : UINT_MAX);
    if (t%32 == 0) { values[t/32] = peak; indices[t/32] = id; }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    if (t == 0) {
        for (uint j=0; j<8; j++) {
            if (values[j] > best || (values[j] == best && indices[j] < token)) {
                best = values[j]; token = indices[j];
            }
        }
        uint duration = 0;
        for (uint j=1; j<5; j++)
            if (v[BLANK+1+j] > v[BLANK+1+duration]) duration = j;
        if (token == BLANK && duration == 0) duration = 1;
        trace[b*capacity+s.count] = uint2(token,duration);
        state[b] = Cursor{s.frame+duration, s.limit, token, s.count+1};
    }
}
