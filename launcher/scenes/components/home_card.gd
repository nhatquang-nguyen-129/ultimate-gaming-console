# HomeCard — một thẻ lớn trên hàng thẻ (CardRow) ở Home: "Recently Played", "Add Game"...
#
# Giống GameTile: chỉ hiển thị và báo lại cho Home qua signal.
# Gọi setup() SAU KHI đã add_child() (xem giải thích trong game_tile.gd).
class_name HomeCard
extends Control

signal hovered(card: HomeCard)
signal clicked(card: HomeCard)
signal wheel_scrolled(card: HomeCard, direction: int)

# Thẻ đang chọn phóng to nhẹ chừng này lần.
const SELECTED_SCALE: float = 1.05
const ANIM_TIME: float = 0.18

var data: Dictionary = {}
var index: int = -1

var _scale_tween: Tween

@onready var _glow: Panel = $Glow
@onready var _art: TextureRect = $Clip/Art
@onready var _icon: Label = $Clip/Icon
@onready var _title: Label = $Clip/Title
@onready var _subtitle: Label = $Clip/Subtitle


func _ready() -> void:
	mouse_entered.connect(func() -> void: hovered.emit(self))
	# Phóng to quanh tâm thẻ thay vì góc trên trái.
	pivot_offset = size / 2.0


func setup(item: Dictionary, item_index: int, art: Texture2D) -> void:
	data = item
	index = item_index
	_art.texture = art
	_title.text = item.get("title", "")
	_subtitle.text = item.get("subtitle", "")
	var icon: String = item.get("icon", "")
	_icon.text = icon
	_icon.visible = icon != ""
	set_selected(false)


func set_selected(selected: bool) -> void:
	_glow.visible = selected
	# Tween: thay đổi một thuộc tính dần dần theo thời gian (ở đây là scale) để có hiệu ứng mượt.
	if _scale_tween:
		_scale_tween.kill()
	var target: Vector2 = Vector2.ONE * (SELECTED_SCALE if selected else 1.0)
	_scale_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_scale_tween.tween_property(self, "scale", target, ANIM_TIME)


func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.is_pressed()):
		return
	var mouse_button := event as InputEventMouseButton
	match mouse_button.button_index:
		MOUSE_BUTTON_LEFT:
			clicked.emit(self)
		MOUSE_BUTTON_WHEEL_UP:
			wheel_scrolled.emit(self, -1)
		MOUSE_BUTTON_WHEEL_DOWN:
			wheel_scrolled.emit(self, 1)
		_:
			return
	accept_event()
