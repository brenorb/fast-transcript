import json,os,pathlib,subprocess,sys,time,re,statistics,wave,hashlib,unicodedata
D=pathlib.Path(__file__).parent; H=pathlib.Path.home(); R=H/'code/PROJECTS/fast-transcript'; audio=R/'experiments/transcription_benchmarks/audio/audio_5min_16k_mono.wav'; ref=json.loads((R/'experiments/transcription_benchmarks/references/5min-human.json').read_text()); assert hashlib.sha256(audio.read_bytes()).hexdigest()==ref['audio_sha256'];
short=D/'original-lecture-prefix-120s.wav';
with wave.open(str(audio),'rb') as w:
 assert w.getframerate()==16000 and w.getnchannels()==1 and w.getsampwidth()==2
 pcm=w.readframes(120*16000);assert len(pcm)==120*16000*2
with wave.open(str(short),'wb') as w:w.setparams((1,2,16000,0,'NONE','not compressed'));w.writeframes(pcm)
model=H/'Library/Application Support/fast-transcript/models/parakeet-tdt-0.6b-v3-int8'; old=D/'target/release/fscript'; current=R/'target/release/fscript'; cache=H/'.cache/huggingface/hub'; runtime=H/'Library/Application Support/fast-transcript/runtimes';
# Read-only offline inference, pinned local model directories where available.
models={
 'may03-int8':(old,'parakeet-v3-int8','cpu',model,None),
 'current-int8':(current,'parakeet-v3-int8','cpu',model,None),
 'current-redux-mps':(current,'parakeet-redux','mps',cache/'models--moondream--parakeet-redux/snapshots/af60db939ebab3ca8b95b5983174e669599a2352',runtime/'sdk-201bd0aa6a5a837c/bin/python'),
 'current-ultra-mps':(current,'parakeet-ultra','mps',cache/'models--moondream--parakeet-ultra/snapshots/510e6f5a1c4619f39c72b083c091476935734e65',runtime/'sdk-201bd0aa6a5a837c/bin/python'),
 'current-phonon-mlx':(current,'phonon-2','mlx',None,runtime/'sdk-3a2a6c524f7d2e5f/bin/python')}
def norm(s):return ''.join(c for c in s.lower() if not unicodedata.category(c).startswith('P')).split()
def edits(a,b):
 row=list(range(len(b)+1))
 for i,x in enumerate(a,1):
  new=[i]
  for j,y in enumerate(b,1):new.append(min(row[j]+1,new[-1]+1,row[j-1]+(x!=y)))
  row=new
 return row[-1]
# The human-reviewed 5-minute draft has part-level boundaries but no reliable separate 120s human reference. Use old 2m ASR output only as agreement, not ground truth.
old_ref=H/'code/PROJECTS/vtsd-fluxo-transcript/transcript_2min_parakeet.json';ref2=json.loads(old_ref.read_text())['text']; cases=[('prefix-2min',short,120.0,ref2,'old-ASR agreement'),('prefix-5min',audio,300.032,ref['text'],'human-reviewed model draft')]
for case,src,dur,txt,ref_type in cases:
 for rep in range(1,4):
  arms=list(models) if case=='prefix-5min' else ['may03-int8','current-int8'];arms=arms[rep%len(arms):]+arms[:rep%len(arms)]
  for arm in arms:
   bin,name,device,model_dir,py=models[arm];label=f'{case}-{arm}-r{rep}';out=D/(label+'.json');timing=D/(label+'.time');env={**os.environ,'HF_HUB_OFFLINE':'1','TRANSFORMERS_OFFLINE':'1','UV_OFFLINE':'1','PYTHONDONTWRITEBYTECODE':'1'};env.pop('FSCRIPT_PYTHON_BINARY',None)
   if py:env['FSCRIPT_PYTHON_BINARY']=str(py)
   if arm=='may03-int8':cmd=[bin,src,out,'--model-dir',model_dir,'--chunk-seconds','120','--chunk-overlap-seconds','2']
   else:
    cmd=[bin,src,'--model',name,'--device',device,'--chunk','120','--overlap','2','--raw','--no-diarization','--quiet','--json','--stdout'];
    if model_dir:cmd.extend(['--model-dir',model_dir])
   start=time.monotonic();
   with timing.open('w') as err,(D/(label+'.stdout')).open('w') as stdout:
    p=subprocess.run(['/usr/bin/time','-l',*map(str,cmd)],stdout=stdout,stderr=err,env=env,timeout=300)
   if arm!='may03-int8' and p.returncode==0:out.write_bytes((D/(label+'.stdout')).read_bytes())
   if p.returncode!=0:print(json.dumps(dict(case=case,arm=arm,rep=rep,status='failed',returncode=p.returncode,error=timing.read_text()[-1300:])),flush=True);continue
   x=json.loads(out.read_text());t=timing.read_text();wall=float(re.findall(r'([\d.]+) real',t)[-1]);rss=int(re.search(r'(\d+)\s+maximum resident set size',t).group(1))/2**20;hyp=norm(x['text']);rr=norm(txt);result=dict(case=case,arm=arm,rep=rep,status='ok',audio_s=dur,wall_s=wall,external_wall_s=time.monotonic()-start,rtfx=dur/wall,rss_mib=rss,load_s=x.get('load_seconds'),decode_s=x.get('transcribe_seconds'),error_rate=edits(rr,hyp)/len(rr),reference_type=ref_type,reference_words=len(rr),hyp_words=len(hyp),output_sha256=hashlib.sha256(x['text'].encode()).hexdigest());print(json.dumps(result),flush=True)
