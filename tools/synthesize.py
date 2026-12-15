"""Original short contact and release transients. 44.1 kHz, mono, 16-bit PCM."""
from pathlib import Path
import wave, numpy as np, math
work=Path(__file__).resolve().parents[1]/'build'/'audio'
base=work
base.mkdir(exist_ok=True,parents=True)
rate=44100
rng=np.random.default_rng(412059)
def time_for(ms):
    return np.arange(round(ms*rate/1000))/rate
def polar(t,freq,fall=0,start=0,tau=.006):
    # Integrate the exponential pitch envelope to keep phase continuous.
    return 2*np.pi*(freq*t+fall*tau*(1-np.exp(-t/tau)))+start
def mode(t,freq,rel,attack=.0016,drop=0,phase=0,tau=.006):
    return np.sin(polar(t,freq,drop,phase,tau))*(-np.expm1(-t/attack))*np.exp(-t/rel)
def felt(t,peak,dur):
    n=rng.normal(size=len(t))
    kernel=np.hanning(23);n=np.convolve(n,kernel/kernel.sum(),mode='same')
    return n*peak*(1-np.exp(-t/.001))*np.exp(-t/dur)
def finish(t,sound,pk):
    fade=np.sin(np.minimum(1.0,(t[-1]-t)/.012)*np.pi/2)**2
    onset=np.sin(np.minimum(1,t/.0018)*np.pi/2)**2
    s=sound*fade*onset
    s-=s.mean()*np.hanning(len(t))*2
    s*=10**(pk/20)/abs(s).max()
    return s
def emit(path,arr):
    with wave.open(str(path),'wb') as out:
        out.setparams((1,2,rate,0,'NONE','NONE'))
        out.writeframes(np.rint(arr*32767).astype('<i2').tobytes())
def jade():
    # A damped wood/stone touch, followed by a small bell: close doublet,
    # faint off-axis bronze modes, and a warmer supporting fundamental.
    t=time_for(48)
    a=mode(t,438,.012,.00095,140,.2,.003)*.66
    a+=mode(t,878,.0092,.00085,92,1.1,.003)*.39
    a+=mode(t,1563,.0054,.0007,215,.27,.0028)*.14
    a+=mode(t,294,.012,.0018,63,.34,.006)*.17+felt(t,.39,.0034)
    press=finish(t,a,-18.0)
    t=time_for(178)
    a=.60*mode(t,659.255,.040,.0024,13,.03,.0035)
    a+=.45*mode(t,1318.51,.045,.0019,4,.27)
    a+=.12*mode(t,1323.6,.046,.0028,1.2,.98)
    a+=.24*mode(t,1976,.022,.0015,6,1.8)
    a+=.155*mode(t,2777,.013,.0008,2,.8)
    a+=.105*mode(t,990,.030,.0025,11,1.2)
    a+=.16*mode(t,330,.021,.002,63,0)+felt(t,.115,.0024)
    return press,finish(t,a,-17.8)
def water():
    t=time_for(44)
    a=mode(t,322,.012,.001,202,.16,.006)+.27*mode(t,658,.008,.0006,380,.1,.005)+felt(t,.17,.0026)
    p=finish(t,a,-19.3)
    t=time_for(123)
    a=mode(t,789,.029,.0028,-351,.2,.0082)
    a+=.108*mode(t,1592,.016,.0021,-663,1.7,.008)
    a+=.3*mode(t,389,.023,.003,-131,.5,.011)+felt(t,.085,.0038)
    return p,finish(t,a,-19.0)
def silence(sec):return np.zeros(round(sec*rate))
def pair(p,r):return np.r_[p,silence(.012),r]
sounds={}
for name,func in [('jade',jade),('water',water)]:
    p,r=func()
    for part,a in [('press',p),('release',r)]:
        emit(base/(name+'-'+part+'.wav'),a)
        print(name,part,'duration %.1f ms, peak %.1f dBFS, RMS %.1f dBFS, max discontinuity %.4f, DC %.6f'%(1000*len(a)/rate,20*np.log10(max(abs(a))),20*np.log10(np.sqrt(np.mean(a**2))),max(abs(np.diff(a))),np.mean(a)))
        assert a[0]==a[-1]==0 and max(abs(a))<.15
    sounds[name]=pair(p,r)
    emit(work/(name+'-pair.wav'),np.r_[silence(.10),p,silence(.012),r,silence(.2)]*.9)
emit(work/'pairs.wav',np.r_[silence(.1),sounds['jade'],silence(.62),sounds['water'],silence(.22)]*.9)
