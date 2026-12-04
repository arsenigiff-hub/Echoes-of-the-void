"""Stereo sound pass for every reachable scene: menu, Earth, ship, EVA and transitions."""
from pathlib import Path
import hashlib
import json
import numpy as np
from audio_processing import RATE, read, stereo, fades, loop, level, encode

ROOT=Path(__file__).resolve().parents[2]
SOURCE=ROOT/'audio_sources/world_design'
OUT=ROOT/'assetss/audio/world'
REPORT=[]

def build(name,audio,source,looping=False,rms=None,peak=-7.0,preserve=False,width=.85,overlap=None):
    audio=stereo(audio,looping=looping,width=width)
    if looping: audio=loop(audio,overlap if overlap is not None else .25 if len(audio)<RATE*5 else .65)
    else: audio=fades(audio)
    audio=level(audio,rms_db=rms,peak_db=peak)
    path=OUT/(name+'.ogg')
    report=encode(path,audio)
    report.update({'source':source,'loop':looping,'sha256':hashlib.sha256(path.read_bytes()).hexdigest()})
    REPORT.append(report)
    if report['channels']!=2: raise ValueError(f'Not stereo: {name}')

def main():
    OUT.mkdir(parents=True,exist_ok=True)
    # Keep authored stereo for long soundscapes. Narrow their widest phase content
    # slightly so the quiet bass remains audible through mono phone speakers.
    build('menu_ambient',read(SOURCE/'menu_space.mp3',start=8,duration=160,low=32,high=11000),'menu_space.mp3',True,rms=-21,width=.72)
    build('orbital_ambient',read(SOURCE/'orbit_airy.mp3',duration=60,low=38,high=9500),'orbit_airy.mp3',True,rms=-23,width=.82)
    build('deep_space',read(SOURCE/'drift_sector.mp3',duration=54,low=35,high=8500),'drift_sector.mp3',True,rms=-24,width=.82)
    build('nightmare_ambient',read(SOURCE/'nightmare.mp3',duration=55,low=35,high=4800),'nightmare.mp3',True,rms=-24,width=.9)
    build('hull_tension',read(SOURCE/'hull_tension.mp3',duration=55,low=42,high=4200),'hull_tension.mp3',True,rms=-26,width=.85)
    build('earth_wind',read(SOURCE/'earth_wind.flac',duration=45,low=65,high=950),'earth_wind.flac',True,rms=-25,width=.65)
    build('cloud_buffet',read(SOURCE/'earth_wind.flac',start=12,duration=18,low=48,high=2000),'earth_wind.flac',True,rms=-23,width=.9)
    build('suit_breath',read(SOURCE/'breathing.mp3',start=3,duration=12,low=160,high=3400),'breathing.mp3',True,rms=-23,width=.35)
    build('panic_breath',read(SOURCE/'breathing.mp3',start=35,duration=10,low=160,high=3000,speed=1.12),'breathing.mp3',True,rms=-21,width=.4)
    beat=read(SOURCE/'heartbeat.flac',start=.10,duration=.90,low=28,high=600)
    # The original is one complete double beat, followed by its authored rest.
    build('heartbeat',beat,'heartbeat.flac',True,rms=-23,width=.25,overlap=.03)
    equipment=read(SOURCE/'equipment.wav',low=100,high=4500)
    parts={
        'ui_move':(.13,.075), 'ui_accept':(1.11,.20), 'ui_back':(2.035,.17),
        'connector_in':(3.75,.50), 'connector_out':(2.02,.40),
        'cable_clip':(2.36,.22), 'tether_attach':(5.45,.21), 'tether_detach':(2.04,.25),
        'crank_tick':(.13,.24), 'solar_latch':(3.77,.45),
    }
    for name,(start,duration) in parts.items():
        build(name,equipment[round(start*RATE):round((start+duration)*RATE)],'equipment.wav',rms=-24,peak=-9)
    # Wardrobe recording, when available, replaces the old footstep used for a glove.
    cloth=SOURCE/'cloth.wav'
    if cloth.exists(): fabric=read(cloth,low=180,high=3500)
    else: fabric=equipment[round(.25*RATE):round(.65*RATE)]
    build('glove_grip',fabric[:round(.6*RATE)],'cloth.wav' if cloth.exists() else 'equipment.wav',rms=-24,peak=-10)
    build('solar_cover',read(ROOT/'audio_sources/shuttle_foley/movement.flac',speed=.75,high=2500),'../shuttle_foley/movement.flac',peak=-9)
    build('jump_transition',read(SOURCE/'jump.mp3',speed=.72,low=40,high=2200),'jump.mp3',peak=-9)
    build('drive_ignition',read(SOURCE/'drive_start.mp3',speed=.78,low=38,high=2300),'drive_start.mp3',peak=-9)
    build('power_failure',read(SOURCE/'power_fail.mp3',speed=.82,low=75,high=2800),'power_fail.mp3',peak=-9)
    build('reactor_spin',read(ROOT/'assetss/audio/shuttle/loop_reactor.ogg',low=65,high=1800),'assetss/audio/shuttle/loop_reactor.ogg',True,rms=-24)
    # Existing room identity and step timing are retained, with restrained stereo
    # early reflections for mono originals and their original recording levels.
    shuttle=ROOT/'assetss/audio/shuttle'
    for path in sorted(shuttle.iterdir()):
        if path.suffix not in ('.wav','.ogg','.mp3') or path.stem=='hum_alt': continue
        looping=path.stem.startswith(('loop_','hum_'))
        build('ship_'+path.stem,read(path,low=48,high=10500),'assetss/audio/shuttle/'+path.name,looping,preserve=True,peak=-3,width=.8)
    for path in sorted((ROOT/'assetss/audio/intro').iterdir()):
        if path.suffix not in ('.wav','.ogg','.mp3') or path.stem=='mira_message': continue
        looping=path.stem=='engine_rumble_loop'
        build('intro_'+path.stem,read(path,low=42,high=11000),'assetss/audio/intro/'+path.name,looping,preserve=True,peak=-3,width=.8)
    (OUT/'build_manifest.json').write_text(json.dumps(REPORT,indent=2,ensure_ascii=False)+'\n',encoding='utf-8')
    print('WORLD_AUDIO_BUILD_OK',len(REPORT),'stereo clips,',sum(row['bytes'] for row in REPORT),'bytes',flush=True)
    print('WORST_PEAK_DBFS',max(row['peak_dbfs'] for row in REPORT),flush=True)

if __name__=='__main__': main()
