"""Small reproducible stereo editing helpers; preserve the direct sound and mono compatibility."""
from pathlib import Path
import math
import subprocess
import tempfile
import numpy as np
import soundfile as sf
from scipy import signal

RATE = 44100

def read(path, start=0.0, duration=None, low=45.0, high=12000.0, speed=1.0):
    info=sf.info(path)
    audio, rate=sf.read(path,start=round(start*info.samplerate),frames=round(duration*info.samplerate) if duration else -1,always_2d=True,dtype='float32')
    divisor=math.gcd(rate,RATE)
    if rate!=RATE: audio=signal.resample_poly(audio,RATE//divisor,rate//divisor,axis=0)
    if speed!=1.0: audio=signal.resample(audio,round(len(audio)/speed),axis=0)
    audio-=audio.mean(axis=0)
    for kind,frequency in [('highpass',low),('lowpass',high)]:
        if frequency: audio=signal.sosfilt(signal.butter(2,frequency,kind,fs=RATE,output='sos'),audio,axis=0)
    return audio.astype('float32')

def stereo(audio, looping=False, width=0.85):
    if audio.ndim==1: audio=audio[:,None]
    if audio.shape[1]==1 or np.max(np.abs(audio[:,0]-audio[:,1]))<1e-7:
        direct=audio[:,0]
        def tap(seconds):
            count=round(RATE*seconds)
            return np.roll(direct,count) if looping else np.concatenate([np.zeros(count),direct])[:len(direct)]
        audio=np.column_stack([direct+tap(.011)*.09+tap(.031)*.035,direct+tap(.017)*.09+tap(.043)*.035])*.90
    else: audio=audio[:,:2].copy()
    mid=audio.mean(axis=1)
    side=(audio[:,0]-audio[:,1])*.5*width
    return np.column_stack([mid+side,mid-side]).astype('float32')

def fades(audio, attack=.006, release=.025):
    audio=audio.copy()
    for seconds,reverse in [(attack,False),(release,True)]:
        count=min(round(seconds*RATE),len(audio)//2)
        if not count: continue
        values=np.linspace(0,1,count,dtype='float32')
        if audio.ndim>1: values=values[:,None]
        if reverse: audio[-count:]*=values[::-1]
        else: audio[:count]*=values
    return audio

def loop(audio, overlap=.3):
    count=min(round(overlap*RATE),len(audio)//4)
    phase=np.linspace(0,1,count,dtype='float32')
    if audio.ndim>1: phase=phase[:,None]
    return np.concatenate([audio[count:-count],audio[-count:]*(1-phase)+audio[:count]*phase])

def level(audio, rms_db=None, peak_db=-6.0):
    peak=max(float(np.max(np.abs(audio))),1e-9)
    gain=1.0
    if rms_db is not None:
        rms=max(float(np.sqrt(np.mean(audio**2))),1e-9)
        gain=10**(rms_db/20)/rms
    gain=min(gain,10**(peak_db/20)/peak)
    return audio*gain

def encode(path, audio, quality='4'):
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True)
    if not np.isfinite(audio).all(): raise ValueError(f'Invalid samples: {path.name}')
    with tempfile.TemporaryDirectory(prefix='echoes_stereo_') as temporary:
        intermediate=Path(temporary)/'source.wav'
        sf.write(intermediate,audio,RATE,subtype='PCM_16')
        subprocess.run(['ffmpeg','-hide_banner','-loglevel','error','-y','-i',str(intermediate),'-c:a','libvorbis','-q:a',quality,str(path)],check=True)
    decoded,rate=sf.read(path,always_2d=True,dtype='float32')
    peak=float(np.max(np.abs(decoded)))
    if not np.isfinite(decoded).all() or peak>=.95: raise ValueError(f'Clipping output: {path.name}')
    mid=decoded.mean(axis=1)
    side=(decoded[:,0]-decoded[:,1])*.5
    return {'file':path.name,'duration':round(len(decoded)/rate,4),'channels':decoded.shape[1],'peak_dbfs':round(20*np.log10(max(peak,1e-9)),2),'rms_dbfs':round(20*np.log10(max(float(np.sqrt(np.mean(decoded**2))),1e-9)),2),'side_rms_dbfs':round(20*np.log10(max(float(np.sqrt(np.mean(side**2))),1e-9)),2),'stereo_correlation':round(float(np.corrcoef(decoded.T)[0,1]),5),'mono_rms_dbfs':round(20*np.log10(max(float(np.sqrt(np.mean(mid**2))),1e-9)),2),'bytes':path.stat().st_size}
