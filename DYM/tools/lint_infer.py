#!/usr/bin/env python3
"""Heuristic (NOT a Godot parser): lists `var x := <expr>` whose type Godot probably cannot infer
(Variant), which is a parse error. Looks for subscripts of untyped containers, Dictionary.get,
Variant-returning global functions and references to untyped variables."""
import re, glob, os, sys
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
VARIANT_FUNCS = r"\b(?<![\.\w])(min|max|abs|clamp|lerp|round|floor|ceil|snapped|sign|wrap|posmod_)\("
CASTS = r"^(int|float|str|bool|Vector2|Vector2i|Color|Rect2|PackedByteArray|PackedStringArray|PackedFloat32Array|PackedInt32Array|absf|absi|maxf|maxi|minf|mini|clampf|clampi|floorf|ceilf|roundf|floori|randf|randi|sqrt|sin|cos|pow|fposmod|linear_to_db)\("
files = sorted(glob.glob(f"{ROOT}/scripts/**/*.gd", recursive=True))
ret_untyped = set()
for f in files:
    for m in re.finditer(r"^(?:static )?func (\w+)\([^\n]*\)\s*:\s*$", open(f).read(), re.M):
        ret_untyped.add(m.group(1))
found = 0
for f in files:
    src = open(f).read()
    packed = set(re.findall(r"\b(\w+)\s*(?::\s*Packed\w+Array|:?=\s*Packed\w+Array\()", src))
    untyped = set()
    for i, raw in enumerate(src.split("\n"), 1):
        line = re.sub(r'"(\\.|[^"\\])*"', '""', raw); line = re.sub(r"#.*", "", line)
        if re.match(r"^(static )?func ", line.strip()):
            untyped = set(re.findall(r"^var (\w+)(?:\s*=|\s*$)", src, re.M))  # untyped members
            params = re.search(r"\((.*)\)", line)
            if params:
                for p in params.group(1).split(","):
                    p = p.strip()
                    if p and ":" not in p: untyped.add(p.split("=")[0].strip())
        for m in re.finditer(r"\bvar (\w+)\s*=", line): untyped.add(m.group(1))
        for m in re.finditer(r"\bfor (\w+) in (.+):", line):
            it = m.group(2)
            if not re.match(r"^(range\(|\d+$)", it): untyped.add(m.group(1))
        m = re.search(r"\bvar (\w+)\s*:=\s*(.+)$", line)
        if not m: continue
        rhs = m.group(2).strip()
        if re.match(CASTS, rhs) and not re.search(r"\)\s*[-+*/]", rhs): continue
        why = []
        for s in re.finditer(r"(\w+)\[", rhs):
            if s.group(1) not in packed: why.append(f"subscript of {s.group(1)}")
        if re.search(r"\.get\(", rhs): why.append(".get()")
        if re.search(VARIANT_FUNCS, rhs): why.append("Variant global function")
        for u in untyped:
            if re.search(r"(?<![\.\w])" + u + r"(?![\w(])", rhs) and not re.match(r"^\"\"", rhs): why.append(f"untyped '{u}'")
        for c in re.findall(r"(?<![\.\w])(\w+)\(", rhs):
            if c in ret_untyped: why.append(f"{c}() has no return type")
        if why:
            found += 1
            print(f"{os.path.relpath(f, ROOT)}:{i}: {raw.strip()[:100]}   <- {', '.join(sorted(set(why)))}")
print(f"{found} candidate(s)")
