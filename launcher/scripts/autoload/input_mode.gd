# InputMode — autoload (singleton) quản lý input chung của launcher.
#
# Hai nhiệm vụ:
#   1. Đăng ký các action (ui_left, ui_accept, options, eject...) cho bàn phím, chuột, gamepad.
#   2. Theo dõi người dùng đang dùng thiết bị nào (chuột/phím hay gamepad) để:
#      - ẩn/hiện con trỏ chuột
#      - đổi chữ gợi ý nút ("A Select" hay "Enter Select")
#
# Ghi chú cho người quen Python:
# - Autoload giống một module Python được import sẵn ở mọi nơi:
#   gọi InputMode.mode từ bất kỳ script nào.
# - "signal" giống một danh sách callback: nơi khác "connect" hàm của họ vào, ta "emit" thì
#   tất cả hàm đó được gọi. Tương tự pattern observer.
extends Node

# Phát ra khi người dùng đổi thiết bị (ví dụ đang dùng phím rồi bấm gamepad),
# và cả khi đổi từ tay Xbox sang tay PlayStation (để gợi ý nút đổi theo).
signal input_mode_changed(new_mode: Mode)

# enum giống enum.Enum trong Python.
enum Mode { KEYBOARD_MOUSE, GAMEPAD }

# Kiểu gợi ý nút gamepad, đoán theo tên tay cầm.
enum PadStyle { XBOX, PLAYSTATION }

# Ngưỡng nghiêng cần analog để coi là "đang dùng gamepad" (tránh nhiễu khi cần hơi lệch).
const STICK_THRESHOLD: float = 0.5
# Chuột phải di chuyển ít nhất chừng này pixel mới tính (tránh rung tay).
const MOUSE_MOVE_THRESHOLD: float = 2.0
# Hover chuột chỉ có hiệu lực nếu chuột vừa di chuyển trong khoảng thời gian này (mili giây).
const MOUSE_RECENT_MSEC: int = 150

# Bảng gợi ý cho từng action. Mỗi mục: [hình dạng, chữ hoặc ký hiệu].
#   "key"   : keycap bàn phím (khung viền, chữ bên trong)
#   "round" : nút tròn trên tay cầm (nền sáng, chữ hoặc ký hiệu tối)
#   "pill"  : nút dạng viên thuốc (LB, RB, View...)
# Ký hiệu PlayStation ("cross", "circle", "square", "triangle") và mũi tên ("left", "right")
# được ButtonGlyph TỰ VẼ bằng nét, vì font Be Vietnam Pro không có các ký tự ✕ ○ □ △ ◀ ▶.
const KEYBOARD_GLYPHS: Dictionary = {
	"ui_accept": ["key", "Enter"],
	"ui_cancel": ["key", "Esc"],
	"options": ["key", "M"],
	"favorite": ["key", "F"],
	"tab_prev": ["key", "Q"],
	"tab_next": ["key", "E"],
	"eject": ["key", "T"],
	"kb_done": ["key", "Enter"],
	"ui_left": ["key", "left"],
	"ui_right": ["key", "right"],
}
const XBOX_GLYPHS: Dictionary = {
	"ui_accept": ["round", "A"],
	"ui_cancel": ["round", "B"],
	"options": ["round", "X"],
	"favorite": ["round", "Y"],
	"tab_prev": ["pill", "LB"],
	"tab_next": ["pill", "RB"],
	"eject": ["pill", "View"],
	"kb_done": ["pill", "Menu"],
	"ui_left": ["round", "left"],
	"ui_right": ["round", "right"],
}
const PLAYSTATION_GLYPHS: Dictionary = {
	"ui_accept": ["round", "cross"],
	"ui_cancel": ["round", "circle"],
	"options": ["round", "square"],
	"favorite": ["round", "triangle"],
	"tab_prev": ["pill", "L1"],
	"tab_next": ["pill", "R1"],
	"eject": ["pill", "Share"],
	"kb_done": ["pill", "Options"],
	"ui_left": ["round", "left"],
	"ui_right": ["round", "right"],
}
# Tên đọc được của ký hiệu PlayStation, dùng khi phải ghi gợi ý ngay trong câu chữ.
const PLAYSTATION_NAMES: Dictionary = {
	"cross": "Cross",
	"circle": "Circle",
	"square": "Square",
	"triangle": "Triangle",
	"left": "Left",
	"right": "Right",
}

var mode: Mode = Mode.KEYBOARD_MOUSE
var pad_style: PadStyle = PadStyle.XBOX

var _last_mouse_motion_msec: int = -100000


func _ready() -> void:
	_register_actions()


# _input() nhận MỌI sự kiện input trước cả giao diện. Ở đây ta chỉ "nhìn" để biết
# thiết bị nào đang dùng, không chặn sự kiện (không gọi set_input_as_handled).
#
# "event as InputEventJoypadMotion" ép kiểu: trả về null nếu event không phải loại đó
# (giống isinstance() rồi dùng luôn trong Python).
func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton:
		if event.is_pressed():
			_use_gamepad(event.device)
	elif event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		if absf(motion.axis_value) > STICK_THRESHOLD:
			_use_gamepad(motion.device)
	elif event is InputEventMouseMotion:
		var mouse_motion := event as InputEventMouseMotion
		if mouse_motion.relative.length() >= MOUSE_MOVE_THRESHOLD:
			_last_mouse_motion_msec = Time.get_ticks_msec()
			_set_mode(Mode.KEYBOARD_MOUSE)
	elif event is InputEventKey or event is InputEventMouseButton:
		if event.is_pressed():
			_set_mode(Mode.KEYBOARD_MOUSE)


# Chuột có vừa thật sự di chuyển không? Dùng để bỏ qua hover "giả": khi hàng tile cuộn
# và trượt qua dưới con trỏ đang đứng yên, Godot vẫn báo mouse_entered.
func mouse_recently_moved() -> bool:
	return (
		mode == Mode.KEYBOARD_MOUSE
		and Time.get_ticks_msec() - _last_mouse_motion_msec <= MOUSE_RECENT_MSEC
	)


# Hình dạng gợi ý của một action theo thiết bị đang dùng: {"shape": ..., "text": ...}.
# ButtonGlyph dùng hàm này để vẽ biểu tượng nút.
func glyph_for(action: String) -> Dictionary:
	var table: Dictionary = KEYBOARD_GLYPHS
	if mode == Mode.GAMEPAD:
		table = PLAYSTATION_GLYPHS if pad_style == PadStyle.PLAYSTATION else XBOX_GLYPHS
	var entry: Array = table.get(action, ["key", action])
	return {"shape": entry[0], "text": entry[1]}


# Gợi ý nút dạng CHỮ, dùng khi phải nhắc nút ngay trong một câu
# (ví dụ "Press F on a game..."). Còn thanh gợi ý thì dùng ButtonGlyph để có biểu tượng.
# Ví dụ: prompt_for("ui_accept") -> "A" (Xbox), "Cross" (PlayStation) hoặc "Enter".
func prompt_for(action: String) -> String:
	var text: String = glyph_for(action)["text"]
	return PLAYSTATION_NAMES.get(text, text)


func _use_gamepad(device: int) -> void:
	var style_changed: bool = _update_pad_style(device)
	if mode == Mode.GAMEPAD and style_changed:
		# Vẫn là gamepad nhưng đổi loại tay cầm: báo để gợi ý vẽ lại.
		input_mode_changed.emit(mode)
	else:
		_set_mode(Mode.GAMEPAD)


func _set_mode(new_mode: Mode) -> void:
	if new_mode == mode:
		return
	mode = new_mode
	# Dùng gamepad thì ẩn con trỏ chuột cho giống console.
	if mode == Mode.GAMEPAD:
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	input_mode_changed.emit(mode)


# Đoán loại tay cầm theo tên. Trả về true nếu loại tay cầm vừa thay đổi.
func _update_pad_style(device: int) -> bool:
	var joy_name: String = Input.get_joy_name(device).to_lower()
	var is_ps: bool = (
		joy_name.contains("ps4")
		or joy_name.contains("ps5")
		or joy_name.contains("playstation")
		or joy_name.contains("dualsense")
		or joy_name.contains("dualshock")
		or joy_name.contains("sony")
	)
	var new_style: PadStyle = PadStyle.PLAYSTATION if is_ps else PadStyle.XBOX
	var changed: bool = new_style != pad_style
	pad_style = new_style
	return changed


# --- Đăng ký action -------------------------------------------------------------
# Vì sao đăng ký bằng code thay vì Project Settings → Input Map?
# Trong project.godot mỗi phím được lưu thành một dòng "Object(InputEventKey, ...)" rất dài,
# khó đọc và khó review. Viết bằng code thì nhìn một chỗ là thấy hết bảng phím (CLAUDE.md mục 7.3).
# Các action ui_* có sẵn của Godot đã gán mũi tên, D-pad, cần trái, Enter/Space, Esc;
# ở đây chỉ BỔ SUNG thêm.
# LƯU Ý: từ Godot 4.7, ui_accept / ui_cancel có sẵn KHÔNG còn gán nút A / B của tay cầm
# (chỉ còn Enter/Space và Esc), nên phải tự thêm, nếu không A / B không bấm được ở mọi màn hình.
func _register_actions() -> void:
	# WASD cho di chuyển
	_add_key("ui_left", KEY_A)
	_add_key("ui_right", KEY_D)
	_add_key("ui_up", KEY_W)
	_add_key("ui_down", KEY_S)
	# Chọn / xác nhận: nút A (Cross trên tay PlayStation)
	_add_joy_button("ui_accept", JOY_BUTTON_A)
	# Quay lại: nút B (Circle) và nút Back (nút bên hông) của chuột.
	# KHÔNG gán Backspace: từ Godot 4.4, ô nhập chữ (LineEdit) gặp ui_cancel thì thoát chế độ gõ
	# thay vì xóa chữ, nên Backspace trong ô Rename sẽ đóng luôn trang Rename.
	_add_joy_button("ui_cancel", JOY_BUTTON_B)
	_add_mouse_button("ui_cancel", MOUSE_BUTTON_XBUTTON1)

	# Menu tùy chọn của game: phím M, nút X (Square trên tay PlayStation)
	_add_key("options", KEY_M)
	_add_joy_button("options", JOY_BUTTON_X)

	# Đánh dấu yêu thích: phím F, nút Y (Triangle)
	_add_key("favorite", KEY_F)
	_add_joy_button("favorite", JOY_BUTTON_Y)

	# Chuyển tab Library / Settings: phím Q / E, nút LB / RB
	_add_key("tab_prev", KEY_Q)
	_add_joy_button("tab_prev", JOY_BUTTON_LEFT_SHOULDER)
	_add_key("tab_next", KEY_E)
	_add_joy_button("tab_next", JOY_BUTTON_RIGHT_SHOULDER)

	# Mở khay đĩa: phím T (Tray), nút View/Select (dùng từ Giai đoạn 3)
	_add_key("eject", KEY_T)
	_add_joy_button("eject", JOY_BUTTON_BACK)

	# Xong trên bàn phím ảo: nút Start (Menu trên tay Xbox, Options trên tay PlayStation).
	# Không gán phím bàn phím: dùng bàn phím thật thì gõ thẳng vào ô, bàn phím ảo tự đóng.
	_add_joy_button("kb_done", JOY_BUTTON_START)


func _ensure_action(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)


func _add_key(action: String, keycode: Key) -> void:
	_ensure_action(action)
	var event := InputEventKey.new()
	event.physical_keycode = keycode  # theo vị trí phím, không phụ thuộc bố cục bàn phím
	InputMap.action_add_event(action, event)


func _add_mouse_button(action: String, button: MouseButton) -> void:
	_ensure_action(action)
	var event := InputEventMouseButton.new()
	event.button_index = button
	InputMap.action_add_event(action, event)


func _add_joy_button(action: String, button: JoyButton) -> void:
	_ensure_action(action)
	var event := InputEventJoypadButton.new()
	event.button_index = button
	if InputMap.action_has_event(action, event):
		return  # bản Godot khác có thể đã gán sẵn: không gán trùng
	InputMap.action_add_event(action, event)
