# GameTile — một ô (tile) 16:9 trên hàng game ở cuối màn hình Home.
#
# Có 2 loại, theo data["kind"]:
#   "game" : ảnh bìa của game (chưa có ảnh thì dải màu + tên game).
#            Game Favorite có huy hiệu ngôi sao ở góc trên bên trái.
#   "add"  : ô [ + ] Add a Game ở đầu hàng
#
# Tile không tự quyết định gì: nó chỉ HIỂN THỊ và BÁO LẠI cho Home qua signal
# (chuột rê vào, click, click phải, lăn chuột, thả một tile Favorite lên tile này).
# Home quyết định chọn tile nào và sắp xếp lại thế nào.
#
# Ghi chú cho người quen Python:
# - Home tạo nhiều tile bằng cách "instantiate()" scene này, giống tạo nhiều object từ một class.
# - Phải gọi setup() SAU KHI tile đã được add_child() vào cây, vì các biến @onready
#   chỉ có giá trị khi node đã vào cây (lúc đó _ready mới chạy).
# - Node "Mask" bật clip_children: ảnh bên trong bị cắt theo hình bo góc của Mask.
# - Kéo thả dùng hệ thống drag & drop có sẵn của Godot: _get_drag_data (bắt đầu kéo),
#   _can_drop_data (có nhận được không), _drop_data (vừa thả xuống). Godot tự gọi 3 hàm này.
class_name GameTile
extends Control

signal hovered(tile: GameTile)
signal clicked(tile: GameTile)
signal options_requested(tile: GameTile)
signal wheel_scrolled(tile: GameTile, direction: int)
# Người dùng kéo tile Favorite có id source_id và thả lên tile này.
signal favorite_dropped(source_id: String, target: GameTile)

const DRAG_TYPE: String = "retrodisc_favorite"
const BORDER_NORMAL: Color = Color(1, 1, 1, 0.95)
const BORDER_MOVING: Color = Color(0.24, 0.84, 0.96, 1)  # màu nhấn khi đang đổi vị trí
const STAR_COLOR: Color = Color(1.0, 0.84, 0.3, 1)

# Dữ liệu của tile: {"kind", "id", "title", "colors", "favorite"}.
var data: Dictionary = {}
# Vị trí của tile trong hàng, Home dùng để biết tile nào được rê chuột / click.
var index: int = -1
# Home tắt kéo thả khi đang có dialog hoặc đang ở chế độ Move bằng phím.
var drag_enabled: bool = true

# Có ảnh bìa thật chưa (ảnh bìa thường đã có tên game nên không cần hiện chữ đè lên).
var _has_cover: bool = false

@onready var _border: Panel = $Border
@onready var _art: TextureRect = $Mask/Art
@onready var _dim: ColorRect = $Mask/Dim
@onready var _icon: Label = $Mask/Icon
@onready var _fallback_label: Label = $Mask/FallbackLabel
@onready var _star: Control = $Star


func _ready() -> void:
	# mouse_entered là signal có sẵn của mọi Control: phát ra khi chuột đi vào vùng của node.
	mouse_entered.connect(func() -> void: hovered.emit(self))
	# Signal "draw" của node Star: Godot báo khi cần vẽ node đó, ta vẽ ngôi sao vào nó.
	_star.draw.connect(_draw_star)


# art: ảnh tạm (dải màu) dùng cho tới khi có ảnh bìa thật (xem set_cover).
func setup(item: Dictionary, item_index: int, art: Texture2D) -> void:
	data = item
	index = item_index
	_art.texture = art
	_has_cover = false
	var is_add: bool = item.get("kind") == "add"
	_icon.visible = is_add
	_star.visible = item.get("favorite", false)
	_fallback_label.text = item.get("title", "")
	if is_add:
		# Ô Add a Game: dấu + to, chữ nhỏ ở dưới.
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


# Chế độ Move (đổi vị trí Favorite bằng phím / tay cầm): viền đổi sang màu nhấn.
func set_moving(moving: bool) -> void:
	var style: StyleBoxFlat = _border.get_theme_stylebox("panel").duplicate()
	style.border_color = BORDER_MOVING if moving else BORDER_NORMAL
	_border.add_theme_stylebox_override("panel", style)


# _gui_input() được gọi khi có sự kiện chuột TRÊN vùng của tile này.
func _gui_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton:
		return
	var mouse_button := event as InputEventMouseButton
	match mouse_button.button_index:
		MOUSE_BUTTON_LEFT:
			# Tính click khi THẢ nút: nếu tính lúc bấm xuống, hàng tile sẽ trượt đi
			# ngay khi người dùng vừa định kéo tile. Nếu đã kéo thì Godot không gửi lần thả này.
			if mouse_button.is_pressed():
				return
			clicked.emit(self)
		MOUSE_BUTTON_RIGHT when mouse_button.is_pressed():
			options_requested.emit(self)
		MOUSE_BUTTON_WHEEL_UP when mouse_button.is_pressed():
			wheel_scrolled.emit(self, -1)
		MOUSE_BUTTON_WHEEL_DOWN when mouse_button.is_pressed():
			wheel_scrolled.emit(self, 1)
		_:
			return  # nút khác (ví dụ nút Back của chuột): không xử lý ở đây
	accept_event()  # đánh dấu đã xử lý, không truyền tiếp


# --- Kéo thả để đổi vị trí game Favorite --------------------------------------------


# Godot gọi khi người dùng giữ chuột và kéo trên tile này. Trả về null = không cho kéo.
func _get_drag_data(_at_position: Vector2) -> Variant:
	if not drag_enabled or not data.get("favorite", false):
		return null
	# Hình mờ đi theo con trỏ trong lúc kéo.
	var preview := TextureRect.new()
	preview.texture = _art.texture
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	preview.size = Vector2(192, 108)
	preview.position = -preview.size / 2.0
	preview.modulate.a = 0.8
	var holder := Control.new()  # bọc lại để con trỏ nằm giữa hình
	holder.add_child(preview)
	set_drag_preview(holder)
	return {DRAG_TYPE: data["id"]}


# Chỉ nhận khi thả một tile Favorite KHÁC lên một tile Favorite.
func _can_drop_data(_at_position: Vector2, drag: Variant) -> bool:
	return (
		drag is Dictionary
		and drag.has(DRAG_TYPE)
		and drag[DRAG_TYPE] != data.get("id")
		and data.get("favorite", false)
	)


func _drop_data(_at_position: Vector2, drag: Variant) -> void:
	favorite_dropped.emit(str(drag[DRAG_TYPE]), self)


# Ngôi sao 5 cánh trên nền tròn tối, vẽ bằng đa giác (không phụ thuộc font có ký tự ★ hay không).
func _draw_star() -> void:
	var center: Vector2 = _star.size / 2.0
	var outer: float = minf(_star.size.x, _star.size.y) * 0.34
	var inner: float = outer * 0.45
	_star.draw_circle(center, minf(_star.size.x, _star.size.y) / 2.0, Color(0, 0, 0, 0.55))
	var points := PackedVector2Array()
	for i in 10:
		var radius: float = outer if i % 2 == 0 else inner
		var angle: float = -PI / 2.0 + i * PI / 5.0  # bắt đầu từ đỉnh trên cùng
		points.append(center + Vector2(cos(angle), sin(angle)) * radius)
	_star.draw_colored_polygon(points, STAR_COLOR)
