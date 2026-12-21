"""Exercise the actual compiled profile state, including replay."""
import json,subprocess,tempfile,re
from pathlib import Path
pairs=re.findall(r'\("([^"]+)", "([^"]+)"\)',Path('Reasoner/Memory.lean').read_text().split('def synonym')[0])
assert len(pairs)>=10
with tempfile.TemporaryDirectory() as td:
    def start():
        return subprocess.Popen(['.lake/build/bin/direct','--profile','test',td+'/case.json'],text=True,stdin=subprocess.PIPE,stdout=subprocess.PIPE)
    def send(q):
        p.stdin.write(json.dumps(q)+'\n');p.stdin.flush()
        r=json.loads(p.stdout.readline());assert 'error' not in r,r
        return r
    p=start()
    for i,(a,b) in enumerate(pairs):
        for j,key in enumerate([a,b]):
            t=i*2+j+1
            send(dict(profileId='test',sessionId='one',beginSession=t==1,events=[],notes=[dict(turn=t,kind=['anchorBaseline','anchorUpdate'][j],label=key,detail=str(t),source='patient')]))
    for _ in range(2):
        for i,(a,b) in enumerate(pairs):
            r=send(dict(recall=a))['exact']
            assert r==send(dict(recall=b))['exact']
            assert r==send(dict(recallArchive=a))['exact']==send(dict(recallArchive=b))['exact']
            last=max(j for j,(_,key) in enumerate(pairs) if key==b)
            assert r['baseline'][0]==2*last+1 and r['latest'][0]==2*last+2
        for k in ['social/church choir','social/school choir','coping/choir','social/it','support/my sister']:
            assert send(dict(recall=k))['exact'] is None
        if _==0:
            send('save');p.stdin.close();assert p.wait()==0
            p=start();send('resume')
    p.stdin.close();assert p.wait()==0
print(len(pairs),'alias cases passed before and after reload')
