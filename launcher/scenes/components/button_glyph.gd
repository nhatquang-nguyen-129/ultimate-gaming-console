# ButtonGlyph — biểu tượng của MỘT nút
# (keycap "Enter", nút tròn "A", hình ✕ của tay PS, viên "LB"...).
#
# Chỉ cần đặt `action` (ví dụ "ui_accept"). Biểu tượng TỰ ĐỔI ngay khi người dùng chuyển
# giữa chuột/phím và gamepad, hoặc giữa tay Xbox và tay PlayStation: nó nghe signal
# InputMode.input_mode_changed rồi vẽ lại. Không cần nút chuyển chế độ nào.
#
# Ghi chú cho người quen Python:
# - Node này không có file .tscn và không có node con: nó TỰ VẼ trong _draw()
#   (giống vẽ lên canvas bằng Pillow ImageDraw). Mỗi khi gọi queue_redraw(), Godot gọi lại _draw().
# - "@export" làm biến hiện ra trong Inspector của editor,
#   và đặt được giá trị ngay trong file .tscn.
# - "set = _set_action" là setter: gán button_glyph.action = "x" sẽ chạy hàm _set_action
#   (giống @property.setter trong Python).
class_name ButtonGlyph
extends Control

const FONT: FontFile = preload("res://assets/fonts/BeVietnamPro-Bold.ttf")
# Màu nền sáng của nút tay cầm và màu chữ / ký hiệu tối nằm trên đó.
const PAD_FILL: Color = Color(0.93, 0.94, 0.97, 0.95)
const PAD_INK: Color = Color(0.08, 0.09, 0.12, 1.0)
# Keycap bàn phím: nền mờ, viền sáng, chữ trắng.
const KEY_FILL: Color = Color(1, 1, 1, 0.1)
const KEY_BORDER: Color = Color(1, 1, 1, 0.75)
const KEY_INK: Color = Color(1, 1, 1, 0.95)
# Các "chữ" thực ra là ký hiệu vẽ bằng nét (xem _draw_symbol): biểu tượng luôn vuông / tròn.
const SYMBOLS: Array[String] = ["cross", "circle", "square", "triangle", "left", "right"]

@export var action: String = "ui_accept":
	set = _set_action
# Chiều cao biểu tượng (pixel ở khung 1920×1080). Bề ngang tự tính theo chữ.
@export var glyph_height: float = 32.0

var _shape: String = "key"
var _text: String = ""
var _font_size: int = 16


func _ready() -> void:
	# Biểu tượng chỉ để nhìn: không chặn chuột của các node bên dưới.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	InputMode.input_mode_changed.connect(_on_input_mode_changed)
	_refresh()


func _set_action(value: String) -> void:
	action = value
	if is_inside_tree():
		_refresh()


func _on_input_mode_changed(_mode: int) -> void:
	_refresh()


# Hỏi InputMode xem action này đang hiển thị thế nào, tính lại kích thước rồi vẽ lại.
func _refresh() -> void:
	var glyph: Dictionary = InputMode.glyph_for(action)
	_shape = glyph["shape"]
	_text = glyph["text"]
	# Chữ dài (Enter, View) nhỏ hơn chữ một ký tự (A, M) một chút cho cân.
	_font_size = int(glyph_height * (0.5 if _text.length() <= 2 else 0.42))
	var width: float = glyph_height
	if _shape != "round" and not SYMBOLS.has(_text):
		var text_width: float = (
			FONT.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size).x
		)
		width = maxf(glyph_height, text_width + glyph_height * 0.7)
	# custom_minimum_size báo cho container cha (HBoxContainer) biết node cần bao nhiêu chỗ.
	custom_minimum_size = Vector2(ceilf(width), glyph_height)
	queue_redraw()


func _draw() -> void:
	# Vẽ ở giữa theo chiều dọc, phòng khi container kéo node cao hơn glyph_height.
	var top: float = (size.y - glyph_height) / 2.0
	var rect := Rect2(0.0, top, custom_minimum_size.x, glyph_height)
	var center: Vector2 = rect.get_center()
	match _shape:
		"round":
			draw_circle(center, glyph_height / 2.0, PAD_FILL, true, -1.0, true)
			if not _draw_symbol(center, glyph_height * 0.22, PAD_INK):
				_draw_centered_text(center, PAD_INK)
		"pill":
			draw_style_box(_make_box(PAD_FILL, Color.TRANSPARENT, glyph_height / 2.0, 0), rect)
			_draw_centered_text(center, PAD_INK)
		_:  # "key"
			# Viền dưới dày hơn để trông giống phím bấm có độ nổi.
			var box := _make_box(KEY_FILL, KEY_BORDER, 6.0, 2)
			box.border_width_bottom = 4
			draw_style_box(box, rect)
			if not _draw_symbol(center - Vector2(0, 1), glyph_height * 0.2, KEY_INK):
				_draw_centered_text(center - Vector2(0, 1), KEY_INK)


# Vẽ ký hiệu bằng nét (PlayStation ✕ ○ □ △, mũi tên ◀ ▶).
# Trả về false nếu _text không phải ký hiệu (khi đó vẽ chữ).
func _draw_symbol(center: Vector2, r: float, ink: Color) -> bool:
	var width: float = maxf(2.0, glyph_height * 0.08)
	match _text:
		"cross":
			draw_line(center + Vector2(-r, -r), center + Vector2(r, r), ink, width, true)
			draw_line(center + Vector2(-r, r), center + Vector2(r, -r), ink, width, true)
		"circle":
			draw_arc(center, r, 0.0, TAU, 32, ink, width, true)
		"square":
			var side: float = r * 1.7
			draw_rect(
				Rect2(center - Vector2(side, side) / 2.0, Vector2(side, side)), ink, false, width
			)
		"triangle":
			var points := PackedVector2Array(
				[
					center + Vector2(0, -r * 1.05),
					center + Vector2(r * 1.1, r * 0.8),
					center + Vector2(-r * 1.1, r * 0.8),
					center + Vector2(0, -r * 1.05),
				]
			)
			draw_polyline(points, ink, width, true)
		"left", "right":
			var sign: float = -1.0 if _text == "left" else 1.0
			var arrow := PackedVector2Array(
				[
					center + Vector2(sign * r * 1.0, 0),
					center + Vector2(-sign * r * 0.7, -r * 0.95),
					center + Vector2(-sign * r * 0.7, r * 0.95),
				]
			)
			draw_colored_polygon(arrow, ink)
		_:
			return false
	return true


func _draw_centered_text(center: Vector2, color: Color) -> void:
	var text_size: Vector2 = FONT.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size)
	# draw_string nhận vị trí của ĐƯỜNG CHÂN CHỮ (baseline), không phải góc trên.
	var ascent: float = FONT.get_ascent(_font_size)
	var descent: float = FONT.get_descent(_font_size)
	var baseline := Vector2(center.x - text_size.x / 2.0, center.y + (ascent - descent) / 2.0)
	draw_string(FONT, baseline, _text, HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size, color)


func _make_box(fill: Color, border: Color, radius: float, border_width: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(int(radius))
	box.anti_aliasing = true
	return box
