#!/usr/bin/env python3
"""Copy bundled content without rewriting questions, answers or source metadata."""
from pathlib import Path
import argparse
import shutil
root = Path(__file__).resolve().parent
source = root.parent.parent / 'src' / 'content'
files = [source / name for name in ['germany-module.json', 'germany-reviewed-sources.json', 'source-snapshots.json']]
files += list((source / 'authored').glob('*.json'))
files += list((source / 'localization').glob('locale-*.json'))
files += list((source / 'visuals').glob('*.json'))
files += list((source / 'understanding').glob('*.json'))
files += list((source / 'question-banks').glob('*.json')) + [source / 'question-banks' / 'NOTICE.md']
parser = argparse.ArgumentParser()
parser.add_argument('--check', action='store_true')
args = parser.parse_args()
for original in files:
    destination = root / 'Resources' / original.name
    if args.check:
        if not destination.exists() or original.read_bytes() != destination.read_bytes():
            raise SystemExit(f'Content differs: {original.name}')
    else:
        shutil.copyfile(original, destination)
print(f'{len(files)} content files match' if args.check else f'Copied {len(files)} content files')
