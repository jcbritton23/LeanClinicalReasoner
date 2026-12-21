"""Fictional persistence and wire-format tests. The executable performs all reasoning."""
from pathlib import Path
import json, tempfile, subprocess
from jsonschema import Draft202012Validator

validate=Draft202012Validator(json.loads(Path('handoff.schema.json').read_text())).validate
def run(path, commands, ident='Sam', fail=False):
    data=''.join(json.dumps(x)+'\n' for x in commands)
    result=subprocess.run(['.lake/build/bin/direct','--profile',ident,str(path)],input=data,text=True,capture_output=True)
    if fail:
        assert result.returncode!=0
        return
    assert result.returncode==0,result.stderr
    rows=list(map(json.loads,result.stdout.splitlines()))
    assert len(rows)==len(commands)
    for row in rows:
        if isinstance(row,dict) and 'handoff' in row:
            validate(row['handoff'])
    return rows
def update(sid,events,begin=True,notes=None):
    return dict(profileId='Sam',sessionId=sid,beginSession=begin,events=events,notes=notes or [])
def report(n,t,r='yes'):
    return dict(turn=n,speech=dict(patient=dict(topic=t,reply=r)))
with tempfile.TemporaryDirectory() as td:
    p=Path(td)/'sample.json'
    a,b,c,save,review=map(json.loads,Path('examples/profiles/updates.jsonl').read_text().splitlines())
    a1,b1,c1,ok,details,summary=run(p,[a,b,c,save,review,'summary'])
    assert ok==dict(saved=True) and 'Choir' in summary and 'model interpretation' in summary
    assert 'Choir' not in json.dumps(c1)
    assert c1['handoff']['outstandingInformation']['nextQuestion']=='thoughtsRightNow'
    assert {x['topic'] for x in c1['needsFollowUp']}=={'reachableSupport','currentIntent'}
    raw=json.loads(p.read_text())
    schema=json.loads(Path("profile.schema.json").read_text())
    Draft202012Validator.check_schema(schema)
    Draft202012Validator(schema).validate(raw)
    assert set(raw)=={'profileId','sessions','schemaVersion'}
    assert run(p,['resume',review,'summary'])==[c1,details,summary]
    p2=Path(td)/'replayed.json'
    assert run(p2,[a,save])[0]==a1
    assert run(p2,[b,save])[0]==b1
    assert run(p2,[c,save,review])==[c1,ok,details]
    assert json.loads(p2.read_text())==raw
    run(p,['resume'],'another',fail=True)
    errors=run(p,[b,dict(c,profileId='another'),c,dict(c,events=[],notes=[],derived='safe'),'resume'])
    assert all('error' in e for e in errors[:-1]) and errors[-1]==c1
    invalid=Path(td)/'invalid.json'
    for f in [dict(raw,schemaVersion=99),dict(raw,derived='safe')]:
        invalid.write_text(json.dumps(f))
        run(invalid,['resume'],fail=True)
    old=Path(td)/'prior.json'
    before,after,refreshed=run(old,[update('1',[report(1,'immediatePhysicalDanger')]),update('2',[]),
      update('2',[report(2,'immediatePhysicalDanger','no')],False)])
    assert before['handoff']['clinicalActions']['immediate']
    assert after['handoff']['outstandingInformation']['nextQuestion']=='immediatePhysicalDanger'
    assert not after['handoff']['clinicalActions']['immediate']
    assert not refreshed['needsFollowUp']
    unconfirmed=Path(td)/'unconfirmed.json'
    current=run(unconfirmed,[update('A',[report(1,'currentIntent','unclear')]),update('B',[])])[-1]
    assert current['needsFollowUp'][0]['status']=='unresolved'
    assert not current['handoff']['clinicalActions']['now']
    assert not current['handoff']['outstandingInformation']['unresolvedRequests']
    # A source-only reference can stand alone. A model note cannot grant a patient fact.
    note=dict(turn=1,source='patient',kind='reference',label='Activity',detail='Choir')
    case=update('A',[],notes=[note,note])
    target=Path(td)/'notes.json'
    valid,bad,_=run(target,[case,update('A',[],False,[dict(note,source='model',kind='phrase')]),'save'])
    assert 'error' in bad and not valid['handoff']['severityConcerns']['reports']
    assert len(json.loads(target.read_text())['sessions'][0]['notes'])==1
    assert run(target,['resume'])[0]==valid
    print('Resume, replay, schema, source separation, follow-up, profile isolation and stale inputs passed')
