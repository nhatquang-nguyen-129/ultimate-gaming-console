# Toast — thông báo nhỏ hiện lên vài giây rồi tự mờ đi.
# Cách dùng: $Toast.show_message("Disc detected")
class_name Toast
extends PanelContainer

const FADE_TIME: float = 0.2
const SHOW_TIME: float = 2.5

var _tween: Tween

@onready var _label: Label = $MessageLabel


func show_message(text: String) -> void:
	_label.text = text
	Sfx.play("notify")
	if _tween:
		_tween.kill()  # đang hiện thông báo cũ thì thay luôn
	# Chuỗi tween chạy lần lượt: hiện dần -> đứng yên -> mờ dần.
	# "modulate:a" là kênh alpha (độ trong suốt) của node.
	_tween = create_tween()
	_tween.tween_property(self, "modulate:a", 1.0, FADE_TIME)
	_tween.tween_interval(SHOW_TIME)
	_tween.tween_property(self, "modulate:a", 0.0, FADE_TIME * 1.5)
