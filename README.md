# RetroDisc Console

Launcher game kiểu console cho PC Windows 10/11: giao diện toàn màn hình, điều khiển bằng chuột, bàn phím hoặc gamepad. Launcher quản lý thư viện game (mỗi game trỏ tới một file `.exe`) và chạy game. Với đĩa game, launcher mở đĩa ra để bạn tự cài bằng bộ cài gốc, rồi thêm game vào thư viện.

Thiết kế chi tiết: xem [CLAUDE.md](CLAUDE.md).

## Yêu cầu

- Windows 10/11
- **Godot 4.7.x stable, bản Standard** (không dùng bản .NET, không dùng bản beta)
  Tải tại <https://godotengine.org/download/archive/>, chọn bản 4.7.x mới nhất → *Windows 64-bit, Standard*.
- (Tùy chọn) Python + `pip install gdtoolkit` để format/lint GDScript.

## Chạy thử

```powershell
# Mở project trong editor
godot --editor --path launcher

# Chạy launcher không qua editor
godot --path launcher
```

Hoặc mở Godot → **Import** → chọn file `launcher/project.godot` → bấm **Run** (F5).

## Cấu trúc

```
launcher/        Project Godot
  scenes/        Các màn hình (.tscn) và script đi kèm
  scripts/       Autoload và script dùng chung
  assets/        Font, âm thanh, ảnh, shader (nguồn ghi trong assets/CREDITS.md)
  config/        Cấu hình mặc định
```

## Lưu ý

Không commit ROM, ISO, BIOS, file game hay ảnh bìa có bản quyền vào repo.
