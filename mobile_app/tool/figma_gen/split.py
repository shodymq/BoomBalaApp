#!/usr/bin/env python3
"""split.py batch.json slug=id ... -> dumps/<slug>.json"""
import json, os, sys
d = json.load(open(sys.argv[1]))
base = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'dumps')
for pair in sys.argv[2:]:
    slug, fid = pair.split('=')
    json.dump(d[fid], open(os.path.join(base, slug + '.json'), 'w'), ensure_ascii=False, separators=(',', ':'))
    print('wrote', slug)
