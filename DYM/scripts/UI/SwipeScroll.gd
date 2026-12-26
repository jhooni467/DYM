class_name SwipeScroll
extends ScrollContainer
## Vertical touch scrolling that works wherever the finger lands.
## Root cause of the old dead zones: cards (PanelContainer), buttons and plain Controls default to
## mouse_filter = STOP, so a swipe that started on them never reached the ScrollContainer. Every
## descendant (also ones added later) is switched to PASS. A real drag past the dead zone makes Godot
## cancel the pressed button (NOTIFICATION_SCROLL_BEGIN), so scrolling never triggers it.
## Sliders are TouchSlider (claims only horizontal drags). Nested scroll containers keep their own content.

func _init() -> void:
    horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    scroll_deadzone = 14

func _ready() -> void:
    _watch(self)

func _watch(n: Node) -> void:
    if not n.child_entered_tree.is_connected(_adopt_later):
        n.child_entered_tree.connect(_adopt_later)
    for c in n.get_children():
        _adopt(c)

func _adopt_later(c: Node) -> void:
    _adopt.call_deferred(c)

func _adopt(n: Node) -> void:
    if n == null or not is_instance_valid(n):
        return
    if n is Control and n.mouse_filter == Control.MOUSE_FILTER_STOP:
        n.mouse_filter = Control.MOUSE_FILTER_PASS
    if n is ScrollContainer:
        return
    _watch(n)
