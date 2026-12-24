class_name EditorGuide
extends RefCounted
## First-use guide for the editor: four short pages with the same icons the toolbar uses.
## Shown automatically once (Settings.guide_seen) and again from the "?" button.

## Each page: [title key, intro key, rows of [icon kind, text key]]
const PAGES := [
    ["guide.p1_t", "guide.p1", [["tap", "guide.p1_a"], ["hold", "guide.p1_b"], ["pan", "guide.p1_c"]]],
    ["guide.p2_t", "guide.p2", [["pan", "tip.pan"], ["tap", "tip.note"], ["hold", "tip.long"], ["select", "tip.select"]]],
    ["guide.p3_t", "guide.p3", [["undo", "tip.undo"], ["redo", "tip.redo"], ["trash", "tip.delete"], ["copy", "tip.duplicate"], ["all", "tip.all"]]],
    ["guide.p4_t", "guide.p4", [["grid", "tip.snap"], ["zoom_in", "tip.zoom"], ["metro", "tip.metro"], ["clock", "tip.sync"], ["play", "tip.playtest"]]],
]

static func icon_chip(kind: String, sz: int = 44) -> Control:
    var p := DUI.panel(DUI.dk(), 14, 0.0)
    p.custom_minimum_size = Vector2(sz, sz)
    p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    var ic := DIcon.new()
    ic.kind = kind
    ic.col = DUI.LIME
    ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
    p.add_child(ic)
    return p

static func show_guide(host: Control, on_close: Callable) -> void:
    var holder := VBoxContainer.new()
    holder.add_theme_constant_override("separation", 12)
    # lambdas capture locals by value, so the renderer is reached through the shared dictionary
    var state := {"page": 0, "layer": null, "render": Callable()}
    state["render"] = func():
        for c in holder.get_children():
            c.queue_free()
        var pg: Array = PAGES[int(state["page"])]
        holder.add_child(DUI.dim(I18n.t("guide.step", [int(state["page"]) + 1, PAGES.size()]), 14))
        holder.add_child(DUI.wrap(DUI.lbl(I18n.t(str(pg[0])), 24)))
        holder.add_child(DUI.wrap(DUI.lbl(I18n.t(str(pg[1])), 15)))
        for row in pg[2]:
            var r := HBoxContainer.new()
            r.add_theme_constant_override("separation", 12)
            r.add_child(icon_chip(str(row[0])))
            r.add_child(DUI.wrap(DUI.lbl(I18n.t(str(row[1])), 15)))
            holder.add_child(r)
        var nav := HBoxContainer.new()
        nav.add_theme_constant_override("separation", 8)
        var skip := DUI.btn(I18n.t("guide.skip") if int(state["page"]) < PAGES.size() - 1 else I18n.t("guide.back"), "chip", 52, 16)
        skip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        var last: bool = int(state["page"]) >= PAGES.size() - 1
        var nxt := DUI.btn(I18n.t("guide.done") if last else I18n.t("guide.next"), "dark", 52, 16)
        nxt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        nav.add_child(skip)
        nav.add_child(nxt)
        holder.add_child(nav)
        skip.pressed.connect(func():
            if last:
                state["page"] = int(state["page"]) - 1
                state["render"].call()
            else:
                DUI.close(state["layer"])
                on_close.call())
        nxt.pressed.connect(func():
            if last:
                DUI.close(state["layer"])
                on_close.call()
            else:
                state["page"] = int(state["page"]) + 1
                state["render"].call())
    state["render"].call()
    state["layer"] = DUI.modal(host, holder)
