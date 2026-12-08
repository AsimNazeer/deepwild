#!/usr/bin/env python3
"""Lists in-game message texts (notices, toasts, Lang.f/Lang.t templates,
death messages) that data/lang/<code>.json does not translate yet."""
import re, os, json, glob, sys
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
PAT = [r'notice\.emit\("((?:[^"\\]|\\.)*)"', r'toast\("((?:[^"\\]|\\.)*)"', r'Lang\.[ft]\("((?:[^"\\]|\\.)*)"',
       r'return "((?:[^"\\]|\\.)*)"$', r'"(%s needs[^"]*)"', r'"text": "([^"]*)"', r'"name": "([^"]*)"']
FILES = ["scripts/**/*.gd"]
def messages():
    out = []
    for path in glob.glob(os.path.join(root, "scripts/**/*.gd"), recursive=True):
        for line in open(path, encoding="utf-8"):
            for i, p in enumerate(PAT):
                if i == 3 and "death_message" not in path and not line.strip().startswith('"'):
                    pass
                for m in re.finditer(p, line.strip()):
                    t = m.group(1).encode().decode("unicode_escape") if "\\" in m.group(1) else m.group(1)
                    if i == 3 and not path.endswith("vitals.gd"):
                        continue
                    if i >= 5 and not path.endswith("enchanting.gd"):
                        continue
                    if t and t not in out:
                        out.append(t)
    return out
if __name__ == "__main__":
    have = {}
    for c in ("ur", "es"):
        have[c] = json.load(open(os.path.join(root, "data/lang/%s.json" % c), encoding="utf-8"))
        have[c].update(json.load(open(os.path.join(root, "data/lang/%s_names.json" % c), encoding="utf-8")))
    for t in messages():
        if t not in have["ur"] or t not in have["es"]:
            print(json.dumps(t, ensure_ascii=False))
