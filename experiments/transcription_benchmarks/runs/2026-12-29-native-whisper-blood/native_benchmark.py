import pathlib,sys,json,subprocess,time,re,hashlib,statistics,unicodedata,os,wave
from mlx_whisper.tokenizer import get_tokenizer
D=pathlib.Path(__file__).parent
tokenizer=get_tokenizer(multilingual=False)
R=pathlib.Path.home()/'code/PROJECTS/fast-transcript/experiments/transcription_benchmarks/datasets/unified-v2'
def normalize(s):return ''.join(c for c in s.lower() if not unicodedata.category(c).startswith('P')).split()
def edits(a,b):
 row=list(range(len(b)+1))
 for i,x in enumerate(a,1):
  n=[i]
  for j,y in enumerate(b,1):n.append(min(row[j]+1,n[-1]+1,row[j-1]+(x!=y)))
  row=n
 return row[-1]
def decode(obj):
 return ' '.join(tokenizer.decode([int(t) for t in seg[2] if int(t)<tokenizer.eot]).strip() for seg in obj['segments'])
def tokenhash(obj):return hashlib.sha256(json.dumps(obj['segments'],sort_keys=True).encode()).hexdigest()
for case in ['prefix','full']:
 src=D/'en-prefix.wav' if case=='prefix' else R/'audio/ted-full.wav'
 m=json.load(open(D/'en-prefix.json' if case=='prefix' else R/'en-ted-ken-robinson.json'));ref=normalize(' '.join(x['text'] for x in m['utterances']));
 with wave.open(str(src),'rb') as w:dur=w.getnframes()/w.getframerate()
 arms=[('base.en',1),('base.en',8),('small.en',1),('small.en',8)]
 for rep in range(1,4):
  for model,lanes in arms[rep%4:]+arms[:rep%4]:
   weight=D/'models'/f'ggml-{model}.bin'; args=['transcribe',str(weight),str(src),'--lanes',str(lanes),'--json','--stats']; label=f'{case}-{model}-b{lanes}-r{rep}';
   t=time.monotonic();p=subprocess.run(['/usr/bin/time','-l',str(D/'whisper_blood'),*args],capture_output=True,text=True,timeout=180)
   wall=time.monotonic()-t
   (D/(label+'.original.log')).write_text(p.stderr);(D/(label+'.original.json')).write_text(p.stdout)
   if p.returncode: print(json.dumps(dict(case=case,arm=model,lanes=lanes,rep=rep,status='failed',error=p.stderr[-500:])),flush=True);continue
   original=json.loads(p.stdout); t=time.monotonic()
   with (D/(label+'.warm.log')).open('w') as f:
    proc=subprocess.Popen(['/usr/bin/time','-l',str(D/'whisper_blood_warm'),*args],stdout=subprocess.PIPE,stderr=f,text=True)
    first=next((line for line in proc.stdout if line.strip()),""); cold_result=time.monotonic()-t; second=next((line for line in proc.stdout if line.strip()),""); second_result=time.monotonic()-t-cold_result
    rc=proc.wait(timeout=180)
   if rc: print(json.dumps(dict(case=case,arm=model,lanes=lanes,rep=rep,status='warm_failed',cold_wall_s=wall,error=(D/(label+'.warm.log')).read_text()[-500:])),flush=True);continue
   a,b=map(json.loads,(first,second)); hyp=normalize(decode(original)); h1=normalize(decode(a)); h2=normalize(decode(b)); r=dict(case=case,arm='whisper.blood-'+model,lanes=lanes,rep=rep,status='ok',audio_s=dur,cold_wall_s=wall,original_load_incl_wav_s=original['timings']['load_ms']/1000,cold_harness_result_s=cold_result,warm_call_s=b['timings']['total_ms']/1000,warm_result_s=second_result,warm_wav_open_s=b['timings']['load_ms']/1000,cold_rtfx=dur/wall,warm_rtfx=dur/(b['timings']['total_ms']/1000),cold_wer=edits(ref,hyp)/len(ref),warm_wer=edits(ref,h2)/len(ref),same_tokens=tokenhash(original)==tokenhash(a)==tokenhash(b),reference_words=len(ref),hyp_words=len(hyp),rss_mib=int(re.search(r'(\d+)\s+maximum resident set size',p.stderr).group(1))/2**20,output_sha256=tokenhash(original))
   print(json.dumps(r),flush=True)
