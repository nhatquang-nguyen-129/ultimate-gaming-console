# JsonFile — đọc/ghi file JSON an toàn, dùng chung cho Settings và Library.
#
# Ghi theo kiểu "atomic": ghi ra file tạm .tmp trước, ghi xong mới đổi tên đè lên file thật.
# Nếu mất điện giữa chừng thì file cũ vẫn còn nguyên, không bị hỏng một nửa.
#
# Ghi chú cho người quen Python: tương đương một module có 2 hàm json.load / json.dump,
# nhưng trả về lỗi thay vì ném exception (GDScript không có try/except).
class_name JsonFile
extends RefCounted


# Đọc file JSON. Trả về Dictionary/Array nếu đọc được, null nếu thiếu file hoặc sai định dạng.
static func read(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var text: String = FileAccess.get_file_as_string(path)
	if text == "":
		push_warning("JsonFile: không đọc được %s (lỗi %s)" % [path, FileAccess.get_open_error()])
		return null
	var json := JSON.new()
	if json.parse(text) != OK:
		push_warning(
			(
				"JsonFile: %s sai định dạng ở dòng %d: %s"
				% [path, json.get_error_line(), json.get_error_message()]
			)
		)
		return null
	return json.data


# Ghi dữ liệu ra file JSON (thụt lề 2 dấu cách cho dễ đọc). Trả về OK nếu thành công.
static func write(path: String, data: Variant) -> Error:
	var dir_error: Error = DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if dir_error != OK:
		return dir_error

	var tmp_path: String = path + ".tmp"
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(data, "  "))
	file.close()

	# Windows không cho đổi tên đè lên file đang có, nên xóa file cũ trước.
	if FileAccess.file_exists(path):
		var remove_error: Error = DirAccess.remove_absolute(path)
		if remove_error != OK:
			return remove_error
	return DirAccess.rename_absolute(tmp_path, path)
