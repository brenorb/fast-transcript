// ABI boundary for the three Parakeet ONNX graphs. No pointers into Blood
// survive a call. One CLI process owns one model and one active chunk.
#include <dlfcn.h>
#define ORT_API_MANUAL_INIT
#include <algorithm>
#include <cstdio>
#include <memory>
#include <onnxruntime_cxx_api.h>
#include <string>
#include <vector>

namespace {
using Tensor = Ort::Value;
using Values = std::vector<Tensor>;
struct Runtime {
  Ort::Env env{ORT_LOGGING_LEVEL_ERROR, "fscript"};
  Ort::MemoryInfo cpu =
      Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
  Ort::Session pre{nullptr}, enc{nullptr}, joint{nullptr};
  Values encoded, state, next;
  std::vector<float> frame;
  size_t stride = 0, frames = 0;

  explicit Runtime(const std::string &path) {
    Ort::SessionOptions opt;
    opt.SetIntraOpNumThreads(1);
    pre = Ort::Session(env, (path + "/nemo128.onnx").c_str(), opt);
    joint = Ort::Session(env, (path + "/decoder_joint-model.int8.onnx").c_str(),
                         opt);
    opt.SetIntraOpNumThreads(10);
    enc = Ort::Session(env, (path + "/encoder-model.int8.onnx").c_str(), opt);
  }

  template <class T>
  Tensor tensor(T *p, size_t n, std::initializer_list<int64_t> shape) {
    return Tensor::CreateTensor<T>(cpu, p, n, shape.begin(), shape.size());
  }

  int64_t encode(const uint8_t *pcm, size_t bytes) {
    if (bytes % 2 || bytes == 0)
      throw std::runtime_error("invalid PCM length");
    std::vector<float> samples(4000 + bytes / 2); // 250 ms leading silence
    for (size_t i = 0; i < bytes; i += 2)
      samples[4000 + i / 2] = int16_t(pcm[i] | (pcm[i + 1] << 8)) / 32767.f;
    int64_t n = samples.size();
    Tensor audio[] = {tensor(samples.data(), n, {1, n}), tensor(&n, 1, {1})};
    const char *in[] = {"waveforms", "waveforms_lens"};
    const char *mel[] = {"features", "features_lens"};
    const char *sig[] = {"audio_signal", "length"};
    const char *out[] = {"outputs", "encoded_lengths"};
    auto features = pre.Run({}, in, audio, 2, mel, 2);
    encoded = enc.Run({}, sig, features.data(), 2, out, 2);
    auto shape = encoded[0].GetTensorTypeAndShapeInfo().GetShape();
    if (shape.size() != 3 || shape[0] != 1 ||
        encoded[1].GetTensorTypeAndShapeInfo().GetElementCount() != 1)
      throw std::runtime_error("incompatible encoder");
    frames = *encoded[1].GetTensorData<int64_t>();
    stride = shape[2];
    if (frames > stride)
      throw std::runtime_error("invalid encoded length");
    frame.resize(shape[1]);
    state.clear();
    next.clear();
    for (int i : {3, 4}) {
      auto dims =
          joint.GetInputTypeInfo(i).GetTensorTypeAndShapeInfo().GetShape();
      if (dims.size() != 3 || dims[0] <= 0 || dims[2] <= 0)
        throw std::runtime_error("incompatible decoder");
      dims[1] = 1;
      auto t = Tensor::CreateTensor<float>(Ort::AllocatorWithDefaultOptions{},
                                           dims.data(), 3);
      std::fill_n(t.GetTensorMutableData<float>(),
                  t.GetTensorTypeAndShapeInfo().GetElementCount(), 0.f);
      state.push_back(std::move(t));
    }
    return frames;
  }

  void step(size_t t, int32_t prev, bool accept, float *logits, size_t count) {
    if (t >= frames)
      throw std::runtime_error("invalid frame index");
    if (accept)
      state = std::move(next);
    const float *src = encoded[0].GetTensorData<float>();
    for (size_t i = 0; i < frame.size(); ++i)
      frame[i] = src[i * stride + t];
    int32_t one = 1;
    Tensor input[] = {
        tensor(frame.data(), frame.size(), {1, int64_t(frame.size()), 1}),
        tensor(&prev, 1, {1, 1}), tensor(&one, 1, {1}), std::move(state.at(0)),
        std::move(state.at(1))};
    const char *in[] = {"encoder_outputs", "targets", "target_length",
                        "input_states_1", "input_states_2"};
    const char *out[] = {"outputs", "output_states_1", "output_states_2"};
    auto result = joint.Run({}, in, input, 5, out, 3);
    state[0] = std::move(input[3]);
    state[1] = std::move(input[4]);
    next.clear();
    next.push_back(std::move(result[1]));
    next.push_back(std::move(result[2]));
    if (result[0].GetTensorTypeAndShapeInfo().GetElementCount() != count + 5)
      throw std::runtime_error("TDT logits and vocabulary disagree");
    std::copy_n(result[0].GetTensorData<float>(), count, logits);
  }
};
std::unique_ptr<Runtime> model;
template <typename F> int64_t checked(F f) noexcept {
  try {
    return f();
  } catch (const std::exception &e) {
    std::fprintf(stderr, "ONNX: %s\n", e.what());
    return -1;
  }
}
} // namespace
extern "C" int64_t ft_load(const char *path, size_t n) {
  return checked([&] {
    static void *lib =
        dlopen("@executable_path/lib/libonnxruntime.1.24.2.dylib",
               RTLD_NOW | RTLD_LOCAL);
    if (!lib)
      throw std::runtime_error(
          "cannot open lib/libonnxruntime.1.24.2.dylib next to fscript");
    auto base =
        reinterpret_cast<decltype(&OrtGetApiBase)>(dlsym(lib, "OrtGetApiBase"));
    if (!base)
      throw std::runtime_error("missing OrtGetApiBase");
    auto api = base()->GetApi(ORT_API_VERSION);
    if (!api)
      throw std::runtime_error("incompatible ONNX runtime");
    Ort::InitApi(api);
    model = std::make_unique<Runtime>(std::string(path, n));
    return 0;
  });
}
extern "C" int64_t ft_encode(const uint8_t *pcm, size_t n) {
  return checked([&] { return model->encode(pcm, n); });
}
extern "C" int64_t ft_step(uint64_t t, int32_t prev, bool accept, float *scores,
                           size_t n) {
  return checked([&] {
    model->step(t, prev, accept, scores, n);
    return 0;
  });
}
extern "C" void ft_close() { model.reset(); }
