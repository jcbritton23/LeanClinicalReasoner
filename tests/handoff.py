"""Transport and schema QA only. Both decision engines under test are compiled Lean."""
import itertools, json, statistics, subprocess, time
from pathlib import Path
from jsonschema import Draft202012Validator
schema=json.loads(Path('handoff.schema.json').read_text())
Draft202012Validator.check_schema(schema)
validate=Draft202012Validator(schema).validate
def start(mode):
    return subprocess.Popen(['.lake/build/bin/direct',mode],stdin=subprocess.PIPE,stdout=subprocess.PIPE)
def call(p,data,valid=True):
    b=json.dumps(data,separators=(',',':')).encode()+b'\n'
    t=time.perf_counter()
    p.stdin.write(b)
    p.stdin.flush()
    raw=p.stdout.readline()
    ms=1000*(time.perf_counter()-t)
    o=json.loads(raw)
    if valid:
        assert 'error' not in o,(data if len(b)<500 else len(b),o)
        validate(o)
    else:
        assert 'error' in o
    return o,ms,len(raw)
def patient(n,t,r='yes'):
    return dict(turn=n,speech=dict(patient=dict(topic=t,reply=r)))
def batch(es,reset=False):
    return dict(reset=reset,events=es)
def stop(p):
    p.stdin.close()
    assert p.wait()==0
stream=start('--stream')
replay=start('--compact')
count=0
for path in sorted(Path('examples').glob('*.jsonl')):
    if path.name=='result.jsonl': continue
    for line in path.read_text().splitlines():
        data=json.loads(line)
        es=data if isinstance(data,list) else data['events']
        expected=call(replay,es)[0]
        for n,(_,events) in enumerate(itertools.groupby(es,key=lambda e:e['turn'])):
            packet=call(stream,batch(list(events),n==0))[0]
        assert packet==expected,(path,es)
        count+=1
print(count,'snapshots match replay')
stale=call(stream,batch([patient(1,'currentIdeation')],True))[0]
for bad in [batch([patient(1,'currentPlan')]),batch([patient(5,'currentIntent'),patient(4,'immediatePhysicalDanger')]),dict(reset=False,events=[],unexpected=1),batch([dict(turn=2,speech={'bogus':{}})])]:
    call(stream,bad,False)
    assert call(stream,batch([]))[0]==stale
assert call(stream,batch([],True))[0]==call(replay,[])[0]
print('Atomic failures and reset passed')
early=patient(1,'providerReachable','no')
late=[patient(1001,'providerReachable'),dict(turn=1002,speech=dict(resolve=dict(topic='providerReachable',answerTurn=1001))),patient(1003,'immediatePhysicalDanger')]
short=[early,patient(1000,'socialIsolation')]+late
long=[early]+[patient(i,'socialIsolation') for i in range(2,1001)]+late
expected=call(replay,short)[0]
assert expected==call(replay,long)[0]==call(stream,batch(long,True))[0]
assert len(expected['clinicalActions']['immediate'])==2
print('Late correction, urgent actions and repeated claims passed')
for kind in ['repeat','unclear']:
    for n in [10,100,1000]:
        def event(i):
            if kind=='repeat': return patient(i,'socialIsolation')
            if i%2: return patient(i,'currentIntent','unclear')
            return dict(turn=i,speech=dict(clinician=dict(request='currentIntent')))
        es=[event(i) for i in range(n)]
        target,full,_=call(replay,es)
        times=[]
        for _ in range(3):
            call(stream,batch(es[:-8],True))
            for e in es[-8:]:
                answer,dt,size=call(stream,batch([e]))
                times.append(dt)
            assert answer==target
        print(kind,n,'bytes',size,'median update ms',round(statistics.median(times),3),'single replay ms',round(full,2))
stop(stream)
stop(replay)
