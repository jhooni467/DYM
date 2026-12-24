"""Python stand-ins for the few Godot types the *portable* GDScript files use.
Used only by tools/gd2py.py + tools/tests (model tests). NOT part of the game."""
import math, functools, os

PI = math.pi
TAU = math.tau
INF = math.inf

def absf(x): return abs(x)
def absi(x): return abs(int(x))
def mini(a, b): return a if a < b else b
def maxi(a, b): return a if a > b else b
def minf(a, b): return a if a < b else b
def maxf(a, b): return a if a > b else b
def clampi(v, lo, hi): return lo if v < lo else (hi if v > hi else v)
def clampf(v, lo, hi): return lo if v < lo else (hi if v > hi else v)
def floorf(x): return float(math.floor(x))
def ceilf(x): return float(math.ceil(x))
def roundf(x): return float(math.floor(x + 0.5)) if x >= 0 else -float(math.floor(-x + 0.5))
def floori(x): return int(math.floor(x))
def snappedf(x, s): return round(x / s) * s
def sqrt(x): return math.sqrt(x)
def log(x): return math.log(x)
def exp(x): return math.exp(x)
def pow_(a, b): return a ** b
def idiv(a, b): return a // b
def sin(x): return math.sin(x)
def cos(x): return math.cos(x)
def lerpf(a, b, t): return a + (b - a) * t
def deg_to_rad(d): return d * math.pi / 180.0
def fposmod(a, b): return a - b * math.floor(a / b)


class Arr(list):
    def size(self): return len(self)
    def is_empty(self): return len(self) == 0
    def back(self): return self[-1]
    def front(self): return self[0]
    def pop_back(self): return self.pop()
    def pop_front(self): return self.pop(0)
    def append_array(self, o): self.extend(o)
    def remove_at(self, i): del self[i]
    def has(self, v): return v in self
    def duplicate(self, deep=False): return Arr(list(self))
    def slice(self, b, e=None): return Arr(self[b:e])
    def sort_custom(self, f): self.sort(key=functools.cmp_to_key(lambda a, b: -1 if f(a, b) else (1 if f(b, a) else 0)))
    def find(self, v): return self.index(v) if v in self else -1
    def resize(self, n):
        if n < len(self): del self[n:]
        else: self.extend([None] * (n - len(self)))


class Dict(dict):
    def has(self, k): return k in self
    def erase(self, k): return self.pop(k, None) is not None
    def is_empty(self): return len(self) == 0
    def size(self): return len(self)
    def keys(self): return Arr(list(dict.keys(self)))
    def values(self): return Arr(list(dict.values(self)))
    def duplicate(self, deep=False): return Dict(self)


class PackedByteArray(bytearray):
    def size(self): return len(self)
    def is_empty(self): return len(self) == 0
    def resize(self, n):
        if n < len(self): del self[n:]
        else: self.extend(bytes(n - len(self)))
    def slice(self, b, e=None):
        n = len(self)
        if e is None: e = n
        if b < 0: b += n
        if e < 0: e += n
        b = max(0, min(b, n)); e = max(b, min(e, n))
        return PackedByteArray(self[b:e])
    def append_array(self, o): self.extend(o)
    def decode_u8(self, i): return self[i]
    def decode_u16(self, i): return self[i] | (self[i + 1] << 8)
    def decode_u32(self, i): return int.from_bytes(self[i:i + 4], 'little')
    def decode_s16(self, i): return int.from_bytes(self[i:i + 2], 'little', signed=True)
    def decode_s32(self, i): return int.from_bytes(self[i:i + 4], 'little', signed=True)
    def decode_float(self, i):
        import struct; return struct.unpack('<f', bytes(self[i:i+4]))[0]
    def decode_double(self, i):
        import struct; return struct.unpack('<d', bytes(self[i:i+8]))[0]
    def decode_u64(self, i): return int.from_bytes(self[i:i + 8], 'little')
    def encode_u8(self, i, v): self[i] = v & 0xFF
    def encode_s16(self, i, v): self[i:i + 2] = int(v).to_bytes(2, 'little', signed=True)
    def encode_u16(self, i, v): self[i:i + 2] = int(v & 0xFFFF).to_bytes(2, 'little')
    def encode_u32(self, i, v): self[i:i + 4] = int(v & 0xFFFFFFFF).to_bytes(4, 'little')
    def get_string_from_ascii(self): return bytes(self).decode('latin-1')
    def get_string_from_utf16(self): return bytes(self).decode('utf-16-le', errors='replace')
    def get_string_from_utf8(self): return bytes(self).decode('utf-8', errors='replace')
    def fill(self, v):
        for i in range(len(self)): self[i] = v
    def duplicate(self): return PackedByteArray(self)


class PackedInt32Array(list):
    def size(self): return len(self)
    def is_empty(self): return len(self) == 0
    def resize(self, n):
        if n < len(self): del self[n:]
        else: self.extend([0] * (n - len(self)))
    def append_array(self, o): self.extend(o)
    def fill(self, v):
        for i in range(len(self)): self[i] = v

PackedFloat32Array = PackedInt32Array


class FileAccess:
    READ = 1; WRITE = 2; READ_WRITE = 3
    def __init__(self, f, path): self._f = f; self._eof = False; self.path = path
    @staticmethod
    def open(path, mode):
        try:
            m = {1: 'rb', 2: 'wb', 3: 'r+b'}[mode]
            return FileAccess(open(path, m), path)
        except OSError:
            return None
    @staticmethod
    def file_exists(p): return os.path.exists(p)
    def get_buffer(self, n):
        b = self._f.read(n)
        if len(b) < n: self._eof = True
        return PackedByteArray(b)
    def store_buffer(self, b): self._f.write(bytes(b))
    def seek(self, p): self._f.seek(p); self._eof = False
    def seek_end(self, off=0): self._f.seek(off, 2)
    def get_position(self): return self._f.tell()
    def get_length(self):
        p = self._f.tell(); self._f.seek(0, 2); n = self._f.tell(); self._f.seek(p); return n
    def eof_reached(self): return self._eof
    def close(self): self._f.close()


class Vector2:
    def __init__(self, x=0.0, y=0.0): self.x = float(x); self.y = float(y)
    def __add__(s, o): return Vector2(s.x + o.x, s.y + o.y)
    def __sub__(s, o): return Vector2(s.x - o.x, s.y - o.y)
    def __mul__(s, k): return Vector2(s.x * k, s.y * k) if not isinstance(k, Vector2) else Vector2(s.x * k.x, s.y * k.y)
    __rmul__ = __mul__
    def __truediv__(s, k): return Vector2(s.x / k, s.y / k)
    def __neg__(s): return Vector2(-s.x, -s.y)
    def __repr__(s): return f"V({s.x:.2f},{s.y:.2f})"
    def distance_to(s, o): return math.hypot(s.x - o.x, s.y - o.y)
    def lerp(s, o, t): return Vector2(s.x + (o.x - s.x) * t, s.y + (o.y - s.y) * t)
Vector2.ZERO = Vector2(0, 0)


class Rect2:
    def __init__(self, a, b=None, c=None, d=None):
        if c is not None:
            self.position = Vector2(a, b); self.size = Vector2(c, d)
        else:
            self.position = a; self.size = b
    @property
    def end(self): return self.position + self.size
    def grow(self, m): return Rect2(self.position - Vector2(m, m), self.size + Vector2(2 * m, 2 * m))
    def get_center(self): return self.position + self.size * 0.5


class Color:
    def __init__(self, r=0.0, g=0.0, b=0.0, a=1.0):
        if isinstance(r, str):
            h = r.lstrip('#'); r, g, b = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]; a = 1.0
        self.r, self.g, self.b, self.a = r, g, b, a
    def lerp(s, o, t): return Color(s.r + (o.r - s.r) * t, s.g + (o.g - s.g) * t, s.b + (o.b - s.b) * t, s.a + (o.a - s.a) * t)
    def lightened(s, k): return Color(s.r + (1 - s.r) * k, s.g + (1 - s.g) * k, s.b + (1 - s.b) * k, s.a)
    def darkened(s, k): return Color(s.r * (1 - k), s.g * (1 - k), s.b * (1 - k), s.a)
    def get_luminance(s): return 0.2126 * s.r + 0.7152 * s.g + 0.0722 * s.b
    def __repr__(s): return f"C({s.r:.2f},{s.g:.2f},{s.b:.2f},{s.a:.2f})"
Color.WHITE = Color(1, 1, 1, 1)
Color.BLACK = Color(0, 0, 0, 1)
Color.TRANSPARENT = Color(0, 0, 0, 0)


class PackedVector2Array(list):
    def size(self): return len(self)


class Control:
    """Minimal CanvasItem: subclasses draw through a recorder (see tools/tests/render_*.py)."""
    def __init__(self):
        self.size = Vector2(0, 0)
        self.ops = []
    def queue_redraw(self): pass
    def draw_line(self, a, b, c, w=1.0, aa=False): self.ops.append(("line", a, b, c, w))
    def draw_rect(self, r, c, filled=True, w=1.0): self.ops.append(("rect", r, c, filled, w))
    def draw_circle(self, p, r, c): self.ops.append(("circle", p, r, c))
    def draw_arc(self, p, r, a0, a1, n, c, w=1.0, aa=False): self.ops.append(("arc", p, r, a0, a1, c, w))
    def draw_colored_polygon(self, pts, c): self.ops.append(("poly", list(pts), c))
    def draw_polyline(self, pts, c, w=1.0, aa=False): self.ops.append(("polyline", list(pts), c, w))
    def draw_style_box(self, sb, r):
        import copy
        self.ops.append(("sb", copy.copy(sb), r))  # Godot draws immediately; snapshot the shared StyleBox

class RefCounted: pass


class StyleBoxFlat:
    def __init__(self):
        self.bg_color = Color(0, 0, 0, 0); self.corner = 0; self.border = 0; self.border_color = Color(0, 0, 0, 0)
        self.draw_center = True; self.anti_aliasing = True; self.shadow_size = 0; self.shadow_color = Color(0, 0, 0, 0)
    def set_corner_radius_all(self, r): self.corner = r
    def set_border_width_all(self, w): self.border = w
