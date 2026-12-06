# PromptBar — hàng gợi ý nút, ví dụ:  [Enter] Play    [M] Options    [Q][E] Tabs
#
# Mỗi gợi ý gồm một hoặc vài ButtonGlyph và một chữ mô tả. Các ButtonGlyph tự đổi biểu tượng
# khi người dùng chuyển giữa chuột/phím và gamepad, nên PromptBar không cần làm gì thêm.
#
# Hai cách dùng:
#   1. Gợi ý cố định: điền `fixed_prompts` trong Inspector / file .tscn,
#      ví dụ ["ui_accept:Select", "ui_cancel:Back"]. Không cần viết code.
#   2. Gợi ý đổi theo ngữ cảnh (như ở Home): gọi set_prompts() từ code, ví dụ
#      set_prompts([["ui_accept", "Play"], [["tab_prev", "tab_next"], "Tabs"]])
#
# Vì sao các gợi ý được tạo bằng code mà không đặt sẵn trong .tscn?
# Danh sách gợi ý thay đổi theo màn hình và theo thứ đang chọn (game, ô Add Game, hàng nút...),
# nên dựng lại bằng code đơn giản hơn là bật/tắt nhiều node đặt sẵn.
class_name PromptBar
extends HBoxContainer

# Mỗi phần tử có dạng "action:Label". Nhiều action dùng chung một chữ thì nối bằng "+",
# ví dụ "tab_prev+tab_next:Tabs".
@export var fixed_prompts: PackedStringArray = []
@export var font_size: int = 20
@export var glyph_height: float = 32.0
@export var text_color: Color = Color(0.85, 0.87, 0.92, 0.9)

# Danh sách đang hiển thị, để không dựng lại khi không có gì thay đổi.
var _current: Array = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not fixed_prompts.is_empty():
		var prompts: Array = []
		for entry: String in fixed_prompts:
			var parts: PackedStringArray = entry.split(":", true, 1)
			var label: String = parts[1] if parts.size() > 1 else ""
			prompts.append([Array(parts[0].split("+")), label])
		set_prompts(prompts)


# prompts: mảng các [action, chữ], trong đó action là một String hoặc một mảng String.
func set_prompts(prompts: Array) -> void:
	if prompts == _current:
		return
	_current = prompts.duplicate(true)
	for child: Node in get_children():
		child.queue_free()
	for prompt: Array in prompts:
		add_child(_make_prompt(prompt[0], prompt[1]))


func _make_prompt(actions: Variant, text: String) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 10)
	var action_list: Array = actions if actions is Array else [actions]
	for action: String in action_list:
		var glyph := ButtonGlyph.new()
		glyph.glyph_height = glyph_height
		glyph.action = action
		glyph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		box.add_child(glyph)
	if text != "":
		var label := Label.new()
		label.text = text
		label.add_theme_font_size_override("font_size", font_size)
		label.add_theme_color_override("font_color", text_color)
		label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		box.add_child(label)
	return box
