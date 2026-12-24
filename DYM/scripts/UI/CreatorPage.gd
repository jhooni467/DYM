class_name CreatorPage
extends Control

var app

class HeroArt extends Control:
    func _draw() -> void:
        draw_circle(Vector2(size.x - 50, 40), 80, DUI.LIME)
        draw_arc(Vector2(size.x - 120, size.y - 20), 46, PI, TAU, 24, DUI.PAPER, 46.0)

func _ready() -> void:
    var v := DUI.scroll_page(self)
    v.add_child(DUI.lbl(I18n.t("creator.title"), 34))
    v.add_child(DUI.wrap(DUI.dim(I18n.t("creator.sub"), 16)))
    var hero := DUI.panel(DUI.dk(), 32, 22.0)
    hero.custom_minimum_size = Vector2(0, 230)
    hero.clip_contents = true
    v.add_child(hero)
    hero.add_child(HeroArt.new())
    var hv := VBoxContainer.new()
    hv.add_theme_constant_override("separation", 8)
    hero.add_child(hv)
    hv.add_child(DUI.wrap(DUI.lbl(I18n.t("creator.hero"), 32, DUI.PAPER)))
    var d := DUI.wrap(DUI.lbl(I18n.t("creator.hero_sub"), 15, Color(DUI.PAPER.r, DUI.PAPER.g, DUI.PAPER.b, 0.82)))
    hv.add_child(d)
    var sp := Control.new()
    sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
    hv.add_child(sp)
    var b := DUI.btn(I18n.t("creator.new"), "lime", 56, 19)
    b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
    b.custom_minimum_size = Vector2(210, 56)
    b.pressed.connect(DUI.debounced(func(): app.open_wizard(), 600))
    hv.add_child(b)
    var how := DUI.panel(DUI.card(), 28, 18.0)
    v.add_child(how)
    var hw := VBoxContainer.new()
    hw.add_theme_constant_override("separation", 10)
    how.add_child(hw)
    hw.add_child(DUI.lbl(I18n.t("creator.how"), 20))
    var steps := [I18n.t("creator.s1"), I18n.t("creator.s2"), I18n.t("creator.s3"), I18n.t("creator.s4")]
    for i in steps.size():
        var r := HBoxContainer.new()
        r.add_theme_constant_override("separation", 12)
        var badge := DUI.panel(DUI.dk(), 16, 0.0)
        badge.custom_minimum_size = Vector2(36, 36)
        var n := DUI.lbl(str(i + 1), 16, DUI.PAPER)
        n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        badge.add_child(n)
        r.add_child(badge)
        r.add_child(DUI.wrap(DUI.lbl(steps[i], 17)))
        hw.add_child(r)
    var t := DUI.panel(DUI.card(), 28, 18.0)
    v.add_child(t)
    var tv := VBoxContainer.new()
    t.add_child(tv)
    tv.add_child(DUI.lbl(I18n.t("creator.pack"), 20))
    var td := DUI.wrap(DUI.dim(I18n.t("creator.pack_text"), 15))
    tv.add_child(td)
