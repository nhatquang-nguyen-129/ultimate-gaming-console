# VirtualKeyboard — bàn phím ảo để gõ chữ bằng tay cầm (ví dụ Rename, đặt tên game khi thêm).
#
# Cách hoạt động: component tự theo dõi MỌI ô nhập chữ (LineEdit) trong cửa sổ.
# Khi người dùng đang dùng tay cầm, chọn một LineEdit và bấm A thì bàn phím ảo hiện ra.
# Dùng chuột / bàn phím thật thì không hiện: cứ gõ thẳng vào ô như bình thường.
# Nên các dialog KHÔNG cần viết thêm code gì, chỉ cần có LineEdit.
#
# Trên bàn phím ảo:
#   D-pad chọn phím, A gõ phím đang chọn
#   X xóa ký tự cuối, Y thêm dấu cách, LB bật / tắt chữ hoa
#   Start (hoặc phím Done) xong: ghi chữ vào ô và "submit" (giống bấm Enter: Save / Add)
#   B hủy: ô giữ nguyên chữ cũ
#   Bấm một phím trên bàn phím thật: đóng bàn phím ảo, chuyển sang gõ thẳng vào ô
#
# Tiếng Việt: có hàng chữ ă â đ ê ô ơ ư và 5 phím dấu (à á ả ã ạ). Phím dấu đặt dấu
# cho CHỮ CUỐI vừa gõ (gõ "Viê" rồi bấm "ạ" thành "Việ"). Bấm lại đúng dấu đó thì bỏ dấu.
#
# Vì sao các phím được tạo bằng code mà không đặt sẵn trong .tscn?
# Có gần 60 phím, mỗi phím cần nối signal và đặt "focus neighbor" (phím kế bên khi bấm D-pad).
# Viết bảng KEY_ROWS bên dưới rồi dựng bằng vòng lặp thì dễ đọc và dễ sửa bố cục hơn nhiều.
class_name VirtualKeyboard
extends Control

# Mỗi hàng là danh sách phím. Phím đặc biệt viết bằng tên trong ngoặc nhọn.
const KEY_ROWS: Array = [
	["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
	["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
	["a", "s", "d", "f", "g", "h", "j", "k", "l", "'"],
	["z", "x", "c", "v", "b", "n", "m", "-", ":", "."],
	["ă", "â", "đ", "ê", "ô", "ơ", "ư", "<tone1>", "<tone2>", "<tone3>", "<tone4>", "<tone5>"],
	["<shift>", "<space>", "<delete>", "<clear>", "<done>"],
]
# Chữ hiện trên phím đặc biệt.
const SPECIAL_LABELS: Dictionary = {
	"<tone1>": "à",
	"<tone2>": "á",
	"<tone3>": "ả",
	"<tone4>": "ã",
	"<tone5>": "ạ",
	"<shift>": "Shift",
	"<space>": "Space",
	"<delete>": "Delete",
	"<clear>": "Clear",
	"<done>": "Done",
}
# Phím rộng hơn phím thường bao nhiêu lần.
const WIDE_KEYS: Dictionary = {"<space>": 4.0, "<shift>": 1.5, "<done>": 1.5}
# Mỗi chuỗi: nguyên âm gốc + 5 dạng có dấu theo thứ tự huyền, sắc, hỏi, ngã, nặng.
const TONE_ROWS: Array[String] = [
	"aàáảãạ",
	"ăằắẳẵặ",
	"âầấẩẫậ",
	"eèéẻẽẹ",
	"êềếểễệ",
	"iìíỉĩị",
	"oòóỏõọ",
	"ôồốổỗộ",
	"ơờớởỡợ",
	"uùúủũụ",
	"ưừứửữự",
	"yỳýỷỹỵ",
]
const KEY_HEIGHT: float = 58.0

var _target: LineEdit = null  # ô nhập chữ đang được gõ
var _text: String = ""
var _shift: bool = false
var _rows: Array = []  # mảng các hàng, mỗi hàng là mảng Button
var _letter_buttons: Array[Button] = []  # các phím chữ cái (đổi hoa / thường khi bấm Shift)

@onready var _heading: Label = $Panel/VBox/Heading
@onready var _text_label: Label = $Panel/VBox/TextBox/TextLabel
@onready var _keys_box: VBoxContainer = $Panel/VBox/Keys


func _ready() -> void:
	_build_keys()


# --- Mở / đóng --------------------------------------------------------------------


func open(target: LineEdit) -> void:
	_target = target
	_text = target.text
	_heading.text = target.placeholder_text if target.placeholder_text != "" else "Enter text"
	_shift = _text == ""  # ô trống: chữ đầu tiên viết hoa
	visible = true
	_refresh()
	Sfx.play("select")
	_rows[1][0].grab_focus()  # phím "q"


# Xong: ghi chữ vào ô rồi phát text_submitted, giống người dùng bấm Enter trong ô.
func _finish() -> void:
	var target: LineEdit = _target
	_close_and_leave(target)
	if target == null:
		return
	target.text = _text
	Sfx.play("select")
	# emit() một signal có sẵn của LineEdit: dialog nhận được như khi bấm Enter (Save / Add).
	target.text_submitted.emit(_text)


func _cancel() -> void:
	Sfx.play("back")
	_close_and_leave(_target)


# Đóng bàn phím và đưa focus sang control kế tiếp của ô (ví dụ nút Save).
# Không trả focus về chính ô nhập chữ, để người dùng điều khiển tiếp bằng D-pad.
func _close_and_leave(target: LineEdit) -> void:
	visible = false
	_target = null
	if target != null and target.is_visible_in_tree():
		var next: Control = target.find_next_valid_focus()
		if next != null and next != target:
			next.grab_focus()


# --- Nhận input ---------------------------------------------------------------------


# _input chạy TRƯỚC các nút và trước _unhandled_input của các dialog phía sau,
# nên B / X / Y... ở đây không bị dialog bắt mất.
func _input(event: InputEvent) -> void:
	if not visible:
		_maybe_open(event)
		return
	# Gõ phím trên bàn phím thật: chuyển sang gõ thẳng vào ô.
	if event is InputEventKey and event.is_pressed():
		_switch_to_physical_keyboard()
		return
	var handled: bool = true
	if event.is_action_pressed("ui_cancel"):
		_cancel()
	elif event.is_action_pressed("kb_done"):
		_finish()
	elif event.is_action_pressed("options"):
		_press_key("<delete>")
	elif event.is_action_pressed("favorite"):
		_press_key("<space>")
	elif event.is_action_pressed("tab_prev"):
		_press_key("<shift>")
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()


# Đang dùng tay cầm, ô nhập chữ đang được chọn và người dùng bấm A: mở bàn phím ảo.
# Chỉ nhận nút tay cầm: Enter / Space trên bàn phím thật vẫn gõ vào ô như thường.
func _maybe_open(event: InputEvent) -> void:
	if not (event is InputEventJoypadButton and event.is_action_pressed("ui_accept")):
		return
	var focused: Control = get_viewport().gui_get_focus_owner()
	if focused is LineEdit and focused.editable and focused.is_visible_in_tree():
		get_viewport().set_input_as_handled()
		open(focused as LineEdit)


func _switch_to_physical_keyboard() -> void:
	var target: LineEdit = _target
	visible = false
	_target = null
	if target != null and target.is_visible_in_tree():
		target.text = _text
		target.grab_focus()
		target.caret_column = target.text.length()


# --- Phím ---------------------------------------------------------------------------


func _press_key(key: String) -> void:
	match key:
		"<shift>":
			_shift = not _shift
		"<space>":
			_insert(" ")
		"<delete>":
			_text = _text.left(-1)  # bỏ ký tự cuối (giống text[:-1] trong Python)
			if _text == "":
				_shift = true  # xóa hết: chữ đầu tiên lại viết hoa
		"<clear>":
			_text = ""
			_shift = true
		"<done>":
			_finish()
			return
		_:
			if key.begins_with("<tone"):
				_apply_tone(int(key.substr(5, 1)))
			else:
				_insert(key.to_upper() if _shift else key)
				_shift = false  # Shift chỉ có tác dụng cho một chữ, như bàn phím điện thoại
	Sfx.play("move")
	_refresh()


func _insert(character: String) -> void:
	if _target != null and _target.max_length > 0 and _text.length() >= _target.max_length:
		return
	_text += character


# tone: 1..5 (huyền, sắc, hỏi, ngã, nặng). Đặt dấu cho chữ cuối nếu đó là nguyên âm.
func _apply_tone(tone: int) -> void:
	if _text == "":
		return
	var last: String = _text.right(1)
	for row: String in TONE_ROWS:
		for variant: String in [row, row.to_upper()]:
			var position: int = variant.find(last)
			if position == -1:
				continue
			# Bấm lại đúng dấu đang có thì bỏ dấu (về nguyên âm gốc).
			var new_char: String = variant[0] if position == tone else variant[tone]
			_text = _text.left(-1) + new_char
			return


func _refresh() -> void:
	_text_label.text = _text + "|"  # "|" giả làm con trỏ ở cuối
	for button: Button in _letter_buttons:
		var key: String = button.get_meta("key")
		button.text = key.to_upper() if _shift else key
	var shift_button: Button = _rows[5][0]
	shift_button.text = "SHIFT" if _shift else "Shift"


# --- Dựng các phím ------------------------------------------------------------------


func _build_keys() -> void:
	for row_keys: Array in KEY_ROWS:
		var row_box := HBoxContainer.new()
		row_box.add_theme_constant_override("separation", 8)
		_keys_box.add_child(row_box)
		var row_buttons: Array[Button] = []
		for key: String in row_keys:
			var button := Button.new()
			button.text = SPECIAL_LABELS.get(key, key)
			button.custom_minimum_size = Vector2(0, KEY_HEIGHT)
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.size_flags_stretch_ratio = WIDE_KEYS.get(key, 1.0)
			button.set_meta("key", key)  # meta: gắn thêm dữ liệu tùy ý vào node
			button.pressed.connect(_press_key.bind(key))
			row_box.add_child(button)
			row_buttons.append(button)
			if key.length() == 1 and key.to_upper() != key:
				_letter_buttons.append(button)
		_rows.append(row_buttons)
	_link_focus()


# Tự đặt phím kế bên cho D-pad: trái / phải vòng trong hàng, lên / xuống sang phím gần nhất
# ở hàng trên / dưới (vòng từ hàng cuối lên hàng đầu). Nhờ vậy focus không chạy ra
# các nút của dialog phía sau bàn phím.
func _link_focus() -> void:
	var row_count: int = _rows.size()
	for r in row_count:
		var row: Array = _rows[r]
		for i in row.size():
			var button: Button = row[i]
			button.focus_neighbor_left = button.get_path_to(row[posmod(i - 1, row.size())])
			button.focus_neighbor_right = button.get_path_to(row[posmod(i + 1, row.size())])
			button.focus_neighbor_top = button.get_path_to(
				_nearest_in_row(_rows[posmod(r - 1, row_count)], i, row.size())
			)
			button.focus_neighbor_bottom = button.get_path_to(
				_nearest_in_row(_rows[posmod(r + 1, row_count)], i, row.size())
			)
			button.focus_next = button.focus_neighbor_right
			button.focus_previous = button.focus_neighbor_left


# Phím ở hàng other gần vị trí ngang của phím thứ index trong một hàng có size phím.
func _nearest_in_row(other: Array, index: int, size: int) -> Button:
	var ratio: float = (index + 0.5) / size  # vị trí ngang tương đối, 0..1
	return other[clampi(int(ratio * other.size()), 0, other.size() - 1)]
