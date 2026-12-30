"""Prepare the private original-source comparison manifest without distributing media or text."""
import argparse, hashlib, json, pathlib, unicodedata, wave
import numpy as np
from scipy.signal import correlate

p=argparse.ArgumentParser()
p.add_argument('--wav', required=True, type=pathlib.Path)
p.add_argument('--historical-reference', required=True, type=pathlib.Path)
p.add_argument('--preserved-prefix', required=True, type=pathlib.Path)
p.add_argument('--out', required=True, type=pathlib.Path)
a=p.parse_args(); a.out.mkdir(parents=True, exist_ok=True)
sha=lambda f: hashlib.sha256(f.read_bytes()).hexdigest()
old=json.loads(a.historical_reference.read_text()); ref=old['text']
norm=lambda s: ''.join(c for c in s.lower() if not unicodedata.category(c).startswith('P')).split()
def read(path):
    with wave.open(str(path),'rb') as w:
        assert (w.getframerate(),w.getnchannels(),w.getsampwidth())==(16000,1,2)
        return w.readframes(w.getnframes())
raw=read(a.wav); x=np.frombuffer(raw,dtype='<i2'); y=np.frombuffer(read(a.preserved_prefix),dtype='<i2').astype(np.float32)
assert abs(len(x)/16000-old['audio_seconds'])<0.1
proof=[]
for st in [5,60,120,180,250,275]:
    i=st*16000;n=10*16000;v=y[i:i+n];u=x[i-16000:i+n+16000].astype(np.float32)
    j=int(np.argmax(correlate(u,v,mode='valid',method='fft'))); r=float(np.corrcoef(v,u[j:j+n])[0,1]);assert r>0.97
    proof.append({'start_s':st,'offset_samples':j-16000,'pearson_r':r})
parts=[]; start=0; sr=16000; step=320; win=3200
while len(x)-start>31*sr:
    cut=min(range(start+25*sr,start+30*sr+1,step),key=lambda i:float(np.mean(x[i-win//2:i+win//2].astype(np.float64)**2)))
    parts.append((start,cut));start=cut
parts.append((start,len(x)));(a.out/'parts').mkdir(exist_ok=True); rows=[]
for i,(lo,hi) in enumerate(parts):
    file=a.out/'parts'/f'{i:03}.wav'
    with wave.open(str(file),'wb') as w:w.setparams((1,2,16000,0,'NONE','not compressed'));w.writeframes(raw[lo*2:hi*2])
    rows.append(dict(path='parts/'+file.name,start_sample=lo,end_sample=hi,sha256=sha(file)))
assert b''.join(read(a.out/r['path']) for r in rows)==raw
manifest=dict(protocol='asr-v2-recovered-may',case='pt-full-recovered',language='pt',reference_type='Historical ASR (not human WER)',normalization='lowercase Unicode punctuation removal',partition='Contiguous PCM, quiet cuts 25–30s',reference_words=len(norm(ref)),audio_seconds=len(x)/16000,utterances=[dict(id='pt-full-recovered',audio_seconds=len(x)/16000,source_wav_sha256=sha(a.wav),text=ref,parts=rows)])
(a.out/'pt-full.json').write_text(json.dumps(manifest));(a.out/'parts.list').write_text('\n'.join(str((a.out/r['path']).resolve()) for r in rows)+'\n')
print(json.dumps({'recovered_sha256':sha(a.wav),'reference_sha256':sha(a.historical_reference),'audio_s':len(x)/16000,'reference_words':len(norm(ref)),'prefix_correlation':proof,'parts':rows},indent=2))
