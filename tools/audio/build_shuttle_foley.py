"""Edit the credited CC0 recordings into close, restrained industrial Foley.

Run from any directory: python tools/audio/build_shuttle_foley.py
Requires numpy, scipy and soundfile. Original, unmodified selections and their
SHA-256/source links are in audio_sources/shuttle_foley/sources.json.
"""
from pathlib import Path
import hashlib
import json
import math
import subprocess
import tempfile
import numpy as np
import soundfile as sf
from scipy import signal
from audio_processing import stereo

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'audio_sources/shuttle_foley'
DESTINATION = ROOT / 'assetss/audio/foley'
RATE = 44100
REPORT = []

def read(name, speed=1.0, low=70.0, high=6000.0, trim=True):
    audio, rate = sf.read(SOURCE / name, always_2d=True)
    audio = audio.mean(axis=1)
    divisor = math.gcd(rate, RATE)
    audio = signal.resample_poly(audio, RATE // divisor, rate // divisor)
    if speed != 1.0:
        audio = signal.resample(audio, round(len(audio) / speed))
    audio -= audio.mean()
    for kind, frequency in [('highpass', low), ('lowpass', high)]:
        if frequency:
            audio = signal.sosfilt(signal.butter(2, frequency, kind, fs=RATE, output='sos'), audio)
    if trim:
        above = np.flatnonzero(np.abs(audio) > np.max(np.abs(audio)) * 0.006)
        audio = audio[max(0, above[0] - 220):min(len(audio), above[-1] + 1764)]
    return audio

def normalize(audio, peak_db=-6.0):
    return audio * (10 ** (peak_db / 20) / max(np.max(np.abs(audio)), 1e-8))

def fade(audio, attack=0.004, release=0.025):
    audio = audio.copy()
    for duration, reverse in [(attack, False), (release, True)]:
        count = min(int(duration * RATE), len(audio) // 2)
        if not count:
            continue
        envelope = np.linspace(0, 1, count)
        if reverse:
            audio[-count:] *= envelope[::-1]
        else:
            audio[:count] *= envelope
    return audio

def loop(audio, overlap=0.20):
    count = min(round(overlap * RATE), len(audio) // 4)
    phase = np.linspace(0, 1, count)
    # Linear crossfade avoids the power bump equal-power fades give correlated hum.
    join = audio[-count:] * (1 - phase) + audio[:count] * phase
    return np.concatenate([audio[count:-count], join])

def layers(duration, *items):
    audio = np.zeros(round(duration * RATE))
    for offset, clip, gain in items:
        start = round(offset * RATE)
        count = min(len(clip), len(audio) - start)
        audio[start:start + count] += clip[:count] * gain
    return audio

def write(name, audio, sources, looping=False, peak=-6.0):
    audio = normalize(audio, peak)
    if not looping:
        audio = fade(audio)
    audio = normalize(stereo(audio, looping=looping), peak)
    destination = DESTINATION / (name + '.ogg')
    # FFmpeg's encoder also handles very low, narrow-band machinery reliably.
    # Some Windows libsndfile builds overflow in their native Vorbis encoder.
    if not np.isfinite(audio).all():
        raise ValueError(f'Non-finite samples: {name}')
    with tempfile.TemporaryDirectory(prefix='echoes_foley_') as temporary:
        intermediate = Path(temporary) / 'source.wav'
        sf.write(intermediate, audio, RATE, subtype='PCM_16')
        subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-i', str(intermediate), '-c:a', 'libvorbis', '-q:a', '4', str(destination)], check=True)
    decoded, _ = sf.read(destination)
    actual_peak = float(np.max(np.abs(decoded)))
    if not np.isfinite(decoded).all() or actual_peak >= 0.90:
        raise ValueError(f'Invalid/clipping output: {name}')
    REPORT.append({'file': destination.name, 'sources': sources, 'loop': looping, 'channels':2, 'duration': round(len(audio)/RATE, 4), 'peak_dbfs': round(20*np.log10(actual_peak), 2), 'rms_dbfs': round(20*np.log10(max(float(np.sqrt(np.mean(decoded**2))), 1e-8)), 2), 'seam_delta': round(float(np.max(np.abs(decoded[0]-decoded[-1]))), 6) if looping else None, 'bytes': destination.stat().st_size, 'sha256': hashlib.sha256(destination.read_bytes()).hexdigest()})

def main():
    DESTINATION.mkdir(parents=True, exist_ok=True)
    for i in range(1, 4):
        write(f'key_0{i}', read(f'key_0{i}.wav', high=5200), [f'key_0{i}.wav'])
    for i in range(1, 3):
        write(f'detent_0{i}', read(f'detent_0{i}.wav', speed=0.85, high=4400), [f'detent_0{i}.wav'])
    for name in ['paper_raise', 'paper_lower']:
        write(name, read(name + '.mp3', low=160, high=6500), [name + '.mp3'])
    button = read('button.flac', speed=0.94, high=4200)
    latch = normalize(read('latch.flac', speed=0.77, high=3000))
    movement = normalize(read('movement.flac', speed=0.68, high=3200))
    ratchet = normalize(read('ratchet.flac', speed=0.90, high=3500))
    pressure = normalize(read('pressure_01.wav', speed=0.82, low=150, high=3800))
    soft_pressure = normalize(read('pressure_02.wav', low=180, high=2600))
    generator = read('generator.wav', low=90, high=1900, trim=False)
    write('radio_button', button, ['button.flac'])
    write('purge_press', read('toggle.wav', speed=0.87, high=3400), ['toggle.wav'])
    write('valve_turn', fade(layers(0.90, (0, ratchet, 0.75)), 0.01, 0.09), ['ratchet.flac'])
    write('filter_door', layers(1.60, (0, movement, 0.7), (0.50, ratchet, 0.35)), ['movement.flac', 'ratchet.flac'])
    write('filter_latch', latch, ['latch.flac'])
    write('pressure_release', soft_pressure[:round(RATE * 0.72)], ['pressure_02.wav'], peak=-9)
    write('purge_loop', loop(generator[round(RATE * 4):round(RATE * 11)]), ['generator.wav'], looping=True, peak=-9)
    fan = read('generator.wav', speed=0.92, low=90, high=850, trim=False)
    write('filter_run_loop', loop(fan[round(RATE * 5):round(RATE * 18)]), ['generator.wav'], looping=True, peak=-10)
    write('filter_restart', layers(1.2, (0, fade(generator[:round(RATE * 1.2)], 0.15, 0.3), 0.7), (0.05, button, 0.25)), ['generator.wav', 'button.flac'], peak=-9)
    servo = normalize(generator)
    write('capsule_close', layers(1.7, (0, fade(servo[:round(RATE * 1.5)], 0.08, 0.15), 0.20), (0, pressure, 0.5), (0.05, movement, 0.3), (1.32, latch, 0.6)), ['generator.wav', 'pressure_01.wav', 'movement.flac', 'latch.flac'])
    write('capsule_open', layers(1.2, (0, latch, 0.4), (0.10, soft_pressure, 0.55), (0.12, fade(servo[:round(RATE * 1.08)], 0.05, 0.2), 0.20)), ['latch.flac', 'pressure_02.wav', 'generator.wav'])
    write('airlock_vent', read('pressure_01.wav', speed=0.57, low=130, high=3900), ['pressure_01.wav'], peak=-8)
    write('airlock_slide', layers(0.80, (0, fade(servo[:round(RATE * 0.8)], 0.04, 0.09), 0.25), (0, movement, 0.45), (0.58, latch, 0.5)), ['generator.wav', 'movement.flac', 'latch.flac'])
    write('terminal_error', read('error.flac', speed=0.87, low=200, high=2300), ['error.flac'], peak=-10)
    write('terminal_confirm', layers(0.50, (0, button, 0.6), (0.17, button, 0.35)), ['button.flac'], peak=-9)
    warning = fade(read('alarm.ogg', speed=0.83, low=180, high=2000), 0.025, 0.10)
    write('oxygen_alarm_loop', layers(4.5, (0.08, warning, 1.0)), ['alarm.ogg'], looping=True, peak=-9)
    static = read('static.mp3', low=260, high=5100, trim=False)
    write('radio_static_loop', loop(static[round(RATE * 2):round(RATE * 15)]), ['static.mp3'], looping=True, peak=-10)
    (DESTINATION / 'build_manifest.json').write_text(json.dumps(REPORT, indent=2) + '\n', encoding='utf-8')
    print('FOLEY_BUILD_OK', len(REPORT), 'clips,', sum(item['bytes'] for item in REPORT), 'bytes')
    for item in REPORT:
        print(item['file'], item['duration'], 's, peak', item['peak_dbfs'], 'rms', item['rms_dbfs'])

if __name__ == '__main__':
    main()
