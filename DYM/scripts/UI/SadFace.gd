class_name SadFace
extends Control
## The cute, slightly sad face for the Online screen.

func _draw() -> void:
    var c := size / 2.0
    var r := minf(size.x, size.y) * 0.46
    draw_circle(c, r, DUI.dk())
    draw_circle(c + Vector2(-r * 0.34, -r * 0.1), r * 0.1, DUI.LIME)
    draw_circle(c + Vector2(r * 0.34, -r * 0.1), r * 0.1, DUI.LIME)
    draw_arc(c + Vector2(0, r * 0.62), r * 0.32, deg_to_rad(215), deg_to_rad(325), 16, DUI.LIME, r * 0.07, true)
    draw_circle(c + Vector2(r * 0.52, r * 0.12), r * 0.07, Color(DUI.LIME.r, DUI.LIME.g, DUI.LIME.b, 0.7))
