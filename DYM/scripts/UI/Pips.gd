class_name Pips
extends Control
## Difficulty indicator (5 dots).

var value := 1

func _init() -> void:
    custom_minimum_size = Vector2(70, 14)

func _draw() -> void:
    for i in 5:
        var p := Vector2(7 + i * 14, 7)
        if i < value:
            draw_circle(p, 5, DUI.LIME)
        else:
            draw_arc(p, 4.5, 0, TAU, 12, Color(DUI.LIME.r, DUI.LIME.g, DUI.LIME.b, 0.5), 1.5)
