class_name SwipeScroll
extends ScrollContainer
## Shared vertical touch-scroll container for DYM.
##
## ScrollContainer only receives a swipe when the event can bubble through the controls under the
## finger. Cards, buttons, labels wrapped in panels, and other Controls default to STOP, which creates
## dead zones. We change STOP descendants to PASS and keep watching for controls added later.
## Nested ScrollContainers manage their own descendants so a child panel keeps independent scrolling.

func _init() -> void:
    horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
    scroll_deadzone = 9
    follow_focus = true
    mouse_filter = Control.MOUSE_FILTER_STOP
    clip_contents = true

func _ready() -> void:
    _watch(self)

func _watch(n: Node) -> void:
    if not n.child_entered_tree.is_connected(_adopt_later):
        n.child_entered_tree.connect(_adopt_later)
    for c in n.get_children():
        _adopt(c)

func _adopt_later(c: Node) -> void:
    # Children can be created in _ready() immediately after their parent enters the tree. Defer
    # adoption so their own children are present too; _adopt() also watches future additions.
    _adopt.call_deferred(c)

func _adopt(n: Node) -> void:
    if n == null or not is_instance_valid(n) or n == self:
        return
    if n is Control:
        if n is ScrollContainer:
            # Do not flatten nested scroll areas. Their own SwipeScroll instance handles them.
            return
        if n.mouse_filter == Control.MOUSE_FILTER_STOP:
            n.mouse_filter = Control.MOUSE_FILTER_PASS
    _watch(n)
