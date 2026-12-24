"""Loads portable GDScript files (transpiled on the fly) into one namespace for tests."""
import os, sys, glob
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import gd2py

def load(*names, intdiv=None):
    ns = {}
    exec("from gdshim import *", ns)
    for n in names:
        p = glob.glob(os.path.join(ROOT, "scripts", "**", n + ".gd"), recursive=True)[0]
        code = gd2py.transpile(p, intdiv.get(n, False) if intdiv else False)
        exec(compile(code, p, "exec"), ns)
    return ns
