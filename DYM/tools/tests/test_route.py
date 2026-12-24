"""AudioRoute.pick (shipped code): which output's calibration to use. The Android query itself can
only be verified on a device."""
from loadgd import load
ns = load("AudioRoute")
R, A = ns["AudioRoute"], ns["Arr"]
fails = 0
def check(name, devs, kind, ident):
    global fails
    r = R.pick(A([A(d) for d in devs]))
    ok = r.get("kind") == kind and r.get("id") == ident
    print(("PASS  " if ok else "FAIL  ") + name + f"  [{r.get('id')}]")
    fails += 0 if ok else 1
check("built-in speaker only", [[1, "earpiece"], [2, "Pixel"]], "speaker", "speaker")
check("Bluetooth A2DP wins over speaker", [[2, "Pixel"], [8, "JBL Flip"]], "bluetooth", "bluetooth:JBL Flip")
check("wired headphones", [[2, "Pixel"], [4, "h2w"]], "wired", "wired:h2w")
check("USB beats wired", [[3, "h2w"], [22, "USB-C DAC"]], "usb", "usb:USB-C DAC")
r = R.pick(A([]))
print(("PASS  " if not r else "FAIL  ") + "no devices -> unknown"); fails += 1 if r else 0
raise SystemExit(1 if fails else 0)
