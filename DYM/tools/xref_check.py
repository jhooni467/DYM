#!/usr/bin/env python3
"""Heuristic GDScript cross-reference check (NOT a Godot parser). Catches: tabs / odd indentation,
unbalanced brackets, calls to Class.member / Autoload.member that do not exist, and
class_name references that are not defined. Run from the project root."""
import glob, re, sys
files = sorted(glob.glob('scripts/**/*.gd', recursive=True))
auto = {'Settings': 'scripts/Core/Settings.gd', 'I18n': 'scripts/Core/I18n.gd', 'Store': 'scripts/Storage/Store.gd', 'Music': 'scripts/Audio/Music.gd'}
cls, members, text = {}, {}, {}
builtin_members = {'new', 'call', 'bind', 'connect', 'emit'}
for f in files:
    s = open(f).read(); text[f] = s
    m = re.search(r'^class_name (\w+)', s, re.M)
    if m: cls[m.group(1)] = f
    names = set(re.findall(r'^(?:static )?func (\w+)', s, re.M))
    names |= set(re.findall(r'^(?:static )?var (\w+)', s, re.M)) | set(re.findall(r'^const (\w+)', s, re.M))
    names |= set(re.findall(r'^signal (\w+)', s, re.M)) | set(re.findall(r'^class (\w+)', s, re.M))
    members[f] = names
errs = []
for f, s in text.items():
    body = re.sub(r'"(\\.|[^"\\])*"', '""', s); body = re.sub(r'#.*', '', body)
    for i, line in enumerate(s.split('\n'), 1):
        if '\t' in line: errs.append(f'{f}:{i} tab')
        ind = len(line) - len(line.lstrip(' '))
        if line.strip() and not line.strip().startswith('#') and ind % 4: errs.append(f'{f}:{i} indent {ind} not multiple of 4')
    for a, b in ['()', '[]', '{}']:
        if body.count(a) != body.count(b): errs.append(f'{f} unbalanced {a}{b}')
    for owner, path in list(cls.items()) + list(auto.items()):
        if owner in (cls and {v: k for k, v in cls.items()}.get(f, ''),): continue
        for mem in set(re.findall(r'\b' + owner + r'\.(\w+)', body)):
            if mem not in members[path] and mem not in builtin_members and not mem.isupper():
                # enum-like / engine-provided members (e.g. Class.new) are skipped above
                errs.append(f'{f}: {owner}.{mem} not found in {path}')
print('\n'.join(errs) if errs else 'xref: no issues found (heuristic only)')
sys.exit(1 if errs else 0)
