class_name AudioRoute
extends RefCounted
## Which output is Android (or the desktop) probably using, so a calibration can be remembered per
## device. current() -> {"id": stable key, "kind": speaker|wired|usb|bluetooth|other|unknown, "name"}.
## Android: asks AudioManager through Godot's AndroidRuntime/JavaClassWrapper bridge. If that is not
## available the route is "unknown" and device-change detection simply stays off.

## AudioDeviceInfo types, in the order Android prefers them for media.
const BLUETOOTH := [8, 26, 27]
const USB := [22, 11, 12]
const WIRED := [3, 4]
const SPEAKER := 2

## devices: [[type:int, name:String], ...] (portable, unit-tested)
static func pick(devices: Array) -> Dictionary:
    for group in [[BLUETOOTH, "bluetooth"], [USB, "usb"], [WIRED, "wired"]]:
        for d in devices:
            if group[0].has(d[0]):
                return {"id": group[1] + ":" + str(d[1]), "kind": group[1], "name": str(d[1])}
    for d in devices:
        if d[0] == SPEAKER:
            return {"id": "speaker", "kind": "speaker", "name": ""}
    return {}

static func current() -> Dictionary:
    if OS.get_name() != "Android":
        var out := AudioServer.output_device
        return {"id": "dev:" + out, "kind": "other", "name": out}
    var unknown := {"id": "default", "kind": "unknown", "name": ""}
    if not Engine.has_singleton("AndroidRuntime"):
        return unknown
    var runtime = Engine.get_singleton("AndroidRuntime")
    var activity = runtime.getActivity()
    if activity == null:
        return unknown
    var manager = activity.getSystemService("audio")
    if manager == null:
        return unknown
    var list = manager.getDevices(2)     # AudioManager.GET_DEVICES_OUTPUTS
    if typeof(list) != TYPE_ARRAY:
        return unknown
    var found: Array = []
    for dev in list:
        var label = dev.getProductName()
        var text := str(label)
        if typeof(label) == TYPE_OBJECT and label != null:
            text = str(label.toString())
        found.append([int(dev.getType()), text])
    var r := pick(found)
    return unknown if r.is_empty() else r
