"""Score transition windows on REF02 baked frames. Run after measure.py.
No outside packages. Distances are metres, velocities m/s, times seconds.
Only cyclic poses have a wrap-around. The duplicate loop key is excluded.
"""
from pathlib import Path
import json,math,csv
src=Path(__file__).resolve().parent/'retarget'
clips=json.loads((src/'tracks.json').read_text())
fps=30
weights={'pelvis':3,'spine_03':2,'Head':1.3}
for s in ['_l','_r']:
    for joint,w in [('thigh',1.5),('calf',2.4),('foot',2),('ball',1.1),('lowerarm',.8),('hand',.75)]:
        weights[joint+s]=w
def subtract(a,b):
    return [x-y for x,y in zip(a,b)]
def magnitude(v):
    return math.sqrt(sum(t*t for t in v))
def rms(values):
    return math.sqrt(sum(w*x*x for w,x in values)/sum(w for w,x in values))
def velocity(frames,i,name,loop,speed):
    a,b=(i-1)%(len(frames)-1),(i+1)%(len(frames)-1)
    if not loop:a,b=max(0,i-1),min(len(frames)-1,i+1)
    delta=subtract(frames[b][name],frames[a][name])
    delta=[d*(fps/2 if loop else fps/max(1,b-a)) for d in delta]
    delta[1]-=speed
    return delta
def score(s,d,a,b,k,speed,blend):
    x,y=s[a],d[b]
    support='ball_'+('l' if k==0 else 'r')
    pose=rms([(w,math.dist(x[j],y[j])) for j,w in weights.items()])
    speed_error=rms([(w,min(10,math.dist(velocity(s,a,j,True,speed),velocity(d,b,j,False,speed*.45)))) for j,w in weights.items()])
    step=math.dist(x[support],y[support])
    # Estimate the opening part of a linear crossfade in world space. The
    # approximation ranks candidates only. Engine playback tests are separate.
    drift=0
    prev=x[support]
    for t in range(1,blend+1):
        u=t/blend
        sf=s[(a+t)%(len(s)-1)][support]
        df=d[min(b+t,len(d)-1)][support]
        pos=[sf[j]*(1-u)+df[j]*u for j in range(3)]
        pos[1]-=speed*t/fps*(1-.275*u)
        drift=max(drift,math.dist(pos,x[support]))
        prev=pos
    cost=pose+.025*speed_error+.46*step+.35*drift
    return {'from':a+1,'entry':b+1,'foot':'LR'[k],'pose_mm':round(pose*1000,1),'velocity':round(speed_error,3),'offset_mm':round(step*1000,1),'unlocked_mm':round(drift*1000,1),'score':round(cost,5)}
runs={'Run':('Sprint',5.4),'Jog':('RunCMU',3.16),'Walk':('Walk_Fwd',1.34),'Back':('Walk_Bwd',-1.34)}
flips={'FrontFlip':'JogToFlip','FrontFlipB':'ScissorFlip','BackFlip':'BackFlip'}
report={}
rules={}
for intent,(base,v) in runs.items():
    s=clips[base]
    for key,label in flips.items():
        if (intent=='Back')!=(key=='BackFlip'):continue
        path=intent+'>'+key
        candidates=[]
        blend=3
        baseline={}
        for a in range(len(s)-1):
            for k in (0,1):
                native=(1-k if key=='BackFlip' else k)
                flipped=bool(native)
                d=clips[label+('_R' if flipped else '')]
                if k==0:baseline[a+1]=score(s,clips[label],a,0,k,v,blend)
                if s[a]['sole'][k]>.018: continue
                for b in range(5):
                    if d[b]['sole'][k]>.023 or d[b+1]['sole'][k]>.045:continue
                    c=score(s,d,a,b,k,v,blend)
                    c['mirrored']=flipped
                    candidates.append(c)
        candidates.sort(key=lambda x:x['score'])
        best=[]
        pairs=[]
        for c in candidates:
            if all(c['from']!=t['from'] for t in best):best.append(c)
            if len(best)==3:break
        # Group contiguous frames only if they prefer the same support
        # AND entry. A single global best pair has unacceptable input delay.
        previous=None
        local=[]
        for frame in range(1,len(s)):
            pick=next((q for q in candidates if q['from']==frame and q['pose_mm']<=400 and q['offset_mm']<=245 and q['score']<=.62),None)
            if not pick:continue
            signature=(pick['foot'],pick['entry'],pick['mirrored'])
            if previous==signature and frame==pairs[-1][2]+1:
                pairs[-1][2]=frame
                if pick['score']<local[-1]:
                    pairs[-1][1]=frame
                    local[-1]=pick['score']
            else:
                pairs.append([frame,frame,frame,pick['entry'],blend,pick['foot'],pick['mirrored']])
                local.append(pick['score'])
            previous=signature
        if not pairs: raise ValueError('No viable transitions for '+path)
        rules[path]=pairs
        report[path]={'source':base,'target':label,'evaluated':(len(s)-1)*5*2,'accepted':len(candidates),'top':best,'windows':pairs,'raw_start_average_mm':round(sum(x['unlocked_mm'] for x in baseline.values())/len(baseline),1)}
        print(path,len(pairs),"windows",sum(x[2]-x[0]+1 for x in pairs),"source frames")
(src/'matching.json').write_text(json.dumps(report,indent=2))
(src/'windows.json').write_text(json.dumps(rules,indent=2))
