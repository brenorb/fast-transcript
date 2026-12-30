import os,sys,time,json,pathlib,tempfile
D=pathlib.Path(__file__).parent; H=pathlib.Path.home(); arm=sys.argv[1]; src=pathlib.Path(sys.argv[2])
if arm.startswith('mlx-parakeet'):
 sys.path.insert(0,str(H/'code/PROJECTS/vtsd-fluxo-transcript'))
 from experiments.parakeet_mlx_portuguese import harness as h
 from parakeet_mlx import utils
 from parakeet_mlx.utils import from_pretrained
 holder={}
 def cached(*args,**kwargs):
  if 'model' not in holder: holder['model']=from_pretrained(*args,**kwargs)
  return holder['model']
 utils.from_pretrained=cached
 # The historical harness's original preparation, inference and merge, with only the model cached.
 tuned=arm.endswith('tuned')
 sys.argv=['harness','--audio',str(src),'--reference-json',str(D/'en-prefix.json'),'--output-json',str(D/'unused.json'),'--results-csv',str(D/'unused.csv'),'--variant',arm]
 if tuned:sys.argv+=['--chunk-seconds','15','--chunk-overlap-seconds','5','--silence-ms','250','--merge-strategy','auto_conf']
 c=h.parse_args()
 def call():
  with tempfile.TemporaryDirectory() as td:
   chunks,_=h.prepare_audio(c,pathlib.Path(td));outs,_,_=h.transcribe_paths(chunks,c.model,c.cache_dir,c.fp32,c.decoding_mode,c.beam_size,c.length_penalty,c.patience,c.duration_reward,c.local_attention,c.local_attention_context_size,c.stream_chunk_seconds,c.stream_context_left,c.stream_context_right,c.stream_depth,c.silence_ms)
   return h.combine_text(outs,overlap_duration=c.chunk_overlap_seconds,merge_strategy=c.merge_strategy)
elif arm=='mlx-whisper-turbo':
 import mlx_whisper
 from mlx_whisper.transcribe import ModelHolder
 def call():
  text=mlx_whisper.transcribe(str(src),path_or_hf_repo="mlx-community/whisper-large-v3-turbo",language="en",verbose=None)['text']
  assert ModelHolder.model is not None
  return text
elif arm.startswith('whisper-large-v3'):
 import torch,numpy as np
 from transformers import pipeline
 from scipy.io import wavfile
 device=arm.split('-')[-1]; pipe=pipeline("automatic-speech-recognition",model="openai/whisper-large-v3",torch_dtype=torch.float16 if device=="mps" else torch.float32,device=device,model_kwargs={"attn_implementation":"sdpa"})
 def call():
  sr,a=wavfile.read(src); assert sr==16000
  out=pipe(a.astype(np.float32)/32768,chunk_length_s=30,batch_size=4,generate_kwargs={"task":"transcribe","language":"en"},return_timestamps=True)
  if device=='mps':torch.mps.synchronize()
  return out['text']
else:raise ValueError(arm)
for phase in ('cold','warm'):
 t=time.monotonic();text=call();dt=time.monotonic()-t;print(json.dumps(dict(phase=phase,corpus_seconds=dt,text=text),ensure_ascii=False),flush=True)
