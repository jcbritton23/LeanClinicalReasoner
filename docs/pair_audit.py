"""Exhaustive same-turn, two-topic audit of the frozen Lean stream. No model calls."""
from pathlib import Path
from collections import Counter
from itertools import combinations, product
from concurrent.futures import ThreadPoolExecutor
import hashlib, json, subprocess
D = Path(__file__).resolve().parent
root = D.parent
binary = root/'.lake/build/bin/direct'
topics = json.loads((D/'pair_topics.json').read_text())
replies = ['yes','no','unclear','declined']
def batch(pairs):
    counts = Counter()
    examples = {}
    with subprocess.Popen([binary,'--stream'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True) as proc:
        def read(labels):
            events=[dict(turn=2,speech=dict(patient=dict(topic=t,reply=r))) for t,r in labels]
            print(json.dumps(dict(reset=True,events=events)),file=proc.stdin,flush=True)
            h=json.loads(proc.stdout.readline())
            assert 'error' not in h, h
            return h
        def imm(h):
            return {(a['action'],a['topic']) for a in h['clinicalActions']['immediate']}
        def check(h):
            counts['calls']+=1
            c=h['clinicalActions']
            assert len(c['turnPlan'])<=3
            assert all(a in c['now']+c['followUp'] for a in c['turnPlan'])
        if pairs is None:
            singles={}
            for label in product(topics,replies):
                h=read([label])
                check(h)
                singles[label]=imm(h)
            proc.stdin.close()
            return singles
        for x,y in pairs:
            a,b=read([x,y]),read([y,x])
            check(a)
            check(b)
            counts['pairs']+=1
            def mark(k):
                counts[k]+=1
                examples.setdefault(k,[x,y])
            if a!=b:
                mark('packet changed')
                for k in a:
                    if a[k]!=b[k]: mark('changed '+k)
            before=single[x]|single[y]
            after=imm(a)
            acts={t for t,q in after}
            if {t for t,q in before}-acts: mark('lost')
            elif before-after: mark('reason changed')
            if x[1]==y[1]=='no' and after: mark('denial immediate')
            if not before and after: mark('joint only')
            if after: mark('any immediate')
        proc.stdin.close()
    return counts,examples
if __name__=='__main__':
    assert len(set(topics))==len(topics)==118
    sha=hashlib.sha256(binary.read_bytes()).hexdigest()
    # Report the local binary hash separately. Builds can differ across platforms.
    single=batch(None)
    jobs=[((x,r),(y,s)) for x,y in combinations(topics,2) for r,s in product(replies,repeat=2)]
    counts=Counter(calls=len(single))
    examples={}
    with ThreadPoolExecutor(6) as pool:
        for c,e in pool.map(batch,[jobs[i::6] for i in range(6)]):
            counts.update(c)
            examples.update(e)
    assert counts['pairs']==110448
    print(json.dumps(dict(sha256=sha,counts={k:counts[k] for k in ['lost','denial immediate','joint only','packet changed','reason changed',*counts]},examples=examples),indent=2))
