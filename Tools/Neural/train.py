"""Train the hand-to-spectrum network. Only NumPy is needed to rebuild the weights."""
from pathlib import Path
import json
import wave
import numpy as np

ROOT = Path(__file__).resolve().parents[2]
BANK = ROOT/"Assets/Samples"
DEST = ROOT/"Sources/Gesture"
rng = np.random.default_rng(1947)
features = ['x','y','pressure','area','forceClick','speed','vx','vy','attack','acceleration',
            'load','travel','reversal','age','count','span','neighbor','height','opening',
            'collective','broad','breath','bow','glass','bloom','tremolo','accent','rate']
outputs = ['energy','focus','grain','air','width','vibrato','body'] + ['h%d'%i for i in range(1,9)]

def measure():
    # Measure attack-to-sustain partial envelopes of each CC0 recording.
    # Search in a narrow interval about every partial to handle played vibrato.
    roots, spectra = {}, {}
    for region in json.loads((BANK/'regions.json').read_text()):
        root, patch = region['root'], region['patch']
        with wave.open(str(BANK/f'{patch}-{round(root)}.wav'),'rb') as w:
            data = np.frombuffer(w.readframes(w.getnframes()),'<i2') / 32768.
            sr = w.getframerate()
        hz = 440*2**((root-69)/12)
        frames = []
        for f in (0.024,0.052,0.082,0.124,0.185,0.28,0.42,0.65,0.91,1.1):
            start = max(0,min(len(data)-4096,int(f*sr)-2048))
            spec = np.abs(np.fft.rfft(data[start:start+4096]*np.hanning(4096),16384))
            amplitudes=[]
            for n in range(1,9):
                center = n*hz
                spread = min(hz*.38, max(18,center*.027))
                a,b = (np.array([center-spread,center+spread])*16384/sr).astype(int)
                amplitudes.append(spec[a:b+1].max(initial=0))
            frame = np.array(amplitudes)
            frames.append(frame / (1e-9 + frame.max()))
        spectra.setdefault(patch,[]).append(frames)
        roots.setdefault(patch,[]).append(root)
    return {p:(np.array(roots[p]),np.array(spectra[p])) for p in spectra}

def sat(x):
    return np.clip(x,0,1)

def examples(n,bank):
    # A synthetic performance prior. Neutral derivative inputs are 0.5.
    # Include both isolated fingers and dense spreads with independent accents.
    x,y,z,area,deep,speed,vx,vy,rise,acc,load,travel,shake,age,count,span,near,height,opening,group,palm,air,bow,glass = rng.random((24,n))
    speed = speed**2.4
    dx,dy = np.cos(vx*np.pi*2)*speed, np.sin(vx*np.pi*2)*speed
    deep *= rng.random(n)<.28
    deep = np.where(deep>.86,1,deep)
    area = sat(.72*area+.46*z-.08)*(rng.random(n)>.13)
    load = sat(.60*z+.4*load+0.055*rng.normal(size=n))
    travel = sat(.45*speed+.55*travel**1.6)
    shake = shake**3
    rise,acc = (rise*2-1)**3,(acc*2-1)**3
    count = sat((count-.37)/.63)**.6
    multi = count>0
    span,near,height = [v*multi for v in (span,near,height)]
    opening = ((opening*2-1)**3)*multi
    group = np.where(multi,group,z)
    palm *= rng.random(n)<.18
    palette = np.array([[.4,.45,.36],[.97,.10,.10],[.12,.98,.12],[.12,.18,.98],[.11,.20,.04]])
    air,bow,glass = sat(palette[rng.integers(0,5,n)] + .1*rng.normal(size=(n,3))).T
    # Differentiate a firm attack from a press that has had time to build.
    # Retain examples with the same pressure and different pressure histories.
    bloom = rng.random(n)**1.25 * (rng.random(n) > .30)
    tremolo = np.sqrt(rng.random(n)) * (rng.random(n) > .63)
    # Use the same coordinates as the live control path. A signed pulse
    # has neutral value .5, and a nonperiodic sweep has no beat frequency.
    phase = rng.uniform(-np.pi,np.pi,n)
    accent = np.sin(phase) * tremolo
    rate = rng.random(n) * tremolo
    values = [x,y,z,area,deep,speed,.5+.5*dx,.5+.5*dy,.5+.5*rise,.5+.5*acc,load,
              travel,shake,age,count,span,near,height,.5+.5*opening,group,palm,air,bow,glass,
              bloom,tremolo,.5+.5*accent,rate]

    # Gesture-to-articulation supervision. The design emphasizes contrast
    # between holding, pressing through a note, brushing and changing direction.
    impulse = sat(.58*rise+.21*acc+.23*speed+.09*(1-age)**4)
    motion = sat(.67*speed+.33*travel+.19*shake)
    weight = sat(.63*z + .18*area + .19*load + .37*deep)
    rub = sat(.5*abs(dx)+.45*motion+.45*shake)
    flare = sat(y*.68 + impulse*.45 + dy*.28 + .38*deep)
    crowd = sat(.65*count+.35*near)
    energy = sat(.07+.68*weight+.25*impulse+.05*motion+.10*group-.23*crowd-.08*palm+.17*bloom+.05*accent)
    focus = sat(.035+.44*flare+.20*weight+.065*dx+.26*motion+.12*glass-.26*palm+.23*bloom+.15*accent+.13*rate)
    grain = sat(.018 + .28*impulse + .54*rub*(.45+bow) + .28*weight**3 + .23*deep-.12*air+.08*bloom+.14*rate+.09*accent)
    breath = sat(.045+.39*air+.28*flare+.17*motion+.21*abs(dy)-.22*weight+.15*height)
    width = sat(.12+.52*span+.18*height+.27*opening+.17*motion+.20*abs(x-.5)+.2*glass+.27*palm)
    vibrato = sat((.026+.50*shake+.12*age*load+.22*bow+.15*deep-.12*motion+.10*near)*(1-.86*tremolo))
    body = sat(.16+.40*weight+.13*group+.12*(1-y)+.30*palm-.19*motion-.09*glass+.32*bloom)
    # Interpolate measured spectra by register, articulation time and force.
    note = 48+27*x
    phase = sat(age**.64 * (1-.7*impulse))*9
    def get(p):
        pitches,curves=bank[p]
        d = np.exp(-.5*((note[:,None]-pitches)/4.5)**2)
        d /= d.sum(axis=1,keepdims=True)
        frames = (d @ curves.reshape(len(pitches),-1)).reshape(n,10,8)
        low = np.minimum(8,phase.astype(int))
        f = (phase-low)[:,None]
        rows = np.arange(n)
        return (1-f)*frames[rows,low]+f*frames[rows,low+1]
    def blend(a,b,t):
        return a+(b-a)*sat(t)[:,None]
    reed = blend(get(12),get(16),weight*.72+flare*.38)
    string = blend(get(13),get(17),weight*.65+rub*.57)
    string = blend(string,get(14),.3*(1-y)+.58*palm+.15*near)
    spectrum = blend(reed,string,bow+.23*rub+.22*area-.12)
    spectrum = blend(spectrum,get(15),air+.47*dy-.23*deep)
    crystal = np.array([1,.07,.53,.025,.24,.02,.36,.085])
    spectrum = blend(spectrum,crystal,glass*(.63+.32*flare)+.22*opening)
    # Pressure gradually opens consonant octave/fifth stops. Speed brings
    # out a distinct, lighter band of high partials, especially on the
    # accented half of each stroke. The pitch guide remains independent.
    bloomStops = np.array([.04,.66,.39,.35,.06,.08,.015,.12])
    spray = np.array([0,.04,.14,.08,.22,.09,.18,.24])
    spectrum *= (1 - .30*bloom[:,None])
    spectrum += bloomStops * bloom[:,None]
    sweep = .18*speed + .52*travel + .38*rate
    spectrum += spray * (sweep + .26*tremolo + .30*accent)[:,None]
    # Tilt the learned harmonic targets; avoid octave flips with a fundamental floor.
    spectralTilt = (2.0*focus-1)*.68 + .14*grain - .36*palm + .26*accent
    spectrum *= np.exp(spectralTilt[:,None]*np.arange(8)/5.)
    spectrum[:,0] += .36+.12*body
    spectrum /= spectrum.max(axis=1,keepdims=True)
    target = np.column_stack([energy,focus,grain,breath,width,vibrato,body,spectrum])
    return (np.column_stack(values)*2-1).astype('f'),target.astype('f')

def train():
    bank=measure()
    X,Y = examples(65536,bank)
    T,V = examples(8192,bank)
    dims=[28,48,40,15]
    params=[]
    for a,b in zip(dims,dims[1:]):
        params.extend([rng.normal(size=(a,b)).astype('f')*np.float32(np.sqrt(1.45/(a+b))),np.zeros(b,'f')])
    W,A,U,B,H,C=params
    m,v=[[np.zeros_like(p) for p in params] for _ in range(2)]
    def forward(x):
        a = np.tanh(x@W+A)
        b = np.tanh(a@U+B)
        return a,b, 1/(1+np.exp(-(b@H+C)))
    step=0
    for epoch in range(90):
        rate=np.float32(.0032*(.12+.88*(1-epoch/90)**.66))
        for row in rng.permutation(len(X)).reshape(-1,256):
            step+=1
            a,b,y=forward(X[row])
            # Soft-label cross entropy through the sigmoid.
            e=(y-Y[row])/len(row)
            d=(e@H.T)*(1-b*b)
            c=(d@U.T)*(1-a*a)
            grads=[X[row].T@c,c.sum(0),a.T@d,d.sum(0),b.T@e,e.sum(0)]
            for i,g in enumerate(grads):
                m[i]=.9*m[i]+.1*g
                v[i]=.999*v[i]+.001*g*g
                params[i] -= rate*(m[i]/(1-.9**step))/(np.sqrt(v[i]/(1-.999**step))+1e-7)
        if epoch%15==0: print('epoch',epoch,'validation MAE',np.abs(forward(T)[2]-V).mean(),flush=True)
    pred=forward(T)[2]
    def floats(a):
        return ', '.join(f'{v:.9e}f' for v in a.ravel())
    with (DEST/'Weights.hpp').open('w') as f:
        f.write('// Generated by Tools/Neural/train.py. Input-major matrices.\n')
        for name,p in zip(['w1','b1','w2','b2','w3','b3'],params):
            f.write('alignas(64) static constexpr float '+name+'[] = {\n')
            for values in p.reshape(-1,p.shape[-1]):
                f.write('    '+floats(values)+',\n')
            f.write('};\n')
    report = dict(seed=1947,architecture=dims,parameters=sum(p.size for p in params),
        training=len(X),validation=len(T),recordings=sum(len(r) for r,_ in bank.values()),features=features,
        validation_mae=dict(zip(outputs,np.abs(pred-V).mean(axis=0).tolist())),
        mean_absolute_error=float(np.abs(pred-V).mean()),
        constant_baseline_mae=float(np.abs(V-np.median(Y,0)).mean()),
        reference_input=((T[0]+1)/2).tolist(),reference_output=pred[0].tolist())
    print(json.dumps(report,indent=2))
    Path(__file__).with_name('validation.json').write_text(json.dumps(report,indent=2)+'\n')
if __name__ == '__main__': train()
