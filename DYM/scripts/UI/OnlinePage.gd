class_name OnlinePage
extends Control

var app

func _ready() -> void:
    # Keep the placeholder centered on normal phones, but let it scroll on short screens or when
    # localization / accessibility text makes the content taller than the available viewport.
    var sc := SwipeScroll.new()
    sc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    add_child(sc)
    var c := CenterContainer.new()
    c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    c.size_flags_vertical = Control.SIZE_EXPAND_FILL
    sc.add_child(c)
    var v := VBoxContainer.new()
    v.alignment = BoxContainer.ALIGNMENT_CENTER
    v.add_theme_constant_override("separation", 14)
    v.custom_minimum_size = Vector2(330, 0)
    c.add_child(v)
    var f := SadFace.new()
    f.custom_minimum_size = Vector2(190, 190)
    f.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    v.add_child(f)
    var t := DUI.wrap(DUI.lbl(I18n.t("online.title"), 36, DUI.NONE, "xbold"))
    t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    v.add_child(t)
    var m := DUI.wrap(DUI.dim(I18n.t("online.text"), 17))
    m.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    v.add_child(m)
