# InputMode — autoload (singleton) quản lý input chung của launcher.
#
# Hai nhiệm vụ:
#   1. Đăng ký các action (ui_left, ui_accept, options, eject...) cho bàn phím, chuột, gamepad.
#   2. Theo dõi người dùng đang dùng thiết bị nào (chuột/phím hay gamepad) để:
#      - ẩn/hiện con trỏ chuột
#      - đổi chữ gợi ý nút ("A Select" hay "Enter Select")
#
# Ghi chú cho người quen Python:
# - Autoload giống một module Python được import sẵn ở mọi nơi: gọi InputMode.mode từ bất kỳ script nào.
# - "signal" giống một danh sách callback: nơi khác "connect" hàm của họ vào, ta "emit" thì
#   tất cả hàm đó được gọi. Tương tự pattern observer.
extends Node

# Phát ra khi người dùng đổi thiết bị (ví dụ đang dùng phím rồi bấm gamepad).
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
			_update_pad_style(event.device)
			_set_mode(Mode.GAMEPAD)
	elif event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		if absf(motion.axis_value) > STICK_THRESHOLD:
			_update_pad_style(motion.device)
			_set_mode(Mode.GAMEPAD)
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
	return mode == Mode.KEYBOARD_MOUSE \
		and Time.get_ticks_msec() - _last_mouse_motion_msec <= MOUSE_RECENT_MSEC


# Chữ gợi ý nút cho một action, theo thiết bị đang dùng.
# Ví dụ: prompt_for("ui_accept") -> "A" (Xbox), "Cross" (PlayStation) hoặc "Enter".
func prompt_for(action: String) -> String:
	if mode == Mode.GAMEPAD:
		var xbox: Dictionary = {"ui_accept": "A", "ui_cancel": "B", "options": "Y", "eject": "View"}
		var ps: Dictionary = {
			"ui_accept": "Cross", "ui_cancel": "Circle", "options": "Triangle", "eject": "Share"
		}
		var table: Dictionary = ps if pad_style == PadStyle.PLAYSTATION else xbox
		return table.get(action, action)
	var keys: Dictionary = {"ui_accept": "Enter", "ui_cancel": "Esc", "options": "M", "eject": "E"}
	return keys.get(action, action)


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


func _update_pad_style(device: int) -> void:
	var joy_name: String = Input.get_joy_name(device).to_lower()
	var is_ps: bool = (
		joy_name.contains("ps4") or joy_name.contains("ps5") or joy_name.contains("playstation")
		or joy_name.contains("dualsense") or joy_name.contains("dualshock")
		or joy_name.contains("sony")
	)
	pad_style = PadStyle.PLAYSTATION if is_ps else PadStyle.XBOX


# --- Đăng ký action -------------------------------------------------------------
# Vì sao đăng ký bằng code thay vì Project Settings → Input Map?
# Trong project.godot mỗi phím được lưu thành một dòng "Object(InputEventKey, ...)" rất dài,
# khó đọc và khó review. Viết bằng code thì nhìn một chỗ là thấy hết bảng phím (CLAUDE.md mục 7.3).
# Các action ui_* có sẵn của Godot đã gán mũi tên, D-pad, cần trái, Enter/Space, Esc, nút A/B;
# ở đây chỉ BỔ SUNG thêm.
func _register_actions() -> void:
	# WASD cho di chuyển
	_add_key("ui_left", KEY_A)
	_add_key("ui_right", KEY_D)
	_add_key("ui_up", KEY_W)
	_add_key("ui_down", KEY_S)
	# Quay lại: thêm Backspace và nút Back (nút bên hông) của chuột
	_add_key("ui_cancel", KEY_BACKSPACE)
	_add_mouse_button("ui_cancel", MOUSE_BUTTON_XBUTTON1)

	# Menu của tile: phím M, nút Y / Start
	_ensure_action("options")
	_add_key("options", KEY_M)
	_add_joy_button("options", JOY_BUTTON_Y)
	_add_joy_button("options", JOY_BUTTON_START)

	# Mở khay đĩa: phím E, nút View/Select (dùng từ Giai đoạn 3)
	_ensure_action("eject")
	_add_key("eject", KEY_E)
	_add_joy_button("eject", JOY_BUTTON_BACK)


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
	InputMap.action_add_event(action, event)
