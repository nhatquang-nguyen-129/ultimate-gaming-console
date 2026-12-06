# GameTile — một ô (tile) 16:9 trên hàng game ở cuối màn hình Home.
#
# Có 2 loại, theo data["kind"]:
#   "game" : ảnh bìa của game (chưa có ảnh thì dải màu + tên game)
#   "add"  : ô [ + ] Add Game ở cuối tab Library
#
# Tile không tự quyết định gì: nó chỉ HIỂN THỊ và BÁO LẠI cho Home qua signal
# (chuột rê vào, click, click phải, lăn chuột). Home quyết định chọn tile nào.
#
# Ghi chú cho người quen Python:
# - Home tạo nhiều tile bằng cách "instantiate()" scene này, giống tạo nhiều object từ một class.
# - Phải gọi setup() SAU KHI tile đã được add_child() vào cây, vì các biến @onready
#   chỉ có giá trị khi node đã vào cây (lúc đó _ready mới chạy).
# - Node "Mask" bật clip_children: ảnh bên trong bị cắt theo hình bo góc của Mask.
class_name GameTile
extends Control

signal hovered(tile: GameTile)
signal clicked(tile: GameTile)
signal options_requested(tile: GameTile)
signal wheel_scrolled(tile: GameTile, direction: int)

# Dữ liệu của tile: {"kind", "id", "title", "colors"}.
var data: Dictionary = {}
# Vị trí của tile trong hàng, Home dùng để biết tile nào được rê chuột / click.
var index: int = -1

# Có ảnh bìa thật chưa (ảnh bìa thường đã có tên game nên không cần hiện chữ đè lên).
var _has_cover: bool = false

@onready var _border: Panel = $Border
@onready var _art: TextureRect = $Mask/Art
@onready var _dim: ColorRect = $Mask/Dim
@onready var _icon: Label = $Mask/Icon
@onready var _fallback_label: Label = $Mask/FallbackLabel


func _ready() -> void:
	# mouse_entered là signal có sẵn của mọi Control: phát ra khi chuột đi vào vùng của node.
	mouse_entered.connect(func() -> void: hovered.emit(self))


# art: ảnh tạm (dải màu) dùng cho tới khi có ảnh bìa thật (xem set_cover).
func setup(item: Dictionary, item_index: int, art: Texture2D) -> void:
	data = item
	index = item_index
	_art.texture = art
	_has_cover = false
	var is_add: bool = item.get("kind") == "add"
	_icon.visible = is_add
	_fallback_label.text = item.get("title", "")
	if is_add:
		# Ô Add Game: dấu + to, chữ nhỏ ở dưới.
		_fallback_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		_fallback_label.add_theme_font_size_override("font_size", 20)
	set_selected(false)


# Gắn ảnh bìa thật (Artwork nạp xong thì Home gọi hàm này).
func set_cover(texture: Texture2D) -> void:
	_art.texture = texture
	_has_cover = true
	_fallback_label.visible = false


func set_selected(selected: bool) -> void:
	_border.visible = selected
	# Tile không được chọn hơi tối đi để tile đang chọn nổi bật.
	_dim.color.a = 0.0 if selected else 0.25
	_fallback_label.visible = not _has_cover


# _gui_input() được gọi khi có sự kiện chuột TRÊN vùng của tile này.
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
