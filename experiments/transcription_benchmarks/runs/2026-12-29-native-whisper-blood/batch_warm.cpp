// Isolated experiment adapting the Fast Transcript Blood ONNX greedy decoder.
// Encoder per part; pack independent recurrent decoder lanes into one joint call.
#include <onnxruntime_cxx_api.h>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <fstream>
#include <iostream>
#include <numeric>
#include <vector>
#include <string>
#include <stdexcept>
using Clock=std::chrono::steady_clock;
static double elapsed(Clock::time_point t){return std::chrono::duration<double>(Clock::now()-t).count();}
using T=Ort::Value;
constexpr int V=8193, BLANK=8192, SCORES=8198, WIDTH=1024, H=640, LAYERS=2;
struct Lane{std::vector<float> enc,h=std::vector<float>(LAYERS*H,0),c=h; int64_t stride=0,frames=0,t=0; int32_t prev=BLANK; int emitted=0; std::vector<int> tokens;std::vector<int64_t> times;};
struct Run{
 Ort::Env env{ORT_LOGGING_LEVEL_ERROR,"fscript-batch"}; Ort::MemoryInfo cpu=Ort::MemoryInfo::CreateCpu(OrtArenaAllocator,OrtMemTypeDefault);Ort::Session pre{nullptr},enc{nullptr},joint{nullptr};
 long calls=0,lane_steps=0;double encode_s=0,decode_s=0;
 Run(const std::string &p){Ort::SessionOptions o;o.SetIntraOpNumThreads(1);pre=Ort::Session(env,(p+"/nemo128.onnx").c_str(),o);joint=Ort::Session(env,(p+"/decoder_joint-model.int8.onnx").c_str(),o);o.SetIntraOpNumThreads(10);enc=Ort::Session(env,(p+"/encoder-model.int8.onnx").c_str(),o);}
 template<typename A>T tensor(A* p,size_t n,std::initializer_list<int64_t> dims){return T::CreateTensor<A>(cpu,p,n,dims.begin(),dims.size());}
 Lane encode(const std::string &p){auto start=Clock::now();std::ifstream f(p,std::ios::binary|std::ios::ate);if(!f)throw std::runtime_error("missing PCM");auto nb=f.tellg();if(nb<=0||nb%2)throw std::runtime_error("bad PCM");f.seekg(0);std::vector<int16_t> pcm(size_t(nb)/2);f.read(reinterpret_cast<char*>(pcm.data()),nb);if(!f)throw std::runtime_error("short read");std::vector<float> samples(4000+pcm.size(),0);for(size_t i=0;i<pcm.size();i++)samples[4000+i]=pcm[i]/32767.f;int64_t n=samples.size();T audio[]={tensor(samples.data(),n,{1,n}),tensor(&n,1,{1})};const char* pi[]={"waveforms","waveforms_lens"};const char* po[]={"features","features_lens"};const char* ei[]={"audio_signal","length"};const char* eo[]={"outputs","encoded_lengths"};auto x=pre.Run({},pi,audio,2,po,2);auto y=enc.Run({},ei,x.data(),2,eo,2);auto s=y[0].GetTensorTypeAndShapeInfo().GetShape();Lane l; if(s.size()!=3||s[0]!=1||s[1]!=WIDTH)throw std::runtime_error("bad enc shape");l.stride=s[2];l.frames=*y[1].GetTensorData<int64_t>();if(l.frames<=0||l.frames>l.stride)throw std::runtime_error("length");auto a=y[0].GetTensorData<float>();l.enc.assign(a,a+WIDTH*l.stride);encode_s+=elapsed(start);return l;}
 void decode(std::vector<Lane>& lanes){auto start=Clock::now();while(true){std::vector<size_t> active;for(size_t i=0;i<lanes.size();i++)if(lanes[i].t<lanes[i].frames)active.push_back(i);const int64_t b=active.size();if(!b)break;std::vector<float> frame(b*WIDTH),h(LAYERS*b*H),c(h.size());std::vector<int32_t> prev(b),length(b,1);for(int64_t i=0;i<b;i++){auto &l=lanes[active[i]];for(int k=0;k<WIDTH;k++)frame[i*WIDTH+k]=l.enc[k*l.stride+l.t];prev[i]=l.prev;for(int layer=0;layer<LAYERS;layer++){std::copy_n(l.h.data()+layer*H,H,h.data()+(layer*b+i)*H);std::copy_n(l.c.data()+layer*H,H,c.data()+(layer*b+i)*H);}}
 T in[]={tensor(frame.data(),frame.size(),{b,WIDTH,1}),tensor(prev.data(),prev.size(),{b,1}),tensor(length.data(),length.size(),{b}),tensor(h.data(),h.size(),{LAYERS,b,H}),tensor(c.data(),c.size(),{LAYERS,b,H})}; const char* ni[]={"encoder_outputs","targets","target_length","input_states_1","input_states_2"};const char* no[]={"outputs","output_states_1","output_states_2"};auto result=joint.Run({},ni,in,5,no,3);calls++;lane_steps+=b;if(result[0].GetTensorTypeAndShapeInfo().GetElementCount()!=size_t(b*SCORES)||result[1].GetTensorTypeAndShapeInfo().GetElementCount()!=h.size()||result[2].GetTensorTypeAndShapeInfo().GetElementCount()!=c.size())throw std::runtime_error("joint batch shape mismatch");auto logits=result[0].GetTensorData<float>();auto nh=result[1].GetTensorData<float>();auto nc=result[2].GetTensorData<float>();for(int64_t i=0;i<b;i++){auto &l=lanes[active[i]];int token=0;for(int k=1;k<V;k++)if(logits[i*SCORES+k]>=logits[i*SCORES+token])token=k;if(token!=BLANK){l.tokens.push_back(token);l.times.push_back(l.t);l.prev=token;l.emitted++;for(int layer=0;layer<LAYERS;layer++){std::copy_n(nh+(layer*b+i)*H,H,l.h.data()+layer*H);std::copy_n(nc+(layer*b+i)*H,H,l.c.data()+layer*H);}}if(token==BLANK||l.emitted==10){l.t++;l.emitted=0;}}
 }decode_s+=elapsed(start);}
};
int main(int argc,char**argv){try{if(argc<4)throw std::runtime_error("model-dir lanes pcm...");int b=std::stoi(argv[2]);if(b<1||b>16)throw std::runtime_error("bad lanes");auto start=Clock::now();Run r(argv[1]);double load=elapsed(start);for(int pass=0;pass<2;pass++){r.calls=0;r.lane_steps=0;r.encode_s=0;r.decode_s=0;auto call_start=Clock::now();std::cout<<"{\"lanes\":"<<b<<",\"load_s\":"<<(pass?0.0:load)<<",\"parts\":[";for(int base=3;base<argc;base+=b){std::vector<Lane> lanes;for(int i=base;i<std::min(argc,base+b);i++)lanes.emplace_back(r.encode(argv[i]));r.decode(lanes);for(size_t j=0;j<lanes.size();j++){if(base!=3||j)std::cout<<",";auto &l=lanes[j];std::cout<<"{\"frames\":"<<l.frames<<",\"tokens\":[";for(size_t k=0;k<l.tokens.size();k++){if(k)std::cout<<",";std::cout<<l.tokens[k];}std::cout<<"],\"times\":[";for(size_t k=0;k<l.times.size();k++){if(k)std::cout<<",";std::cout<<l.times[k];}std::cout<<"]}";}}
 std::cout<<"],\"encode_s\":"<<r.encode_s<<",\"decode_s\":"<<r.decode_s<<",\"joint_calls\":"<<r.calls<<",\"lane_steps\":"<<r.lane_steps<<",\"wall_s\":"<<elapsed(call_start)<<"}\n"<<std::flush;}return 0;}catch(const std::exception&e){std::cerr<<e.what()<<"\n";return 1;}}
