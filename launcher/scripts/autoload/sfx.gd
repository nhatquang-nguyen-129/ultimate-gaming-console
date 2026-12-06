# Sfx — autoload phát âm thanh giao diện.
#
# Cách dùng ở bất kỳ script nào:  Sfx.play("move")
#
# Ghi chú cho người quen Python:
# - preload() nạp file lúc biên dịch script (giống import ở đầu file).
#   File phải nằm trong project (res://).
# - AudioStreamPlayer là một node phát âm thanh. Ta tạo sẵn mỗi âm một node rồi gọi .play().
extends Node

# Tên ngắn -> file âm thanh (tạo bằng tools/generate_ui_sounds.py)
const SOUNDS: Dictionary = {
	"move": preload("res://assets/sounds/ui_move.wav"),
	"select": preload("res://assets/sounds/ui_select.wav"),
	"back": preload("res://assets/sounds/ui_back.wav"),
	"notify": preload("res://assets/sounds/ui_notify.wav"),
	"boot": preload("res://assets/sounds/ui_boot.wav"),
}

# Âm lượng 0..1, đọc từ settings.json (audio.sfx).
var volume: float = 0.8:
	set(value):
		volume = clampf(value, 0.0, 1.0)
		for player: AudioStreamPlayer in _players.values():
			# linear_to_db(0) = -inf, nên tắt tiếng thì đặt hẳn -80 dB (coi như im lặng).
			player.volume_db = linear_to_db(volume) if volume > 0.0 else -80.0

var _players: Dictionary = {}


func _ready() -> void:
	volume = Settings.sfx_volume()  # Settings là autoload nạp trước Sfx (xem project.godot)
	# Tạo node bằng code ở đây là hợp lý: chỉ là node phát âm thanh vô hình, số lượng theo SOUNDS.
	for sound_name: String in SOUNDS:
		var player := AudioStreamPlayer.new()
		player.stream = SOUNDS[sound_name]
		player.max_polyphony = 4  # cho phép các tiếng "tích" chồng nhau khi cuộn nhanh
		player.volume_db = linear_to_db(volume) if volume > 0.0 else -80.0
		add_child(player)
		_players[sound_name] = player


func play(sound_name: String) -> void:
	var player: AudioStreamPlayer = _players.get(sound_name)
	if player == null:
		push_warning("Sfx: không có âm thanh tên '%s'" % sound_name)
		return
	player.play()
