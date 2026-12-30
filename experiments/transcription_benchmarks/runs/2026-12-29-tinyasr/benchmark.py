import pathlib,json,re,sys,time,subprocess,unicodedata,hashlib,statistics
D=pathlib.Path(__file__).parent;A=pathlib.Path(sys.argv[1]);root=pathlib.Path(sys.argv[2]); weights=D/'weights'
def norm(s):return ''.join(c for c in s.lower() if not unicodedata.category(c).startswith('P')).split()
def edits(a,b):
 row=list(range(len(b)+1))
 for i,x in enumerate(a,1):
  new=[i]
  for j,y in enumerate(b,1):new.append(min(row[j]+1,new[-1]+1,row[j-1]+(x!=y)))
  row=new
 return row[-1]
for case in ['pt-5min','en-ted-ken-robinson']:
 parts=[pathlib.Path(p) for p in (A/(case+'.list')).read_text().splitlines()]; m=json.loads((root/(case+'.json')).read_text()); ref=norm(' '.join(u['text'] for u in m['utterances']));dur=m['audio_seconds']; sizes=[p.stat().st_size//2 for p in parts];assert sum(sizes)==round(dur*16000)
 lang=m['language'];arms=[('common','parts'),('common','full')]+([('english','parts'),('english','full')] if lang=='en' else [])
 for rep in range(1,4):
  for name,mode in arms[rep%len(arms):]+arms[:rep%len(arms)]:
   model=weights/('en-ru-uk.tzf' if name=='english' else 'en-es-it-pt.tzf');label=f'{case}-{name}-{mode}-r{rep}';out=D/(label+'.json');timing=D/(label+'.time');start=time.monotonic()
   with out.open('w') as f,timing.open('w') as err:
    p=subprocess.run(['/usr/bin/time','-l',str(D/'worker'),str(model),str(weights/'silero_vad.onnx'),lang,'4','4',mode,*map(str,parts)],stdout=f,stderr=err,timeout=300)
   assert p.returncode==0, timing.read_text();x=json.loads(out.read_text()); t=timing.read_text(); rss=int(re.search(r'(\d+)\s+maximum resident set size',t).group(1))/2**20;wall=float(re.findall(r'([\d.]+) real',t)[-1]);assert x['audio_frames']==sum(sizes)
   assert len(x['groups'])==(1 if mode=='full' else len(parts)); group_seconds=[dur] if mode=='full' else [s/16000 for s in sizes];text=''; num=0; invalid=0; nonmono=0;late=0
   for g,seconds in zip(x['groups'],group_seconds):
    prev=-1.0
    for piece in g:
     for w in piece:
      num+=1; text+=('' if w.get('join') else ' ')+w['text']
      if w['start']<0 or w['end']<w['start']:invalid+=1
      if w['start']+0.02<prev:nonmono+=1
      if w['end']>seconds+0.2:late+=1
      prev=w['start']
   hyp=norm(text);r=dict(case=case,pack=name,mode=mode,rep=rep,threads=4,beam=4,audio_s=dur,wall_s=wall,external_wall_s=time.monotonic()-start,decode_s=x['decode_s'],load_s=x['load_s'],first_piece_s=x['first_piece_s'],rtfx=dur/wall,rss_mib=rss,wer=edits(ref,hyp)/len(ref),reference_words=len(ref),hyp_words=len(hyp),words_with_timestamps=num,invalid_ts=invalid,nonmonotonic_ts=nonmono,ends_over_0_2s=late,output_sha256=hashlib.sha256(json.dumps(x['groups'],sort_keys=True).encode()).hexdigest());print(json.dumps(r),flush=True)
