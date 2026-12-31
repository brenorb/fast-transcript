import os,sys,subprocess,pathlib,time,json,hashlib,re,statistics,threading,unicodedata
from rapidfuzz.distance.Levenshtein import distance
D=pathlib.Path(__file__).parent; H=pathlib.Path.home(); R=H/'code/PROJECTS/fast-transcript'; O=pathlib.Path(os.environ['HISTORICAL_FSCRIPT_DIR']); T=pathlib.Path(os.environ['TINYASR_BENCH_DIR']); B=pathlib.Path(os.environ['PARAKEET_BATCH_BENCH_DIR']); C=H/'code/PROJECTS/fast-transcript-blood'
M=H/'Library/Application Support/fast-transcript/models/parakeet-tdt-0.6b-v3-int8'; runtime=H/'Library/Application Support/fast-transcript/runtimes'; sdk=runtime/'sdk-201bd0aa6a5a837c/bin/python'; phonon=runtime/'sdk-3a2a6c524f7d2e5f/bin/python'; legacy=O/'legacy-env/bin/python'; torchpy=O/'legacy-whisper-env/bin/python'; data=R/'experiments/transcription_benchmarks/datasets/unified-v2'
vocab=[l.rsplit(' ',1)[0] for l in (M/'vocab.txt').read_text().splitlines() if l]
def norm(s):return ''.join(c for c in s.lower() if not unicodedata.category(c).startswith('P')).split()
def text_of(obj,arm):
 if arm.startswith('tinyasr'):return ''.join(('' if w.get('join') else ' ')+w['text'] for g in obj['groups'] for piece in g for w in piece)
 if arm.startswith('batch'):return ' '.join(''.join(vocab[i].replace('▁',' ') for i in part['tokens']).strip() for part in obj['parts'])
 if 'utterances' in obj:return ' '.join(u['text'] for u in obj['utterances'])
 return obj['text']
def warm_call(obj):
 for k in ('corpus_seconds','wall_s'):
  if k in obj:return obj[k]
 return None
def run_pair(case,arm,rep):
 manifest=D/'en-prefix.json' if case=='prefix' else data/'en-ted-ken-robinson.json'; src=D/'en-prefix.wav' if case=='prefix' else B/'en-ted-ken-robinson-joined.wav'; m=json.load(open(manifest));ref=norm(' '.join(u['text'] for u in m['utterances'])); dur=m['audio_seconds']; parts=(D/'parts.list' if case=='prefix' else B/'en-ted-ken-robinson.list').read_text().splitlines()
 env={**os.environ,'HF_HUB_OFFLINE':'1','TRANSFORMERS_OFFLINE':'1','UV_OFFLINE':'1','PYTHONDONTWRITEBYTECODE':'1','TOKENIZERS_PARALLELISM':'false'}
 env.pop('FSCRIPT_PYTHON_BINARY',None)
 cli=None; label=f'{case}-{arm}-r{rep}'; out=D/(label+'.pair.log'); cfile=D/(label+'.cli.log')
 if arm in ['old-int8','current-int8']:
  bin=O/'target/release/fscript' if arm.startswith('old') else R/'target/release/fscript'
  worker=O/'target/release/examples/benchmark_asr_onnx' if arm.startswith('old') else R/'target/release/examples/benchmark_asr_onnx'
  cmd=[worker,manifest,M]
  if arm.startswith('old'):cli=[bin,src,D/(label+'.cli.json'),'--model-dir',M,'--chunk-seconds','120','--chunk-overlap-seconds','2']
  else:cli=[bin,src,'--model','parakeet-v3-int8','--device','cpu','--model-dir',M,'--chunk','120','--overlap','2','--raw','--no-diarization','--quiet','--json','--stdout']
 elif arm=='blood-fixed':
  args=[src,'--model','parakeet-v3-int8','--device','cpu','--model-dir',M,'--chunk','120','--overlap','2','--raw','--no-diarization','--quiet','--json','--stdout']
  cli=[C/'blood/build/fscript',*args]; cmd=[D/'fscript-blood-warm/blood/build/fscript-warm',*args]
 elif arm in ['redux','ultra','phonon']:
  model='phonon-2' if arm=='phonon' else f'parakeet-{arm}';dev='mlx' if arm=='phonon' else 'mps'; py=phonon if arm=='phonon' else sdk
  cmd=[py,R/'scripts/benchmark_asr.py','--worker',model,'--device',dev,'--manifest',manifest]
  env['FSCRIPT_PYTHON_BINARY']=str(py)
  cli=[R/'target/release/fscript',src,'--model',model,'--device',dev,'--chunk','120','--overlap','2','--raw','--no-diarization','--quiet','--json','--stdout']
 elif arm in ['batch1','batch8']:cmd=[D/'batch_warm',M,arm[5:],*parts]
 elif arm.startswith('tinyasr'):
  pack='en-ru-uk.tzf' if arm=='tinyasr-en' else 'en-es-it-pt.tzf'; cmd=[D/'tiny_warm',T/'weights'/pack,T/'weights/silero_vad.onnx','en','4','4','full',*parts]
 elif arm.startswith('mlx-'):cmd=[legacy,D/'python_pairs.py',arm,src]
 elif arm.startswith('whisper-large-v3'):
  cmd=[torchpy,D/'python_pairs.py',arm,src]
  if arm.endswith('mps'):env['PYTORCH_ENABLE_MPS_FALLBACK']='1'
 else:raise ValueError(arm)
 record=dict(case=case,arm=arm,rep=rep,audio_s=dur,reference_words=len(ref))
 if cli:
  t=time.monotonic()
  try:
   p=subprocess.run(['/usr/bin/time','-l',*map(str,cli)],capture_output=True,text=True,env=env,timeout=480);record['cli_cold_wall_s']=time.monotonic()-t
   cfile.write_text(p.stderr);(D/(label+'.cli.stdout')).write_text(p.stdout)
   if p.returncode:record['cli_error']=p.stderr[-500:];record['cli_cold_wall_s']=None
   else:
    j=json.loads((D/(label+'.cli.json')).read_text() if arm=='old-int8' else p.stdout); txt=text_of(j,arm);record['cli_wer']=distance(ref,norm(txt))/len(ref);record['cli_output_hash']=hashlib.sha256(txt.encode()).hexdigest()
  except Exception as e:record['cli_error']=str(e);record['cli_cold_wall_s']=None
 try:
  if not pathlib.Path(str(cmd[0])).is_file():raise FileNotFoundError('resident worker missing')
  st=time.monotonic();result=[];received=[]
  with out.open('w') as err:
   p=subprocess.Popen(['/usr/bin/time','-l',*map(str,cmd)],stdout=subprocess.PIPE,stderr=err,env=env,text=True)
   timer=threading.Timer(1000,p.kill);timer.start()
   try:
    for line in p.stdout:
     if not line.strip():continue
     try:j=json.loads(line)
     except json.JSONDecodeError:continue
     if isinstance(j,dict) and any(k in j for k in ('text','utterances','groups','parts')):
      result.append(j);received.append(time.monotonic()-st)
    rc=p.wait()
   finally:timer.cancel()
  if rc or len(result)!=2:raise RuntimeError(f'rc={rc}, outputs={len(result)}: {out.read_text()[-550:]}')
  a,b=result; ta,tb=text_of(a,arm),text_of(b,arm); r1,r2=norm(ta),norm(tb)
  record.update(status='ok',cold_result_s=received[0],warm_result_s=received[1]-received[0],warm_call_s=warm_call(b),cold_rtfx=dur/received[0],warm_rtfx=dur/(received[1]-received[0]),cold_wer=distance(ref,r1)/len(ref),warm_wer=distance(ref,r2)/len(ref),same_normalized_text=r1==r2,cold_output_sha256=hashlib.sha256(ta.encode()).hexdigest(),warm_output_sha256=hashlib.sha256(tb.encode()).hexdigest())
  match=re.search(r'(\d+)\s+maximum resident set size',out.read_text())
  if match:record['peak_rss_both_passes_mib']=int(match.group(1))/2**20
 except Exception as e:record.update(status='failed',error=str(e))
 return record
case=sys.argv[1];reps=int(sys.argv[2]);arms=sys.argv[3:]
for rep in range(1,reps+1):
 for arm in arms[rep%len(arms):]+arms[:rep%len(arms)]:
  print(json.dumps(run_pair(case,arm,rep)),flush=True)
