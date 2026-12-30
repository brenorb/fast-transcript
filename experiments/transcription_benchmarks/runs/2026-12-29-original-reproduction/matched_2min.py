import json,os,pathlib,subprocess,sys,time,re,wave,hashlib,unicodedata
D=pathlib.Path(__file__).parent; H=pathlib.Path.home(); R=H/'code/PROJECTS/fast-transcript'; V=H/'code/PROJECTS/vtsd-fluxo-transcript'; T=pathlib.Path(os.environ['TINYASR_BENCH_DIR']); B=pathlib.Path(os.environ['PARAKEET_BATCH_BENCH_DIR']); src=D/'original-lecture-prefix-120s.wav'; oldref=V/'transcript_2min_parakeet.json'; ref=json.loads(oldref.read_text())['text']; model=H/'Library/Application Support/fast-transcript/models/parakeet-tdt-0.6b-v3-int8'; cache=H/'.cache/huggingface/hub'; runtime=H/'Library/Application Support/fast-transcript/runtimes'
with wave.open(str(src),'rb') as w:pcm=w.readframes(w.getnframes())
assert len(pcm)==120*16000*2
parts=[]; remaining=len(pcm); joined=b''
for i,p in enumerate((B/'pt-5min.list').read_text().splitlines()):
 data=pathlib.Path(p).read_bytes()[:remaining]; out=D/f'2min-{i}.pcm';out.write_bytes(data);parts.append(out);joined+=data;remaining-=len(data)
 if remaining==0:break
assert joined==pcm
vocab=[l.rsplit(' ',1)[0] for l in (model/'vocab.txt').read_text().splitlines() if l]
def norm(s):return ''.join(c for c in s.lower() if not unicodedata.category(c).startswith('P')).split()
def edits(a,b):
 row=list(range(len(b)+1))
 for i,x in enumerate(a,1):
  n=[i]
  for j,y in enumerate(b,1):n.append(min(row[j]+1,n[-1]+1,row[j-1]+(x!=y)))
  row=n
 return row[-1]
def execute(arm,rep):
 out=D/f'2min-{arm}-r{rep}.json'; log=D/f'2min-{arm}-r{rep}.time'; stdout=D/f'2min-{arm}-r{rep}.stdout'; env={**os.environ,'HF_HUB_OFFLINE':'1','TRANSFORMERS_OFFLINE':'1','UV_OFFLINE':'1','PYTHONDONTWRITEBYTECODE':'1','TOKENIZERS_PARALLELISM':'false'};env.pop('FSCRIPT_PYTHON_BINARY',None); kind='stdout'; legacy=D/'legacy-env/bin/python'; whisper=D/'legacy-whisper-env/bin/python'
 if arm=='may03-int8':cmd=[D/'target/release/fscript',src,out,'--model-dir',model,'--chunk-seconds','120','--chunk-overlap-seconds','2'];kind='file'
 elif arm.startswith('current-'):
  name,device,md,py={
    'current-int8':('parakeet-v3-int8','cpu',model,None),'current-redux':('parakeet-redux','mps',cache/'models--moondream--parakeet-redux/snapshots/af60db939ebab3ca8b95b5983174e669599a2352',runtime/'sdk-201bd0aa6a5a837c/bin/python'),'current-ultra':('parakeet-ultra','mps',cache/'models--moondream--parakeet-ultra/snapshots/510e6f5a1c4619f39c72b083c091476935734e65',runtime/'sdk-201bd0aa6a5a837c/bin/python'),'current-phonon':('phonon-2','mlx',None,runtime/'sdk-3a2a6c524f7d2e5f/bin/python')}[arm]
  cmd=[R/'target/release/fscript',src,'--model',name,'--device',device,'--chunk','120','--overlap','2','--raw','--no-diarization','--quiet','--json','--stdout']
  if md:cmd.extend(['--model-dir',md])
  if py:env['FSCRIPT_PYTHON_BINARY']=str(py)
 elif arm in ('batch1','batch8'):cmd=[B/'batch',model,arm[5:],*parts];kind='batch'
 elif arm=='tinyasr':cmd=[T/'worker',T/'weights/en-es-it-pt.tzf',T/'weights/silero_vad.onnx','pt','4','4','full',*parts];kind='tiny'
 elif arm in ('mlx-parakeet-raw','mlx-parakeet-tuned'):
  cmd=[legacy,V/'scripts/run_parakeet_pt_experiment.py','--audio',src,'--reference-json',oldref,'--output-json',out,'--results-csv',D/'mlx-legacy-harness.csv','--variant',arm]
  if arm.endswith('tuned'):cmd+=['--chunk-seconds','15','--chunk-overlap-seconds','5','--silence-ms','250','--merge-strategy','auto_conf']
  kind='file'
 elif arm=='mlx-whisper-turbo':
  cmd=[legacy,'-c','import mlx_whisper,json,sys; r=mlx_whisper.transcribe(sys.argv[1],path_or_hf_repo="mlx-community/whisper-large-v3-turbo",language="pt",verbose=None); open(sys.argv[2],"w").write(json.dumps(r,ensure_ascii=False))',src,out];kind='file'
 elif arm in ('whisper-large-v3-mps','whisper-large-v3-cpu'):
  # CPU variant adapts historical pipeline to CPU; exact previous CLI package unknown.
  cmd=[whisper,'-c','from transformers import pipeline; import torch,json,sys; from scipy.io import wavfile; import numpy as np; r,a=wavfile.read(sys.argv[1]); assert r==16000; dev=sys.argv[3]; p=pipeline("automatic-speech-recognition",model="openai/whisper-large-v3",torch_dtype=torch.float16 if dev=="mps" else torch.float32,device=dev,model_kwargs={"attn_implementation":"sdpa"}); o=p(a.astype(np.float32)/32768,chunk_length_s=30,batch_size=4,generate_kwargs={"task":"transcribe","language":"pt"},return_timestamps=True);open(sys.argv[2],"w").write(json.dumps(o,ensure_ascii=False))',src,out,arm.split('-')[-1]];kind='file'
  if arm.endswith('mps'):env['PYTORCH_ENABLE_MPS_FALLBACK']='1'
 else:raise ValueError(arm)
 start=time.monotonic()
 try:
  with stdout.open('w') as f,log.open('w') as err:p=subprocess.run(['/usr/bin/time','-l',*map(str,cmd)],stdout=f,stderr=err,env=env,timeout=420)
  if p.returncode:raise RuntimeError(f'rc={p.returncode}: '+log.read_text()[-900:])
  j=json.loads((out if kind=='file' else stdout).read_text());timing=log.read_text();wall=float(re.findall(r'([\d.]+) real',timing)[-1]);rss=int(re.search(r'(\d+)\s+maximum resident set size',timing).group(1))/2**20
  if kind=='batch':txt=' '.join(''.join(vocab[i].replace('▁',' ') for i in p['tokens']).strip() for p in j['parts'])
  elif kind=='tiny':txt=''.join(('' if w.get('join') else ' ')+w['text'] for g in j['groups'] for piece in g for w in piece)
  else:txt=j['text']
  return dict(arm=arm,rep=rep,status='ok',audio_s=120,wall_s=wall,external_wall_s=time.monotonic()-start,rtfx=120/wall,rss_mib=rss,reference_type='May ASR agreement, not human WER',error_rate=edits(norm(ref),norm(txt))/len(norm(ref)),output_sha256=hashlib.sha256(txt.encode()).hexdigest(),hyp_words=len(norm(txt)),reference_words=len(norm(ref)))
 except Exception as e:return dict(arm=arm,rep=rep,status='failed',error=str(e))
arms=sys.argv[1:]; assert arms
for rep in range(1,4):
 for arm in arms[rep%len(arms):]+arms[:rep%len(arms)]:
  print(json.dumps(execute(arm,rep)),flush=True)
