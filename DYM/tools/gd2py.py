#!/usr/bin/env python3
"""Transpiles the *portable subset* of GDScript used by DYM's pure-logic files to Python so
that the exact shipped source can be unit-tested outside Godot (tools/tests).

Portable subset (enforced by errors below): no `match`, no lambdas, no signals/await,
no inner classes, `/` only where integer division is intended (use --intdiv) or on floats,
no locals that shadow class members. Everything else (if/elif/while/for-range, typed vars,
dict/array literals, static funcs) is mechanically translated.

This is NOT a GDScript interpreter: it proves the logic, not Godot API usage or parse validity."""
import re, sys, os

TOKEN_RE = re.compile(r'''
   (?P<str>"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')
 | (?P<comment>\#.*)
 | (?P<num>0x[0-9a-fA-F]+|\d+\.\d*(?:[eE][-+]?\d+)?|\.\d+|\d+(?:[eE][-+]?\d+)?)
 | (?P<id>[A-Za-z_]\w*)
 | (?P<op>:=|->|==|!=|<=|>=|<<=|>>=|<<|>>|\+=|-=|\*=|/=|%=|&=|\|=|\^=|\.\.|[-+*/%<>=!&|^~()\[\]{},.:;@])
 | (?P<ws>\s+)
''', re.X)

PYRESERVED = {"from", "lambda", "global", "del", "def", "class", "with", "yield", "try", "except", "raise", "import", "assert", "nonlocal", "async"}

def pyname(n):
    return n + "_" if n in PYRESERVED else n


WORDMAP = {"true": "True", "false": "False", "null": "None"}
KEYWORDS = {"if", "elif", "else", "while", "for", "in", "and", "or", "not", "return", "break", "continue",
            "pass", "var", "const", "func", "static", "True", "False", "None", "is", "self"}
LITERAL_BEFORE = {"return", "in", "and", "or", "not", "if", "else", "elif", "while", "for", "is"}
CONTROL_API = {"draw_line", "draw_rect", "draw_circle", "draw_arc", "draw_colored_polygon",
               "draw_polyline", "draw_style_box", "size", "queue_redraw"}


class Err(Exception):
    pass


def split_top(s, sep=','):
    out, depth, cur, q = [], 0, '', None
    for ch in s:
        if q:
            cur += ch
            if ch == q: q = None
            continue
        if ch in '"\'':
            q = ch; cur += ch; continue
        if ch in '([{': depth += 1
        if ch in ')]}': depth -= 1
        if ch == sep and depth == 0:
            out.append(cur); cur = ''
        else:
            cur += ch
    if cur.strip(): out.append(cur)
    return out


def tokens(text):
    pos = 0
    out = []
    while pos < len(text):
        m = TOKEN_RE.match(text, pos)
        if not m:
            raise Err(f"cannot tokenize at: {text[pos:pos+30]!r}")
        out.append((m.lastgroup, m.group()))
        pos = m.end()
    return out


class Transpiler:
    def __init__(self, src, intdiv=False, fname="?"):
        self.lines = src.split("\n")
        self.intdiv = intdiv
        self.fname = fname
        self.cls = None
        self.base = None
        self.members = set()
        self.consts = set()
        self.static_names = set()
        self.stack = []  # bracket stack across lines

    def err(self, i, msg):
        raise Err(f"{self.fname}:{i+1}: {msg}")

    def prescan(self):
        for ln in self.lines:
            m = re.match(r'^class_name\s+(\w+)', ln)
            if m: self.cls = m.group(1)
            m = re.match(r'^extends\s+(\w+)', ln)
            if m: self.base = m.group(1)
            m = re.match(r'^(?:static\s+)?var\s+(\w+)', ln)
            if m: self.members.add(m.group(1))
            m = re.match(r'^const\s+(\w+)', ln)
            if m:
                self.members.add(m.group(1)); self.consts.add(m.group(1))
            m = re.match(r'^(static\s+)?func\s+(\w+)', ln)
            if m:
                self.members.add(m.group(2))
                if m.group(1): self.static_names.add(m.group(2))
        if not self.cls:
            raise Err(f"{self.fname}: no class_name")
        if self.base in ("Control", "Node2D", "CanvasItem"):
            self.members |= CONTROL_API

    # ---- expression transform ---------------------------------------------------------
    def expr(self, text, i, prefix_mode):
        """prefix_mode: None (no member prefix), 'self', or 'cls' (inside a static func)."""
        toks = tokens(text)
        out = []
        sig = []  # previous significant output kinds/text
        n = len(toks)
        k = 0
        while k < n:
            kind, t = toks[k]
            if kind == 'comment':
                k += 1; continue
            if kind == 'ws':
                out.append(t); k += 1; continue
            if kind == 'str':
                out.append(t); sig.append((kind, t)); k += 1; continue
            if kind == 'num':
                out.append(t); sig.append((kind, t)); k += 1; continue
            if kind == 'id':
                if t == 'func': self.err(i, "lambda / nested func not portable")
                if t == 'match': self.err(i, "match not portable")
                if t in ('await', 'signal'): self.err(i, f"{t} not portable")
                prev = sig[-1] if sig else (None, None)
                # Name.new(  ->  Name(
                if k + 2 < n and toks[k + 1] == ('op', '.') and toks[k + 2] == ('id', 'new'):
                    out.append(t); sig.append((kind, t)); k += 3
                    continue
                if t in WORDMAP:
                    out.append(WORDMAP[t]); sig.append(('id', WORDMAP[t])); k += 1; continue
                if prev == ('op', '.'):
                    out.append(t); sig.append((kind, t)); k += 1; continue
                if t in PYRESERVED:
                    t = t + "_"
                if prefix_mode and t in self.members and t not in KEYWORDS:
                    if t in self.consts and prefix_mode == 'cls':
                        out.append(self.cls + "." + t)
                    elif prefix_mode == 'cls':
                        out.append(self.cls + "." + t)
                    else:
                        out.append("self." + t)
                else:
                    out.append(t)
                sig.append((kind, t)); k += 1; continue
            # operators
            if t == '/' and self.intdiv:
                out.append('//'); sig.append(('op', t)); k += 1; continue
            if t == '/=' and self.intdiv:
                out.append('//='); sig.append(('op', t)); k += 1; continue
            if t == '[':
                prev = sig[-1] if sig else (None, None)
                is_index = prev[0] in ('id', 'num', 'str') and prev[1] not in LITERAL_BEFORE or prev[1] in (')', ']', '}')
                self.stack.append('idx' if is_index else 'arr')
                out.append('[' if is_index else 'Arr([')
                sig.append(('op', '[')); k += 1; continue
            if t == ']':
                kind2 = self.stack.pop() if self.stack else 'idx'
                out.append(']' if kind2 == 'idx' else '])')
                sig.append(('op', ']')); k += 1; continue
            if t == '{':
                self.stack.append('dict'); out.append('Dict({'); sig.append(('op', '{')); k += 1; continue
            if t == '}':
                if self.stack: self.stack.pop()
                out.append('})'); sig.append(('op', '}')); k += 1; continue
            if t == '(':
                self.stack.append('par'); out.append('('); sig.append(('op', '(')); k += 1; continue
            if t == ')':
                if self.stack: self.stack.pop()
                out.append(')'); sig.append(('op', ')')); k += 1; continue
            if t in ('&&', '||'):
                self.err(i, "use and/or")
            out.append(t); sig.append(('op', t)); k += 1
        return "".join(out)

    def params(self, raw):
        res, names = [], []
        for p in split_top(raw):
            p = p.strip()
            if not p: continue
            m = re.match(r'^(\w+)\s*(?::\s*[\w\.\[\]]+)?\s*(?::=|=)\s*(.*)$', p)
            if m:
                d = re.sub(r'\b(true|false|null)\b', lambda x: WORDMAP[x.group(1)], m.group(2))
                res.append(f"{pyname(m.group(1))}={d}"); names.append(m.group(1)); continue
            m = re.match(r'^(\w+)\s*(?::\s*[\w\.\[\]]+)?$', p)
            if not m: raise Err(f"bad param {p!r}")
            res.append(pyname(m.group(1))); names.append(m.group(1))
        return res, names

    def run(self):
        self.prescan()
        consts, init, body = [], [], []
        scope_names = set()
        cur_static = False
        in_func = False
        cont = None  # (target list, prefix mode) of the statement currently spanning several lines
        for i, ln in enumerate(self.lines):
            raw = ln.rstrip()
            if self.stack:  # continuation of a multi-line statement
                cont[0].append(self.expr(raw, i, cont[1]))
                continue
            s = raw.strip()
            if not s or s.startswith('#'):
                continue
            if re.match(r'^(class_name|extends|signal)\b', s) or s.startswith('@'):
                continue
            indent = len(raw) - len(raw.lstrip(' '))
            mode = 'cls' if cur_static else 'self'
            target, tmode = body, mode
            m = re.match(r'^(static\s+)?func\s+(\w+)\s*\((.*)\)\s*(?:->\s*[^:]+)?:\s*$', s)
            if m and indent == 0:
                in_func = True
                cur_static = bool(m.group(1))
                plist, pnames = self.params(m.group(3))
                for pn in pnames:
                    if pn in self.members: self.err(i, f"param {pn} shadows a member")
                scope_names = set(pnames)
                if cur_static:
                    body.append("@staticmethod")
                    body.append(f"def {m.group(2)}({', '.join(plist)}):")
                else:
                    body.append(f"def {m.group(2)}({', '.join(['self'] + plist)}):")
                continue
            line_out = None
            m = re.match(r'^(static\s+)?const\s+(\w+)\s*(?::\s*[\w\.\[\]]+)?\s*(?::=|=)\s*(.*)$', s)
            if m and indent == 0:
                in_func = False
                target, tmode = consts, None
                line_out = f"{m.group(2)} = " + self.expr(m.group(3), i, None)
            if line_out is None:
                m = re.match(r'^static\s+var\s+(\w+)\s*(?::\s*[\w\.\[\]]+)?\s*(?:(?::=|=)\s*(.*))?$', s)
                if m and indent == 0:
                    in_func = False
                    target, tmode = consts, None
                    line_out = f"{m.group(1)} = " + (self.expr(m.group(2), i, None) if m.group(2) is not None else "None")
            if line_out is None:
                m = re.match(r'^var\s+(\w+)\s*(?::\s*[\w\.\[\]]+)?\s*(?:(?::=|=)\s*(.*))?$', s)
                if m and indent == 0:
                    in_func = False
                    target, tmode = init, 'self'
                    rhs = self.expr(m.group(2), i, 'self') if m.group(2) is not None else "None"
                    line_out = f"self.{m.group(1)} = {rhs}"
            if line_out is None:
                if not in_func:
                    self.err(i, f"unexpected top-level statement: {s[:50]}")
                pad = " " * indent
                m = re.match(r'^var\s+(\w+)\s*(?::\s*[\w\.\[\]]+)?\s*(?:(?::=|=)\s*(.*))?$', s)
                if m:
                    name = m.group(1)
                    if name in self.members: self.err(i, f"local {name} shadows a member")
                    scope_names.add(name)
                    rhs = self.expr(m.group(2), i, mode) if m.group(2) is not None else "None"
                    line_out = f"{pad}{pyname(name)} = {rhs}"
                else:
                    m = re.match(r'^for\s+(\w+)\s*(?::\s*\w+)?\s+in\s+(.*):\s*$', s)
                    if m:
                        name = m.group(1)
                        if name in self.members: self.err(i, f"loop var {name} shadows a member")
                        line_out = f"{pad}for {pyname(name)} in {self.expr(m.group(2), i, mode)}:"
                    else:
                        line_out = pad + self.expr(s, i, mode)
            target.append(line_out)
            cont = (target, tmode)
        out = ["# generated by tools/gd2py.py - do not edit", "from gdshim import *", "import math", ""]
        base = f"({self.base})" if self.base in ("Control", "Node2D", "CanvasItem") else ""
        out.append(f"class {self.cls}{base}:")
        for c in consts: out.append("    " + c)
        out.append("    def __init__(self):")
        if base: out.append("        Control.__init__(self)")
        for l in init: out.append("        " + l)
        out.append("        pass")
        for l in body: out.append("    " + l if l else l)
        return "\n".join(out) + "\n"


def transpile(path, intdiv=False):
    src = open(path).read()
    return Transpiler(src, intdiv, os.path.basename(path)).run()


if __name__ == "__main__":
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument("files", nargs="+")
    ap.add_argument("--intdiv", action="store_true")
    ap.add_argument("-o", "--out", default="-")
    a = ap.parse_args()
    for f in a.files:
        code = transpile(f, a.intdiv)
        if a.out == "-": print(code)
        else:
            os.makedirs(a.out, exist_ok=True)
            open(os.path.join(a.out, os.path.basename(f)[:-3] + ".py"), "w").write(code)
