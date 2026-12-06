# WindowsShell — hàm dùng chung để chạy một đoạn script PowerShell và lấy kết quả.
#
# Script được gửi bằng -EncodedCommand (base64 của chuỗi UTF-16LE), nên không phải lo
# chuyện dấu nháy hay dấu cách trong đường dẫn.
#
# OS.execute CHẶN cho tới khi PowerShell chạy xong (thường nửa giây đến một giây),
# vì vậy chỉ gọi hàm này trong luồng phụ (WorkerThreadPool), không gọi trên luồng giao diện.
#
# Ghi chú cho người quen Python: "static func" giống @staticmethod, gọi thẳng
# WindowsShell.run_powershell(...) mà không cần tạo object.
class_name WindowsShell
extends RefCounted


# Trả về {"exit_code": int, "output": String}. output chỉ gồm stdout: KHÔNG gộp stderr, vì khi
# stderr bị chuyển hướng PowerShell còn ghi thêm thông tin tiến trình dạng "#< CLIXML ...",
# làm output không bao giờ rỗng (ví dụ AutoStart sẽ tưởng là đã bật).
static func run_powershell(script: String) -> Dictionary:
	var encoded: String = Marshalls.raw_to_base64(script.to_utf16_buffer())
	var output: Array = []
	var exit_code: int = OS.execute(
		"powershell.exe", ["-NoProfile", "-NonInteractive", "-EncodedCommand", encoded], output
	)
	return {"exit_code": exit_code, "output": "".join(PackedStringArray(output)).strip_edges()}


# Bọc chuỗi bằng nháy đơn cho PowerShell (nháy đơn bên trong được nhân đôi).
static func quote(text: String) -> String:
	return "'%s'" % text.replace("'", "''")
