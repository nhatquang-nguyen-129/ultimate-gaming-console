# GameTile — một ô (tile) trên hàng game ở Home.
#
# Tile không tự quyết định gì: nó chỉ HIỂN THỊ và BÁO LẠI cho Home qua signal
# (chuột rê vào, click, click phải, lăn chuột). Home quyết định chọn tile nào.
#
# Ghi chú cho người quen Python:
# - Script gắn vào node gốc của game_tile.tscn. Home tạo nhiều tile bằng cách
#   "instantiate()" scene này, giống tạo nhiều object từ một class.
# - Phải gọi setup() SAU KHI tile đã được add_child() vào cây, vì các biến @onready
#   chỉ có giá trị khi node đã vào cây (lúc đó _ready mới chạy).
class_name GameTile
extends Control

signal hovered(tile: GameTile)
signal clicked(tile: GameTile)
signal options_requested(tile: GameTile)
signal wheel_scrolled(tile: GameTile, direction: int)

# Dữ liệu của tile: một entry game (xem fake_games.gd) hoặc ô "Library".
var data: Dictionary = {}
# Vị trí của tile trong hàng, Home dùng để biết tile nào được rê chuột / click.
var index: int = -1

# Có ảnh bìa thật chưa (ảnh bìa thường đã có tên game nên không cần hiện chữ đè lên).
var _has_cover: bool = false
var _is_current: bool = false

@onready var _glow: Panel = $Glow
@onready var _art: TextureRect = $Clip/Art
@onready var _fallback_label: Label = $Clip/FallbackLabel
@onready var _caption: Label = $Clip/Caption


func _ready() -> void:
	# mouse_entered là signal có sẵn của mọi Control: phát ra khi chuột đi vào vùng của node.
	mouse_entered.connect(func() -> void: hovered.emit(self))


# art: ảnh tạm (dải màu) dùng cho tới khi có ảnh bìa thật (xem set_cover).
func setup(item: Dictionary, item_index: int, art: Texture2D) -> void:
	data = item
	index = item_index
	_art.texture = art
	_has_cover = false
	var title: String = item.get("title", "")
	_fallback_label.text = title
	_caption.text = title
	set_selected(false, false)


# Gắn ảnh bìa thật (Artwork nạp xong thì Home gọi hàm này).
func set_cover(texture: Texture2D) -> void:
	_art.texture = texture
	_has_cover = true
	_fallback_label.visible = false


# is_current: tile này là game đang chọn của hàng (to ra, hiện tên ở dưới).
# is_focused: hàng game đang được điều khiển (hiện viền sáng).
func set_selected(is_current: bool, is_focused: bool) -> void:
	_is_current = is_current
	_glow.visible = is_current and is_focused
	_caption.visible = is_current
	_fallback_label.visible = not is_current and not _has_cover


# _gui_input() được gọi khi có sự kiện chuột/phím xảy ra TRÊN vùng của tile này.
func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.is_pressed()):
		return
	var mouse_button := event as InputEventMouseButton
	match mouse_button.button_index:
		MOUSE_BUTTON_LEFT:
			clicked.emit(self)
		MOUSE_BUTTON_RIGHT:
			options_requested.emit(self)
		MOUSE_BUTTON_WHEEL_UP:
			wheel_scrolled.emit(self, -1)
		MOUSE_BUTTON_WHEEL_DOWN:
			wheel_scrolled.emit(self, 1)
		_:
			return  # nút khác (ví dụ nút Back của chuột): không xử lý ở đây
	accept_event()  # đánh dấu đã xử lý, không truyền tiếp
