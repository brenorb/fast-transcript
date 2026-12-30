// ABI boundary for the three Parakeet ONNX graphs. No pointers into Blood
// survive a call. One CLI process owns one model and up to eight independent
// lanes.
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
  // Encoder output is [1, channels, time]. The two recurrent inputs
  // are [layers, batch, hidden]. Keep committed state by stable lane ID,
  // even when finished lanes disappear from the next joint invocation.
  struct Lane {
    Values encoded;
    size_t stride, frames, slot = 0;
    std::vector<float> state[2];
  };
  std::vector<Lane> lanes;
  Values candidate;
  size_t lastBatch = 0, width = 0;
  int64_t layers = 0, hidden = 0;
  std::vector<float> frame, packed[2];
  std::vector<int32_t> tokens, lengths;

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

  int64_t encode(const uint8_t *pcm, size_t bytes, size_t id) {
    if (id == 0) {
      lanes.clear();
      candidate.clear();
      lastBatch = 0;
      auto dims =
          joint.GetInputTypeInfo(3).GetTensorTypeAndShapeInfo().GetShape();
      if (dims.size() != 3 || dims[0] <= 0 || dims[2] <= 0)
        throw std::runtime_error("incompatible decoder");
      layers = dims[0];
      hidden = dims[2];
    }
    if (id != lanes.size() || id >= 8)
      throw std::runtime_error("invalid lane");
    auto &lane = lanes.emplace_back();
    auto &encoded = lane.encoded;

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
    lane.frames = *encoded[1].GetTensorData<int64_t>();
    lane.stride = shape[2];
    if (lane.frames > lane.stride || shape[1] <= 0 ||
        (id && size_t(shape[1]) != width))
      throw std::runtime_error("invalid encoded shape");
    width = shape[1];
    for (auto &state : lane.state)
      state.resize(layers * hidden);
    return lane.frames;
  }

  void step(const uint64_t *times, const int32_t *prev, const uint8_t *accept,
            float *scores, size_t count) {
    size_t active[8];
    int64_t b = 0;
    for (size_t id = 0; id < lanes.size(); ++id)
      if (times[id] < lanes[id].frames)
        active[b++] = id;
    if (!b)
      throw std::runtime_error("empty decoder batch");

    tokens.resize(b);
    lengths.resize(b, 1);
    frame.resize(b * width);
    for (auto &buf : packed)
      buf.resize(layers * b * hidden);
    for (int64_t i = 0; i < b; ++i) {
      auto id = active[i];
      auto &lane = lanes[id];
      tokens[i] = prev[id];
      auto src = lane.encoded[0].GetTensorData<float>();
      for (size_t k = 0; k < width; ++k)
        frame[i * width + k] = src[k * lane.stride + times[id]];
      for (size_t j = 0; j < 2; ++j) {
        for (int64_t layer = 0; layer < layers; ++layer) {
          auto state = lane.state[j].data() + layer * hidden;
          // A blank discards this lane's proposed state only.
          if (accept[id]) {
            auto next = candidate.at(j + 1).GetTensorData<float>();
            std::copy_n(next + (layer * lastBatch + lane.slot) * hidden, hidden,
                        state);
          }
          std::copy_n(state, hidden,
                      packed[j].data() + (layer * b + i) * hidden);
        }
      }
      lane.slot = i;
    }
    Tensor input[] = {
        tensor(frame.data(), frame.size(), {b, int64_t(width), 1}),
        tensor(tokens.data(), b, {b, 1}), tensor(lengths.data(), b, {b}),
        tensor(packed[0].data(), packed[0].size(), {layers, b, hidden}),
        tensor(packed[1].data(), packed[1].size(), {layers, b, hidden})};
    const char *in[] = {"encoder_outputs", "targets", "target_length",
                        "input_states_1", "input_states_2"};
    const char *out[] = {"outputs", "output_states_1", "output_states_2"};
    candidate = joint.Run({}, in, input, 5, out, 3);
    lastBatch = b;
    for (size_t j : {1, 2})
      if (candidate[j].GetTensorTypeAndShapeInfo().GetShape() !=
          std::vector<int64_t>{layers, b, hidden})
        throw std::runtime_error("invalid recurrent state");
    if (candidate[0].GetTensorTypeAndShapeInfo().GetElementCount() !=
        b * (count + 5))
      throw std::runtime_error("TDT logits and vocabulary disagree");
    for (int64_t i = 0; i < b; ++i)
      std::copy_n(candidate[0].GetTensorData<float>() + i * (count + 5), count,
                  scores + active[i] * count);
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
extern "C" int64_t ft_encode(const uint8_t *pcm, size_t n, uint64_t id) {
  return checked([&] { return model->encode(pcm, n, id); });
}
extern "C" int64_t ft_step(const uint64_t *times, size_t n, const int32_t *prev,
                           size_t np, const uint8_t *accept, size_t na,
                           float *scores, size_t ns) {
  return checked([&] {
    if (!n || n != model->lanes.size() || n != np || n != na || ns != n * 8193)
      throw std::runtime_error("invalid decoder buffer sizes");
    model->step(times, prev, accept, scores, ns / n);
    return 0;
  });
}
extern "C" void ft_close() { model.reset(); }
