# Màn hình Home — bản giữ chỗ của Giai đoạn 0.
# Giai đoạn 1 sẽ thay bằng giao diện thật (ảnh nền, GameRow, CardRow).
#
# Ghi chú cho người quen Python:
# - Mỗi file .gd giống một class Python. "extends Control" ~ "class Home(Control):".
# - Script này được GẮN vào node gốc "Home" trong home.tscn, nên "self" chính là node đó.
extends Control

# @onready: chỉ lấy node con khi scene đã dựng xong (lúc _ready chạy).
# "$InfoLabel" là cách viết tắt của get_node("InfoLabel") — tìm node con theo tên.
@onready var info_label: Label = $InfoLabel


# _ready() được Godot tự gọi MỘT LẦN khi node và mọi node con đã vào cây scene.
# Tương tự __init__ trong Python, nhưng chạy sau khi các node con đã sẵn sàng.
func _ready() -> void:
	var version: String = Engine.get_version_info()["string"]
	# Chữ hiển thị trên giao diện dùng tiếng Anh (xem CLAUDE.md mục 7.1).
	info_label.text = "Phase 0 — project is running (Godot %s)\nPress Esc / B to quit" % version


# _unhandled_input() được gọi mỗi khi có input (phím, chuột, gamepad)
# mà chưa node nào khác xử lý. Ta hỏi theo TÊN ACTION, không hỏi phím cụ thể:
# "ui_cancel" mặc định đã gán sẵn cho Esc và nút B của gamepad.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_tree().quit()  # Thoát ứng dụng (chỉ để tiện thử nghiệm ở giai đoạn này)
