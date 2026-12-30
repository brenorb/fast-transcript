// One resident Metal decoder per local Ultra worker. Only the cursors cross
// the CPU/GPU boundary while decoding, once every 16 joint evaluations.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <algorithm>
#include <array>
#include <stdexcept>

namespace {
using Buffer = id<MTLBuffer>;
using Pipeline = id<MTLComputePipelineState>;
using Commands = id<MTLComputeCommandEncoder>;
constexpr unsigned H = 640, blank = 8192, logits = 8198;
struct Cursor { unsigned frame, limit, token, count; };

struct Decoder {
    unsigned lanes;
    id<MTLDevice> gpu;
    id<MTLCommandQueue> queue;
    Pipeline linear, embed, lstm, join, choose;
    Buffer embedding, state, hidden, cell, x, gates, prediction, scores;
    std::array<Buffer,4> weights, biases;
    static constexpr unsigned rows[] = {4*H,4*H,H,logits};
    static constexpr unsigned width[] = {2*H,2*H,H,H};

    Buffer buffer(size_t bytes, const void *data = nullptr) {
        Buffer buf = [gpu newBufferWithLength:bytes options:MTLResourceStorageModeShared];
        if (!buf) throw std::runtime_error("cannot allocate Ultra Metal buffer");
        if (data) memcpy(buf.contents, data, bytes);
        return buf;
    }

    Decoder(unsigned n, const char *source, const void **parameters): lanes(n) {
        if (!n || n>8) throw std::runtime_error("invalid Ultra lane count");
        gpu = MTLCreateSystemDefaultDevice();
        queue = [gpu newCommandQueue];
        if (!queue) throw std::runtime_error("Ultra requires Apple Metal");
        NSError *error = nil;
        NSString *code = [NSString stringWithFormat:@"#define LANES %u\n%s", n, source];
        // Fast math can destabilize the recurrent gates and leave a lane
        // predicting the same token for the rest of the recording.
        MTLCompileOptions *options = [MTLCompileOptions new];
        options.mathMode = MTLMathModeSafe;
        options.mathFloatingPointFunctions = MTLMathFloatingPointFunctionsPrecise;
        auto library = [gpu newLibraryWithSource:code options:options error:&error];
        if (!library) throw std::runtime_error(error.localizedDescription.UTF8String);
        auto pipeline = [&](NSString *name) -> Pipeline {
            NSError *err = nil;
            auto fn = [library newFunctionWithName:name];
            if (!fn) throw std::runtime_error("missing Ultra Metal kernel");
            auto p = [gpu newComputePipelineStateWithFunction:fn error:&err];
            if (!p) throw std::runtime_error(err.localizedDescription.UTF8String);
            if (p.threadExecutionWidth != 32 || p.maxTotalThreadsPerThreadgroup < 256)
                throw std::runtime_error("unsupported Metal SIMD width or group size");
            return p;
        };
        linear = pipeline(@"shared_linear");
        embed = pipeline(@"embed");
        lstm = pipeline(@"lstm");
        join = pipeline(@"join_frame");
        choose = pipeline(@"choose");
        embedding = buffer(2*(blank+1)*H, parameters[0]);
        for (int i=0;i<4;i++) {
            weights[i] = buffer(2*rows[i]*width[i], parameters[1+2*i]);
            biases[i] = buffer(2*rows[i], parameters[2+2*i]);
        }
        state = buffer(sizeof(Cursor)*n);
        hidden = buffer(4*n*H);
        cell = buffer(4*n*H);
        x = buffer(4*n*H);
        gates = buffer(8*n*H);
        prediction = buffer(2*n*H);
        scores = buffer(2*n*logits);
    }

    static void dispatch(Commands cmd, Pipeline p, unsigned count,
                         std::initializer_list<Buffer> buffers,
                         std::initializer_list<unsigned> scalars = {}, unsigned group=128) {
        [cmd setComputePipelineState:p];
        unsigned i=0;
        for (auto b:buffers) [cmd setBuffer:b offset:0 atIndex:i++];
        for (unsigned v:scalars) [cmd setBytes:&v length:sizeof(v) atIndex:i++];
        [cmd dispatchThreads:MTLSizeMake(count,1,1) threadsPerThreadgroup:MTLSizeMake(group,1,1)];
    }

    void step(Commands cmd, Buffer encoded, unsigned frames, Buffer trace, unsigned capacity) {
        auto project = [&](unsigned i, Buffer out) {
            dispatch(cmd,linear,rows[i]*32,{x,weights[i],biases[i],out},{width[i],rows[i]});
        };
        dispatch(cmd,embed,lanes*H,{state,embedding,hidden,x});
        for (unsigned i=0;i<2;i++) {
            project(i,gates);
            dispatch(cmd,lstm,lanes*H,{state,gates,hidden,cell,x},{i});
        }
        project(2,prediction);
        dispatch(cmd,join,lanes*H,{state,encoded,prediction,x},{frames});
        project(3,scores);
        dispatch(cmd,choose,lanes*256,{state,scores,trace},{capacity},256);
    }

    int run(const void *features, unsigned batch, unsigned frames, const unsigned *limits,
            unsigned *out, unsigned *counts) {
        if (!batch || batch>lanes || !frames || frames>388)
            throw std::runtime_error("invalid Ultra encoder dimensions");
        auto *cursor = static_cast<Cursor *>(state.contents);
        for (unsigned i=0;i<lanes;i++) {
            if (i<batch && (!limits[i] || limits[i]>frames))
                throw std::runtime_error("invalid Ultra frame count");
            cursor[i] = {0,i<batch ? limits[i] : 0,blank,0};
        }
        memset(hidden.contents,0,hidden.length);
        memset(cell.contents,0,cell.length);
        auto encoded = buffer(2*lanes*frames*H);
        memcpy(encoded.contents,features,2*batch*frames*H);
        unsigned capacity = 10*frames;
        auto trace = buffer(lanes*capacity*2*sizeof(unsigned));
        int calls = 0;
        for (;;) {
            @autoreleasepool {
                auto commands = [queue commandBuffer];
                auto cmd = [commands computeCommandEncoder];
                for (int i=0;i<16;i++) step(cmd,encoded,frames,trace,capacity);
                [cmd endEncoding];
                [commands commit];
                [commands waitUntilCompleted];
                if (commands.status != MTLCommandBufferStatusCompleted)
                    throw std::runtime_error("Ultra Metal command failed");
            }
            calls += 16;
            bool done = true;
            for (unsigned i=0;i<batch;i++) {
                if (cursor[i].frame>=limits[i]) continue;
                if (cursor[i].count>=10*limits[i] || calls>=int(capacity))
                    throw std::runtime_error("Ultra decoder stalled before end of audio");
                done = false;
            }
            if (done) break;
        }
        for (unsigned i=0;i<batch;i++) {
            counts[i] = cursor[i].count;
            unsigned offset = 2*i*capacity;
            memcpy(out+offset,static_cast<unsigned *>(trace.contents)+offset,
                   2*counts[i]*sizeof(unsigned));
        }
        return calls;
    }
};
}

// Parameters are contiguous FP16 arrays checked by ultra_lanes.py.
extern "C" void *ultra_create(unsigned n, const char *source, const void **parameters) {
    @autoreleasepool {
        try { return new Decoder(n,source,parameters); }
        catch (const std::exception &e) { fprintf(stderr,"%s\n",e.what()); return nullptr; }
    }
}

extern "C" void ultra_free(Decoder *d) { delete d; }

extern "C" int ultra_decode(Decoder *d, const void *features, unsigned batch, unsigned frames,
                            const unsigned *limits, unsigned *out, unsigned *counts) {
    @autoreleasepool {
        try { return d->run(features,batch,frames,limits,out,counts); }
        catch (const std::exception &e) { fprintf(stderr,"%s\n",e.what()); return -1; }
    }
}
