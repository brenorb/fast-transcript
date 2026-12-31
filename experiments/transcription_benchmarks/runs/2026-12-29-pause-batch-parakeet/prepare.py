import hashlib,json,sys,wave,pathlib
root=pathlib.Path(sys.argv[1]); out=pathlib.Path(sys.argv[2]); case=sys.argv[3]; m=json.loads((root/(case+'.json')).read_text()); files=[]
for u in m['utterances']:
 for i,p in enumerate(u['parts']):
  source=root/p['path']; assert hashlib.sha256(source.read_bytes()).hexdigest()==p['sha256'];
  with wave.open(str(source),'rb') as w:
   assert (w.getframerate(),w.getnchannels(),w.getsampwidth())==(16000,1,2)
   data=w.readframes(w.getnframes()); assert len(data)==2*(p['end_sample']-p['start_sample'])
  target=out/(case+'-'+u['id']+'-%03d.pcm'%i);target.write_bytes(data);files.append(str(target))
(out/(case+'.list')).write_text('\n'.join(files)+'\n'); print(case,len(files),m['audio_seconds'])
