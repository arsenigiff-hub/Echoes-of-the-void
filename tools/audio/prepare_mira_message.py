"""Prepare the author's Mira take and a restrained onboard message notification."""
from pathlib import Path
import argparse, math, shutil, struct, subprocess, wave

ROOT = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser()
parser.add_argument('recording', type=Path)
args = parser.parse_args()
source = ROOT / 'audio_sources/mira_message_original.mp3'
source.parent.mkdir(parents=True, exist_ok=True)
if args.recording.resolve() != source.resolve():
    shutil.copy2(args.recording, source)
output = ROOT / 'assetss/audio/intro'
subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-i', str(source),
    '-af', 'highpass=f=140,lowpass=f=6200,equalizer=f=350:t=q:w=0.8:g=-1.2,'
    'equalizer=f=2300:t=q:w=0.9:g=1.0,loudnorm=I=-19:TP=-2:LRA=9',
    '-ac', '1', '-ar', '44100', '-c:a', 'pcm_s16le', str(output / 'mira_message.wav')], check=True)
rate = 44100
samples = []
for i in range(int(rate * .55)):
    t = i / rate
    value = 0.0
    for start, frequency in [(0, 660), (.20, 880)]:
        u = t - start
        if 0 <= u < .24:
            envelope = min(1, u / .012) * math.exp(-u * 15) * min(1, (.24-u)/.025)
            value += .17 * envelope * math.sin(2 * math.pi * frequency * u)
    samples.append(struct.pack('<h', round(value * 32767)))
with wave.open(str(output / 'message_received.wav'), 'wb') as recording:
    recording.setparams((1, 2, rate, 0, 'NONE', 'not compressed'))
    recording.writeframes(b''.join(samples))
