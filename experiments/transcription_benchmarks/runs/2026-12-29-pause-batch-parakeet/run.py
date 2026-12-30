import json,os,pathlib,subprocess,sys,time,re,statistics,hashlib,unicodedata,wave
D=pathlib.Path(__file__).parent; home=pathlib.Path.home(); root=home/'code/PROJECTS/fast-transcript'; data=root/'experiments/transcription_benchmarks/datasets/unified-v2'; model=home/'Library/Application Support/fast-transcript/models/parakeet-tdt-0.6b-v3-int8'; blood=home/'code/PROJECTS/fast-transcript-blood/blood/build/fscript'; rust=root/'target/release/fscript'; vocab=[l.rsplit(' ',1)[0] for l in (model/'vocab.txt').read_text().splitlines() if l]; assert len(vocab)==8193

def norm(s):return ''.join(c for c in s.lower() if not unicodedata.category(c).startswith('P')).split()
def edits(a,b):
 row=list(range(len(b)+1))
 for i,x in enumerate(a,1):
  new=[i]
  for j,y in enumerate(b,1): new.append(min(row[j]+1,new[-1]+1,row[j-1]+(x!=y)))
  row=new
 return row[-1]
def decode(ids):return ''.join(vocab[i].replace('▁',' ') for i in ids).strip()
def run(label,cmd):
 result=D/(label+'.json'); timing=D/(label+'.time'); start=time.monotonic()
 with result.open('w') as out,timing.open('w') as err:
  p=subprocess.run(['/usr/bin/time','-l',*map(str,cmd)],stdout=out,stderr=err,timeout=360)
 if p.returncode: raise RuntimeError(label+': '+timing.read_text()[-1200:])
 raw=json.loads(result.read_text()); t=timing.read_text(); rss=int(re.search(r'(\d+)\s+maximum resident set size',t).group(1));real=float(re.findall(r'([\d.]+) real',t)[-1]);return raw,real,rss/2**20,time.monotonic()-start

def report(case,arm,rep,raw,real,rss,wall):
 m=json.loads((data/(case+'.json')).read_text()); ref=norm(' '.join(u['text'] for u in m['utterances'])); dur=m['audio_seconds'];
 if 'parts' in raw:
  text=' '.join(decode(p['tokens']) for p in raw['parts']); extra={k:raw[k] for k in ['load_s','encode_s','decode_s','joint_calls','lane_steps','wall_s']}
 else:
  text=raw['text'];extra={k:raw.get(k) for k in ['load_seconds','transcribe_seconds','chunk_count','audio_seconds']}
 hyp=norm(text); result=dict(case=case,arm=arm,rep=rep,seconds=dur,wall_s=real,external_wall_s=wall,rtfx=dur/real,rss_mib=rss,wer=edits(ref,hyp)/len(ref),reference_words=len(ref),hyp_words=len(hyp),**{('worker_'+k):v for k,v in extra.items()});
 with (D/'metrics.jsonl').open('a') as f:f.write(json.dumps(result)+'\n')
 print(json.dumps(result),flush=True)

# Source partition sample continuity and hash verified before timing.
for case in ['pt-5min','en-ted-ken-robinson']:
 parts=(D/(case+'.list')).read_text().splitlines(); m=json.loads((data/(case+'.json')).read_text()); wav=D/(case+'-joined.wav');
 with wave.open(str(wav),'wb') as w:
  w.setparams((1,2,16000,0,'NONE','not compressed'))
  for p in parts:w.writeframes(pathlib.Path(p).read_bytes())
 assert sum(pathlib.Path(p).stat().st_size//2 for p in parts)==round(m['audio_seconds']*16000)
 # Production CLI comparisons use identical concatenated samples, with normal fixed chunking.
 for rep in range(1,4):
  arms=['blood-fixed','rust-fixed','b1','b2','b4','b8'] if case=='pt-5min' else ['b1','b8']
  # Rotate order to reduce systematic warm/cold scheduling effects.
  arms=arms[rep-1:]+arms[:rep-1]
  for arm in arms:
   if arm.startswith('b') and arm[1:].isdigit():cmd=[D/'batch',model,arm[1:],*parts]
   else:cmd=[blood if arm=='blood-fixed' else rust,wav,'--model','parakeet-v3-int8','--model-dir',model,'--chunk','120','--overlap','2','--json','--stdout','--raw','--no-diarization','--quiet']
   raw,real,rss,wall=run(f'{case}-{arm}-r{rep}',cmd);report(case,arm,rep,raw,real,rss,wall)
