#import <CoreML/CoreML.h>
#include <cstring>

// One stack per isolated benchmark process. Only the MLX worker calls it.
static MLModel *models[6];

extern "C" int prepare(const char *directory) {
    @autoreleasepool {
        NSURL *root = [NSURL fileURLWithPath:@(directory) isDirectory:YES];
        MLModelConfiguration *config = [MLModelConfiguration new];
        config.computeUnits = MLComputeUnitsCPUAndGPU;
        dispatch_apply(6, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(size_t i) {
            @autoreleasepool {
                NSString *name = [NSString stringWithFormat:@"linear-4-%zu.mlmodelc", i * 4];
                NSURL *url = [root URLByAppendingPathComponent:name];
                NSError *error = nil;
                models[i] = [MLModel modelWithContentsOfURL:url configuration:config error:&error];
                if (!models[i]) NSLog(@"%@", error);
            }
        });
        for (auto &model : models) if (!model) return 1;
        return 0;
    }
}

static MLMultiArray *wrap(void *data, NSArray *shape, NSArray *strides) {
    return [[MLMultiArray alloc] initWithDataPointer:data shape:shape
        dataType:MLMultiArrayDataTypeFloat16 strides:strides
        deallocator:^(void *) {} error:nullptr];
}

extern "C" int project(void *input, void *mask, void *output) {
    @autoreleasepool {
        NSArray *shape = @[@4,@376,@1024], *strides = @[@385024,@1024,@1];
        MLMultiArray *x = wrap(input, shape, strides);
        MLMultiArray *valid = wrap(mask, @[@4,@1,@1,@376], @[@376,@376,@376,@1]);
        if (!x || !valid) return 1;
        for (MLModel *model : models) {
            @autoreleasepool {
                NSError *error = nil;
                id<MLFeatureProvider> args = [[MLDictionaryFeatureProvider alloc]
                    initWithDictionary:@{@"x":x, @"valid":valid} error:&error];
                if (!args) return 2;
                id<MLFeatureProvider> result = [model predictionFromFeatures:args error:&error];
                x = [result featureValueForName:@"features"].multiArrayValue;
                if (!x || x.dataType!=MLMultiArrayDataTypeFloat16 || ![x.shape isEqual:shape]) return 3;
            }
        }
        if (![x.strides isEqual:strides]) return 4;
        constexpr size_t count = 4 * 376 * 1024 * sizeof(uint16_t);
        __block bool copied = false;
        [x getBytesWithHandler:^(const void *bytes, NSInteger size) {
            if (size >= NSInteger(count)) {
                std::memcpy(output, bytes, count);
                copied = true;
            }
        }];
        return copied ? 0 : 5;
    }
}
