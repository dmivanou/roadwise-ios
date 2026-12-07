#!/usr/bin/env python3
"""Export offline draft storyboards; no app assets or source banks are modified."""
from pathlib import Path
import argparse, json, shutil, subprocess
p=argparse.ArgumentParser()
p.add_argument('frames', type=Path)
a=p.parse_args()
root=Path(__file__).resolve().parents[2]
out=root/'content-authoring/visuals/previews'
out.mkdir(parents=True, exist_ok=True)
studies=json.loads((out.parent/'storyboards.json').read_text())['scenes']
ffmpeg=shutil.which('ffmpeg')
if not ffmpeg: raise SystemExit('ffmpeg required for optional storyboard export')
for i,study in enumerate(studies):
    folder=a.frames/f'scene-{i}'
    if len(list(folder.glob('*.png'))) != 144: raise SystemExit(f'Incomplete frames: {folder}')
    name=f'{i+1:02d}-{study["country"].lower()}'
    subprocess.run([ffmpeg,'-hide_banner','-loglevel','error','-y','-framerate','24','-i',str(folder/'%04d.png'),'-vf','scale=720:860','-c:v','libx264','-crf','20','-pix_fmt','yuv420p','-movflags','+faststart',str(out/f'{name}.mp4')],check=True)
    for phase,frame in [('before',30),('after',120)]:
        shutil.copyfile(folder/f'{frame:04d}.png',out/f'{name}-{phase}.png')
concat=out/'segments.txt'
concat.write_text(''.join(f"file '{i+1:02d}-{s['country'].lower()}.mp4'\n" for i,s in enumerate(studies)))
subprocess.run([ffmpeg,'-hide_banner','-loglevel','error','-y','-f','concat','-safe','0','-i',str(concat),'-c','copy','-movflags','+faststart',str(out/'roadwise-motion-studies.mp4')],check=True)
concat.unlink()
print(out/'roadwise-motion-studies.mp4')
