# CLAUDE.md — RetroDisc Console

> Tên dự án tạm thời, có thể đổi sau.

## 1. Dự án là gì

Một **launcher game kiểu console** chạy trên PC Windows. Mục tiêu là cảm giác dùng console:

- Bật máy là vào thẳng launcher toàn màn hình.
- Giao diện Home kiểu console hiện đại: **ảnh nền lớn đổi theo game đang chọn**, **hàng tile game** ngang ở cuối màn hình, 2 tab Library / Settings (xem mục 7).
- Điều khiển được bằng **chuột + bàn phím** và **gamepad** (xem mục 7.3).

**Launcher chỉ QUẢN LÝ và CHẠY game, KHÔNG tự cài game.**

- Mỗi game trong thư viện là một entry trỏ tới **file `.exe`**. Bấm tile thì chạy file đó. Launcher không chạy game qua link hay giao thức của cửa hàng game (không `steam://`…) và không tích hợp dịch vụ nào của Steam.
- Đĩa game (CD/DVD) là **đĩa gốc đã chuẩn bị sẵn**. Launcher chỉ phát hiện đĩa, mở đĩa ra (Explorer / `setup.exe`), rồi **chờ** người dùng tự cài bằng bộ cài của game. Người dùng bấm "Đã cài xong" thì quay về bước trỏ file `.exe`.
- Launcher **không** giải nén, không chép dữ liệu game, không kiểm tra checksum, không có định dạng đĩa riêng.

Toàn bộ dự án là **một project Godot** trong `launcher/`.

## 2. Về người dùng / chủ dự án — QUAN TRỌNG

- Chủ dự án **quen Python** (dùng trong ETL pipeline), **chưa từng làm ứng dụng Windows hay Godot**.
- Vì vậy khi viết GDScript:
  - **Chú thích rõ ràng bằng tiếng Việt**, nhất là những chỗ khác với Python (signal, node tree, `_ready`, `_process`, `@onready`, `await`, scene `.tscn`).
  - Khi đưa ra khái niệm Godot mới, giải thích ngắn gọn bằng cách so sánh với Python khi có thể.
  - Ưu tiên code đơn giản, dễ đọc hơn code "thông minh".
  - Ưu tiên **tạo node bằng file `.tscn` có cấu trúc rõ ràng**. Nếu dựng UI bằng code thì ghi chú lý do.
- Giao tiếp với người dùng **bằng tiếng Việt**.
- Mỗi lần xong một bước, nói rõ cách **chạy thử / kiểm tra** (mở scene nào, bấm phím / nút gì).

## 3. Công nghệ & công cụ

| Hạng mục | Lựa chọn | Ghi chú |
|---|---|---|
| Engine | **Godot 4.7.x stable**, bản Standard (không phải .NET) | Ghi cố định phiên bản trong README. Không dùng bản beta |
| Ngôn ngữ | **GDScript** có static typing (`var x: int`, `func f() -> void`) | |
| Renderer | **Compatibility** (OpenGL) | Launcher chỉ có 2D; nhẹ GPU vì vẫn chạy ngầm khi chơi game |
| Tiết kiệm tài nguyên | `low_processor_mode` + giảm `Engine.max_fps` khi game đang chạy | |
| Tích hợp Windows | `OS.execute` gọi PowerShell / `tasklist` | Eject, chạy exe với thư mục làm việc, kiểm tra tiến trình, đọc shortcut. Chưa cần GDExtension |
| Test | **gdUnit4** | Cho phần logic (Library, Settings, gợi ý shortcut…) |
| Lint / format | **gdtoolkit** (`pip install gdtoolkit` → `gdformat`, `gdlint`) | |
| Editor | VS Code + extension "godot-tools", hoặc editor có sẵn của Godot | |
| Icon cho `.exe` khi export | Có sẵn trong Godot (`application/modify_resources`) | Godot 4.7 tự gắn icon `config/icon` vào `.exe`, không cần rcedit. Preset ở `launcher/export_presets.cfg`. Project tắt `editor/export/convert_text_resources_to_binary`: bước chuyển `.tscn` sang nhị phân của Godot 4.7 làm rơi thuộc tính `PackedStringArray` (ví dụ `fixed_prompts` của PromptBar) |
| Font | **Be Vietnam Pro** hoặc **Inter** (OFL) | Giao diện tiếng Anh, nhưng font vẫn phải có đủ dấu tiếng Việt vì tên game có thể là tiếng Việt |
| Âm thanh UI, icon nút | **Kenney UI Audio**, **Kenney Input Prompts** (CC0) | Ghi nguồn trong `assets/CREDITS.md` |

Nền tảng: **chỉ Windows 10/11**.

## 4. Cấu trúc thư mục repo

```
/
├─ CLAUDE.md
├─ README.md
├─ .gitignore
├─ tools/                       # Script phụ trợ (Python), ví dụ generate_ui_sounds.py tạo âm thanh UI
└─ launcher/                    # Project Godot (chứa project.godot)
   ├─ project.godot
   ├─ scenes/
   │  ├─ boot/                  # Màn hình khởi động (logo + âm thanh)
   │  ├─ home/                  # Màn hình chính: ảnh nền + 2 hàng
   │  ├─ add_game/              # Card "+": chọn exe, chờ đĩa, chờ cài, gợi ý shortcut
   │  ├─ game_options/          # Menu tùy chọn của tile: Rename / Sort / Change Artwork / Remove from Library
   │  ├─ settings/              # Nội dung tab Settings (SettingsPanel)
   │  └─ components/            # GameTile, ButtonGlyph, PromptBar, Toast, VirtualKeyboard...
   ├─ scripts/
   │  ├─ autoload/              # Singleton toàn cục (xem mục 5)
   │  ├─ json_file.gd           # Đọc/ghi JSON an toàn (ghi file tạm rồi đổi tên)
   │  └─ windows_shell.gd       # Chạy script PowerShell (-EncodedCommand), chỉ gọi trong luồng phụ
   ├─ assets/
   │  ├─ fonts/  sounds/  images/  shaders/
   │  ├─ theme/launcher_theme.tres   # Theme chung: font, Button, LineEdit
   │  └─ CREDITS.md
   └─ tests/                    # gdUnit4
```

## 5. Kiến trúc launcher

### 5.1 Autoload (singleton) — đăng ký trong Project Settings → Globals → Autoload

| Autoload | Nhiệm vụ |
|---|---|
| `Settings` | Đọc/ghi `settings.json` (đường dẫn thư viện, thư mục quét game, âm lượng…) |
| `Library` | Quản lý `library.json`: thêm/xóa/sửa game, cập nhật `last_played`. Phát signal `library_changed` |
| `Artwork` | Nạp ảnh của game (bìa, nền, logo, thẻ) từ đĩa cứng **trong luồng phụ**, có cache; trả ảnh mặc định khi thiếu |
| `InputMode` | Theo dõi thiết bị dùng gần nhất (chuột/phím hay gamepad); phát signal `input_mode_changed`; ẩn/hiện con trỏ chuột |
| `DiscWatcher` | Tìm các ổ đĩa quang, poll mỗi ~1,5s; phát `disc_inserted(drive: String, label: String)` và `disc_removed(drive: String)`; mở khay (eject) |
| `GameRunner` | Chạy game, theo dõi tiến trình, phát `game_started(game_id)` và `game_exited(game_id)`; giữ cờ `is_game_running` |
| `GameFinder` | Tìm game đã cài để thêm bằng gamepad: đọc shortcut `.lnk` (Desktop, Start Menu) + quét thư mục game, chạy trong luồng phụ; phát `search_finished(results)` |
| `AutoStart` | Bật / tắt "Start with Windows" (registry `HKCU\...\Run`, giá trị `RetroDisc`), đọc / ghi trong luồng phụ; phát `changed(enabled, message)` |
| `Sfx` | Phát âm thanh UI (khởi động, di chuyển, chọn, quay lại, đĩa vào, thêm game xong) |

Nguyên tắc: **scene giao tiếp với autoload qua signal**. Scene không tự đọc file, ổ đĩa hay gọi PowerShell.

### 5.2 Luồng chính

```
Boot ──▶ Home
          │
          ├─ chọn tile game ──▶ GameRunner.launch() ──▶ (game chạy) ──▶ game_exited ──▶ Home
          │
          └─ card [ + ] "Add Game"
                ├─ "Choose .exe" ──────────────────────────────────────┐
                │    (gợi ý shortcut / quét thư mục / hộp thoại Windows)│
                │                                                       │
                └─ "Install from disc"                                  │
                     ▼                                                  │
                "Please insert a game disc"  [Open Tray] [Cancel]       │
                     ▼ disc_inserted                                    │
                "Disc detected: <label>"  [Run Setup*] [Open Disc] [Eject Disc] [Cancel]
                     ▼                                                  │
                Launcher thu nhỏ, mở setup / Explorer                   │
                "Waiting for installation…"                             │
                  [Open Disc] [Done Installing] [Choose the .exe file] [Cancel]
                     ▼ Done Installing                                  ▼
                "New Games": shortcut tạo sau lúc bắt đầu chờ ──▶ Xác nhận tên ──▶ Library.add_game() ──▶ Home (tile mới)
```
\* "Run Setup" chỉ hiện khi tìm thấy bộ cài trên đĩa: dòng `open=` trong `autorun.inf`, hoặc `setup.exe` / `install.exe` / `autorun.exe` ở thư mục gốc. Bộ cài chạy bằng `OS.shell_open()` (qua Windows Shell) để hộp thoại UAC vẫn hiện được.

- Đang chờ cài mà đổi đĩa (bộ cài đòi đĩa 2) thì vẫn ở bước chờ cài, chỉ bật/tắt nút "Open Disc".
- Không tìm thấy shortcut mới (một số bộ cài không tạo shortcut) thì người dùng chọn "Choose the .exe file".
- Nếu đưa đĩa vào khi đang ở Home thì hiện toast "Disc detected: <label> • Open Add Game to install it", TopBar hiện **DISC <label>** và thanh gợi ý thêm nút **Eject**.

### 5.3 Phát hiện đĩa

- Godot không biết ổ nào là ổ đĩa quang. `DiscWatcher` hỏi Windows bằng .NET `System.IO.DriveInfo` (một lệnh PowerShell lấy được loại ổ, có đĩa chưa và tên đĩa):
  ```powershell
  [System.IO.DriveInfo]::GetDrives()   # DriveType = CDRom, IsReady, VolumeLabel
  ```
  Có thể ghi đè danh sách ổ bằng `settings.json` (`disc_drives`, ví dụ `["E:"]`).
- Poll mỗi 1,5 giây **trong luồng phụ**, không chặn UI:
  - Kiểm tra nhanh từng ổ đã biết bằng `DirAccess.dir_exists_absolute("E:/")` (không gọi PowerShell).
  - Chỉ gọi lại PowerShell khi có thay đổi: đĩa vào / ra, hoặc danh sách ký tự ổ đổi (`DirAccess.get_drive_name()`, ví dụ khi mount file `.iso`).
  - Không poll khi đang chơi game. Lần quét đầu không phát `disc_inserted` (đĩa nằm sẵn trong ổ lúc mở launcher).
- Để test không cần đĩa thật: chuột phải một file `.iso` → Mount. `DriveInfo` coi nó là ổ `CDRom`.

### 5.4 Mở khay đĩa (Eject)
Godot không có API sẵn. `DiscWatcher.eject()` chạy một script PowerShell trong luồng phụ:
- **Ổ ảo** (file `.iso` đang mount): `Get-DiskImage -Volume` rồi `Dismount-DiskImage`.
- **Ổ thật**: lệnh MCI của `winmm.dll` (`open E: type cdaudio alias x` → `set x door open`). Nếu lỗi thì dùng `Shell.Application ... InvokeVerb("Eject")` và chờ vài giây (lệnh này bất đồng bộ).

### 5.5 Chạy game & quay về

- **`kind: "exe"`**: chạy qua PowerShell để đặt được **thư mục làm việc** (nhiều game cũ cần thư mục làm việc = thư mục chứa exe; `OS.create_process()` không có tham số này) và lấy PID:
  ```powershell
  (Start-Process -FilePath "<exe>" -ArgumentList "<args>" -WorkingDirectory "<dir>" -PassThru).Id
  ```
  Giả lập cũng là `exe`: `target` = exe của giả lập, `args` = tham số + đường dẫn ROM.
- **Theo dõi khi nào game thoát**: `OS.is_process_running()` chỉ đáng tin với tiến trình do Godot tự tạo, nên poll trong Thread mỗi ~2s:
  ```powershell
  tasklist /FI "PID eq 1234" /NH
  ```
  Nếu entry có `wait_process` (exe chính chỉ là trình khởi chạy rồi tự thoát) thì kiểm tra theo tên: `tasklist /FI "IMAGENAME eq game.exe"`.
- Khi game chạy: launcher **thu nhỏ cửa sổ**, bật `low_processor_mode`, `Engine.max_fps = 15`. Khi game thoát: khôi phục cửa sổ, đưa lên trước. Windows hay chặn chương trình chạy nền tự giành focus, nên `GameRunner` gọi thêm PowerShell (`SetForegroundWindow` + `AttachThreadInput`, dự phòng bằng cách giả lập phím Alt).
- **`home_combo`** (giữ Select + Start khoảng 0,8 giây khi đang chơi): launcher hiện lại mà **không dừng game**, Home mở `GameOverlay` (`scenes/home/game_overlay`):
  - **Resume Game** (hoặc B / Esc): thu nhỏ launcher, đưa cửa sổ game lên trước.
  - **Close Game**: bấm 2 lần để xác nhận, rồi `taskkill /PID <pid> /T /F` (và `/IM <wait_process>` nếu có). Giống "End task", phần chưa lưu trong game bị mất, **không xóa file nào**.
  - Game tự thoát trong lúc hộp thoại đang mở thì hộp thoại tự đóng.
- **Game cần quyền Admin** (UAC không bấm được bằng gamepad): báo lỗi thân thiện, hướng dẫn đặt chế độ tương thích một lần hoặc chạy launcher bằng quyền Admin.

## 6. Định dạng dữ liệu

### 6.1 Vị trí file cấu hình và thư mục thư viện
- Project bật "custom user dir" tên `RetroDisc`, nên `user://` = **`%APPDATA%\RetroDisc\`**.
- `settings.json` luôn nằm ở **`user://settings.json`**. Lần chạy đầu tự tạo với giá trị mặc định (giá trị mặc định nằm trong `settings.gd`).
- Thư viện mặc định là **`user://library/`**, đổi được bằng `library_path` trong `settings.json`. Không mặc định ổ `D:` vì trên nhiều máy `D:` là ổ đĩa quang.
```
<library_path>/
├─ library.json
└─ games/
   └─ <game-id>/
      └─ art/              # CHỈ chứa ảnh, KHÔNG chứa dữ liệu game
         └─ cover.jpg      # (hoặc .png/.jpeg/.webp) MỘT ảnh 1920×1080 (16:9) dùng cho cả tile lẫn ảnh nền
```
`Artwork` tạo 2 bản từ ảnh này: `thumb` 480×270 cho tile (nạp cho mọi game) và `full` tối đa 1920×1080 cho ảnh nền (chỉ giữ 8 game gần nhất trong bộ nhớ).

### 6.2 `library.json`
```json
{
  "format_version": 1,
  "games": [
    {
      "id": "age-of-empires-ii",
      "title": "Age of Empires II",
      "launch": {
        "kind": "exe",
        "target": "C:/Games/Age of Empires II/empires2.exe",
        "args": [],
        "working_dir": "",
        "wait_process": ""
      },
      "added_at": "2026-12-06T20:00:00",
      "last_played": null,
      "play_count": 0,
      "play_time": 0,
      "favorite": false
    }
  ],
  "favorite_order": ["age-of-empires-ii"]
}
```
- `launch.kind`: luôn là `"exe"` (giữ trường này để mở rộng về sau). Entry có kind khác bị từ chối khi chạy, kèm thông báo thân thiện.
- `target` là **đường dẫn tuyệt đối**, dùng `/`.
- `working_dir` để trống = thư mục chứa `target`.
- `wait_process`: tên exe thật cần theo dõi, để trống nếu không cần.
- `id`: tạo từ tên game (slug), thêm hậu tố `-2`, `-3` nếu trùng.
- `play_time`: tổng số giây đã chơi. `favorite`: game được ghim lên đầu hàng tile, có ★. Entry cũ thiếu 2 trường này được coi là `0` / `false`.
- `favorite_order`: thứ tự game Favorite do người dùng tự sắp (kéo thả / Move). Rỗng = Favorite xếp theo Recent. Game vừa được đánh dấu Favorite mà chưa có trong danh sách thì đứng đầu nhóm Favorite.
- **"Remove from Library" chỉ gỡ game khỏi launcher:** xóa entry + thư mục `games/<id>/` của launcher (chỉ chứa ảnh), **tuyệt đối không đụng tới file game trên ổ**. Launcher không có chức năng xóa / gỡ cài đặt game.

### 5.6 Khởi động cùng Windows
- `AutoStart` ghi giá trị `RetroDisc` vào `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` (không cần quyền Admin), chỉ đụng tới đúng giá trị này.
- Lệnh ghi vào: bản export → `"<đường dẫn>\RetroDisc.exe"`. Chạy từ source → `"<godot.exe>" --path "<thư mục launcher>"`.
- Trạng thái thật nằm trong registry, không lưu trong `settings.json`. Bản export bị dời sang thư mục khác thì lúc mở launcher tự cập nhật lại đường dẫn.
- Kết hợp với chế độ toàn màn hình + màn hình Boot: bật máy là vào thẳng launcher.

### 6.3 `settings.json`
```json
{
  "format_version": 1,
  "library_path": "",
  "disc_drives": [],
  "scan_folders": ["C:/Games"],
  "audio": { "music": 0.6, "sfx": 0.8 },
  "fullscreen": true
}
```
- `fullscreen`: `true` = toàn màn hình (`Window.MODE_FULLSCREEN`, kiểu borderless để chuyển qua lại với game nhanh), `false` = cửa sổ thường. Đổi trong tab Settings.
- `library_path` rỗng = `user://library`.
- `disc_drives` rỗng = tự phát hiện ổ đĩa quang (mục 5.3).

## 7. Giao diện (UI/UX)

### 7.1 Chung
- **Ngôn ngữ giao diện: tiếng Anh.** Mọi chữ hiển thị cho người dùng (nút, tiêu đề, thông báo, toast, gợi ý nút) viết bằng tiếng Anh. Chú thích trong code và giao tiếp với chủ dự án vẫn bằng tiếng Việt (mục 2).
- **Toàn màn hình**, 1920×1080 làm chuẩn, `stretch mode = canvas_items`, `aspect = expand`.
- **Hạn chế chữ**: không có đoạn mô tả / giải thích / "Tip" trên màn hình. Nút và tiêu đề là câu ngắn kiểu việc cần làm ("Choose an image file", "Finish the installer, then choose Done Installing"). Yêu cầu (ví dụ kích thước ảnh) thì **kiểm tra khi làm**, sai thì báo ngắn bằng toast / dòng lỗi, không viết sẵn lên màn hình. Chỉ giữ cảnh báo an toàn thật cần thiết, viết ngắn ("Game files stay on your PC.").
- Âm thanh cho mọi thao tác: di chuyển, chọn, quay lại, đĩa vào, thêm game xong.
- Phong cách lấy cảm hứng từ home screen console hiện đại, nhưng **không dùng logo, icon, màu đặc trưng, font hay âm thanh có bản quyền của Microsoft / Sony / Nintendo**. Tự chọn màu nhấn riêng.

### 7.2 Home
```
┌──────────────────────────────────────────────────────────────┐
│ RetroDisc  [LB] Library  Settings [RB]      DISC LABEL 13:45 │  ← TopBar (2 tab)
│                                                              │
│  ẢNH BÌA 1920×1080 CỦA GAME ĐANG CHỌN PHỦ TOÀN MÀN HÌNH       │  ← Hero (tối dần bên trái + dưới)
│                                                              │
│  Tên Game Rất To                                             │  ← TitleLabel
│  Played today  ·  1 h 30 min in total                        │  ← PlayedLabel
│  ( Play )  ( Options )  ( ★ )                                │  ← Actions (ô Add a Game: không có)
│                                                              │
│ ╔══════════╗ ┌──────┐┌──────┐┌──────┐┌──────┐┌──────┐        │  ← GameRow (tile 16:9)
│ ║★ĐANG CHỌN║ │★     ││      ││      ││      ││      │        │
│ ╚══════════╝ └──────┘└──────┘└──────┘└──────┘└──────┘        │
│ A Play   X Options   Y Favorite   LB RB Tabs           3 / 12│  ← PromptBar, CounterLabel
└──────────────────────────────────────────────────────────────┘
```
- **InfoBox** chỉ có tên game, dòng "Played…" và các nút: không hiện tên file exe, ngày thêm hay pill (EXE / FAVORITE…); game Favorite đã có ★ trên tile.
- **Hero**: ảnh bìa của game đang chọn (2 `TextureRect` chồng nhau, crossfade). Trong lúc chờ bản `full` thì hiện tạm bản `thumb`. Không có ảnh thì dùng dải màu.
- **Tab**: chỉ có `Library` và `Settings`.
  - `Library`: hàng tile theo thứ tự **[ + ] Add a Game → game Favorite (ghim) → các game khác theo Recent** (`Library.get_home_games()`). "Recent" = hoạt động gần nhất: lần chơi gần nhất, hoặc lúc thêm vào nếu chưa chơi. Mở launcher (sau màn hình Boot) thì chọn sẵn ô Add a Game.
  - `Settings` (`scenes/settings/settings_panel`): thay chỗ InfoBox + GameRow. Các mục: **Sound effects** (0–100%, A đổi vòng, ←/→ tăng giảm), **Display** (Full screen / Window), **Start with Windows** (On / Off), **Sort Favorites by recent play**, **Open launcher data folder**, **Exit RetroDisc** (bấm 2 lần), dòng phiên bản. Các mục là Button dùng hệ thống focus; B = về tab Library.
- **Ô Add a Game**: màu xanh nhấn, luôn ở đầu hàng, **không có nút Play / Options / ★** (bấm A trên ô là mở hộp thoại). Khi chọn ô này: không hiện chữ ở vùng thông tin, ảnh nền là nền sóng của màn hình Boot (`WaveBackground`) kèm logo + chữ RetroDisc ở giữa (`AddHero`), hiện / ẩn mờ dần. Logo không nền ở `assets/images/logo.svg` (Boot + Home); `icon.svg` có nền là icon của `.exe`.
- **Favorite**: Y / F hoặc nút ★ để đánh dấu / bỏ. Tile Favorite có **huy hiệu ★ ở góc trên bên trái** (vẽ bằng đa giác). Mặc định Favorite xếp theo Recent; người dùng đổi vị trí bằng:
  - **Kéo thả chuột**: kéo một tile Favorite thả lên tile Favorite khác (drag & drop có sẵn của Godot). Click chuột tính khi thả nút để không lẫn với kéo.
  - **Chế độ Move** (dùng được với tay cầm): Options → **Sort** → ←/→ đổi chỗ trong nhóm Favorite, A = lưu, B = hủy. Tile đang di chuyển có viền màu nhấn.
  - Settings → **Sort Favorites by recent play** bỏ thứ tự tự sắp.
- **GameRow**: tile 16:9 ở cuối màn hình. Tile đang chọn to hơn, viền trắng, luôn nằm ở lề trái; tile phía trước trượt ra ngoài mép trái. Cuộn mượt bằng Tween (easing out cubic).
- **Hai vùng điều khiển**:
  - **ROW (chọn tự do)**: trái/phải hoặc rê chuột để chọn card.
  - **ACTIONS (card bị khóa)**: A / Enter / click vào card đang chọn (hoặc bấm lên) để **khóa card**, nút Play được chọn sẵn. Trái/phải chọn Play / Options / ★, A = bấm nút; gợi ý A ghi đúng tên nút. Khi khóa, rê chuột hay lăn chuột **không** làm lựa chọn trôi sang card khác. Thoát khóa: B / Esc, hoặc click sang card khác (card đó được chọn luôn).
  - Ô Add a Game không khóa: A là mở hộp thoại ngay.
  - Các nút Play / Options / ★ `focus_mode = None`; Home tự vẽ vòng sáng `ActionHighlight`. Click thẳng vào nút thì bấm được ở cả hai vùng.
- **TopBar**: tên launcher, tab, đồng hồ, tên đĩa khi có đĩa trong ổ.

### 7.3 Điều khiển: chuột + bàn phím + gamepad
Mọi màn hình **trong launcher** đều dùng được cả hai loại. Code chỉ dùng **action** trong Input Map, không xử lý phím/nút thô. Lưu ý: từ Godot 4.7, `ui_accept` / `ui_cancel` có sẵn **không còn gán nút A / B** của tay cầm, nên `InputMode` tự thêm. Các action bổ sung được **đăng ký bằng code** trong `InputMode._register_actions()` (dễ đọc hơn định dạng của `project.godot`); muốn đổi phím thì sửa ở đó.

| Action | Bàn phím | Chuột | Gamepad |
|---|---|---|---|
| `ui_left/right/up/down` | Mũi tên, WASD | Lăn chuột = trái/phải | D-pad, cần trái |
| `ui_accept` | Enter, Space | Click trái | A |
| `ui_cancel` (quay lại) | Esc (không dùng Backspace: Backspace là để xóa chữ trong ô nhập) | Nút Back của chuột | B |
| `options` (menu của game) | M | Click phải | X (Square) |
| `favorite` (đánh dấu ★, ghim lên đầu) | F | — | Y (Triangle) |
| `tab_prev` / `tab_next` (Library / Settings) | Q / E | Click vào tab | LB / RB |
| `eject` | T | — | Select/View |
| `home_combo` (khi đang chơi game) | — | — | Giữ Select + Start ~0,8 giây |

- **Chuột trỏ là chọn**: rê chuột lên tile thì chọn tile đó; click tile đang chọn để khóa card, rồi click Play để chơi. Chỉ xử lý hover khi chuột **thật sự di chuyển**, để không giành lựa chọn khi đang dùng gamepad.
- **`InputMode`**: tự nhận thiết bị vừa dùng, **không cần nút chuyển chế độ**. Dùng gamepad thì ẩn con trỏ, gợi ý nút đổi ngay sang biểu tượng tay cầm (Xbox: nút tròn A/B/X/Y, LB/RB; PlayStation: ✕ ○ □ △, L1/R1, chọn theo `Input.get_joy_name()`). Dùng chuột/phím thì hiện con trỏ, gợi ý dạng keycap **Enter / Esc / M…**. Bảng biểu tượng nằm trong `InputMode` (`KEYBOARD_GLYPHS`, `XBOX_GLYPHS`, `PLAYSTATION_GLYPHS`).
- **Gợi ý nút trên màn hình** dùng 2 component: `ButtonGlyph` (tự vẽ biểu tượng của một action, ký hiệu PS vẽ bằng nét vì font không có) và `PromptBar` (hàng "[glyph] Chữ"; gợi ý cố định đặt bằng `fixed_prompts` trong `.tscn`, gợi ý đổi theo ngữ cảnh gọi `set_prompts()`). Khi cần nhắc nút trong một câu chữ thì dùng `InputMode.prompt_for(action)`.
- Menu và popup dùng **hệ thống focus có sẵn** của Godot (`grab_focus()`, focus neighbor). Riêng hàng tile ở Home tự viết logic cuộn.
- `home_combo` không phải action trong Input Map (là tổ hợp 2 nút): `GameRunner._process()` đọc thẳng `Input.is_joy_button_pressed()`.
- `input_devices/joypads/ignore_joypad_on_unfocused_application = false` (mặc định của Godot), để `home_combo` hoạt động cả khi đang chơi game (ví dụ game treo hoặc launcher không nhận ra game đã thoát). Khi `GameRunner.is_game_running == true`, launcher **bỏ qua mọi input trừ `home_combo`**.
- **Bàn phím ảo** (`components/virtual_keyboard`, đặt trong Home): đang dùng tay cầm mà bấm A trên một ô nhập chữ (LineEdit) thì bàn phím ảo hiện ra, dialog không cần viết thêm code. D-pad + A gõ, X xóa, Y dấu cách, LB Shift, Start (action `kb_done`) = xong (ghi chữ vào ô rồi phát `text_submitted`, giống bấm Enter), B = hủy. Có hàng ă â đ ê ô ơ ư và 5 phím dấu đặt dấu cho chữ cuối vừa gõ. Bấm một phím trên bàn phím thật thì bàn phím ảo đóng, gõ thẳng vào ô.
- Những chỗ chỉ dùng được chuột/phím (chấp nhận được): kéo thả file, hộp thoại chọn file của Windows, bộ cài game, UAC.

## 8. Thêm game & quản lý ảnh

### 8.1 Nguồn để trỏ tới file `.exe` (màn hình "Chọn file .exe")
1. **Gợi ý shortcut** (dùng được bằng gamepad): đọc file `.lnk` trên Desktop và Start Menu bằng PowerShell:
   ```powershell
   $s = (New-Object -ComObject WScript.Shell).CreateShortcut("<file.lnk>")
   $s.TargetPath; $s.Arguments; $s.WorkingDirectory
   ```
   Sau luồng "Cài từ đĩa": chỉ gợi ý shortcut **được tạo sau thời điểm bắt đầu chờ**.
2. **Quét thư mục** (dùng được bằng gamepad): quét `scan_folders` + các thư mục phổ biến nếu có (`C:/Games`, `C:/GOG Games`, `C:/Program Files (x86)/GOG Galaxy/Games`). Mỗi thư mục con = một game; tìm `.exe` sâu tối đa 3 cấp, lọc bỏ `unins*`, `setup*`, `vcredist*`, `dxsetup*`, `*CrashHandler*`, `*redist*`… Ưu tiên exe trùng tên thư mục, sau đó exe nặng nhất.
   - Thứ tự hiển thị trong "Find installed games": shortcut có đường dẫn "giống game" (`game`, `gog`, `epic`, tên giả lập…) → game từ quét thư mục → các shortcut còn lại. Game đã có trong thư viện bị loại.
   - Shortcut `.url` (shortcut dạng link) không được hỗ trợ: chỉ nhận shortcut trỏ tới file `.exe`.
3. **Hộp thoại chọn file của Windows**: `FileDialog` với `use_native_dialog = true`, lọc `*.exe`.
4. **Kéo thả** file `.exe` vào cửa sổ launcher: signal `get_window().files_dropped`.

Tên mặc định = tên shortcut hoặc tên thư mục chứa exe. Sửa tên bằng bàn phím trong menu của tile.

### 8.2 Ảnh của game
Mỗi game chỉ có **một ảnh bìa 1920×1080** (`art/cover.jpg`), dùng cho cả tile và ảnh nền. Thứ tự ưu tiên khi hiển thị:
1. Ảnh người dùng tự đặt trong `games/<id>/art/`.
2. Ảnh mặc định sinh ra: dải màu + tên game.

Launcher **không tải ảnh từ dịch vụ online nào** (không SteamGridDB hay dịch vụ tương tự). Ảnh do người dùng tự chuẩn bị.

Cách người dùng thêm ảnh (menu của tile → **Change Artwork**):
- **Choose an image file**: hộp thoại Windows chọn ảnh (jpg, png, webp, bmp, tga).
- **Kéo thả ảnh** vào cửa sổ khi đang chọn một game → đặt làm ảnh bìa.
- **Open artwork folder** + **Reload artwork**: tự chép `cover.jpg` vào thư mục `art/` rồi nạp lại, không cần khởi động lại launcher. Reload cũng kiểm tra kích thước.
- **Use default artwork**: xóa ảnh, quay về dải màu tự sinh.

**Ảnh bìa bắt buộc đúng 1920×1080.** Ảnh khác kích thước bị từ chối khi import / Reload (toast "Use a 1920 × 1080 image (this one is W × H)"), và bị bỏ qua khi nạp (game hiện dải màu như chưa có ảnh). Launcher không tự cắt hay phóng ảnh.

Ảnh chọn / kéo thả được `Artwork.set_cover_from_file()` xử lý trong luồng phụ: kiểm tra kích thước, ảnh có vùng trong suốt được đặt lên nền đen, rồi **luôn lưu thành `cover.jpg`** (chất lượng 90%, ghi file tạm rồi mới thay ảnh cũ). Nhờ vậy ảnh nào cũng nạp nhanh như nhau. Xong thì `Artwork` phát `cover_changed(id, message)` (Home dựng lại hàng tile, vẽ lại ảnh nền, hiện toast) hoặc `cover_failed(id, message)`.

## 9. Lộ trình phát triển

- [x] **Giai đoạn 0** — Khởi tạo repo, project Godot trống (renderer Compatibility, cửa sổ 1920×1080), `.gitignore` (bỏ `.godot/`, `export/`; **giữ** các file `*.import` vì Godot 4 cần chúng), README.
- [x] **Giai đoạn 1** — Home: ảnh nền đổi theo game, GameRow + CardRow, dữ liệu giả, điều khiển chuột/phím/gamepad (`InputMode`), âm thanh UI.
- [x] **Giai đoạn 2** — `Settings`, `Library`, `Artwork`, `GameRunner`: đọc thư viện thật, thêm game bằng file `.exe` (hộp thoại, kéo thả, gợi ý shortcut, quét thư mục), chạy game, thoát game thì về Home.
  - [x] **2a** — 4 autoload trên + dialog Add Game (hộp thoại Windows, kéo thả) + chạy game / quay về Home.
  - [x] **Menu tùy chọn của tile** (kéo lên từ GĐ 5) — Play / Rename / Remove from Library (chỉ gỡ khỏi launcher, không xóa file game).
  - [x] **2b** — Gợi ý shortcut `.lnk` + quét `scan_folders` (thêm game bằng gamepad).
- [x] **Giai đoạn 3** — `DiscWatcher` + luồng "Cài từ đĩa": chờ đĩa, mở khay, mở Explorer / setup, chờ cài, gợi ý shortcut mới.
- [x] **Giai đoạn 4** — Quản lý ảnh từ máy: Change Artwork (chọn file, mở thư mục, nạp lại, ảnh mặc định) + kéo thả ảnh, đổi ảnh không cần khởi động lại. Không dùng dịch vụ ảnh online.
- [x] **Giai đoạn 5** — Boot screen, menu cài đặt, `home_combo`, khởi động cùng Windows, export ra `.exe`.
  - [x] Boot screen (`scenes/boot`): logo + âm thanh trên nền sóng chuyển động (shader tự viết `assets/shaders/waves.gdshader`, tham số `wave_y` = độ cao sóng; không mô phỏng nền sóng của console có bản quyền), nạp sẵn Home trong luồng phụ, A / Enter / click để bỏ qua.
  - [x] Tab Settings đầy đủ: Display, Start with Windows, Exit.
  - [x] `home_combo` + `GameOverlay` (Resume Game / Close Game).
  - [x] Khởi động cùng Windows (`AutoStart`).
  - [x] Export ra `.exe`: preset `Windows Desktop` (`launcher/export_presets.cfg`) xuất một file duy nhất `export/RetroDisc.exe` (đã nhúng dữ liệu, có icon, tên sản phẩm và phiên bản lấy từ `config/version`). Cần export template 4.7.2 (chỉ Windows x86_64).

Làm **lần lượt từng giai đoạn**. Cuối mỗi giai đoạn, cập nhật checkbox ở trên.

## 10. Quy ước code

- **GDScript**: `snake_case` cho biến/hàm/file, `PascalCase` cho `class_name` và tên node. Có static typing. Mỗi script một trách nhiệm. Tên signal ở thì quá khứ (`disc_inserted`, `game_exited`).
- Thao tác chậm (gọi PowerShell, quét thư mục, nạp ảnh, poll ổ đĩa) **chạy trong `Thread` / `WorkerThreadPool`**, cập nhật UI qua `call_deferred` hoặc signal.
- Mọi lỗi I/O và lỗi chạy game phải được bắt và hiện thông báo thân thiện. Không để launcher crash.
- Đường dẫn dùng `/`. Không hard-code ký tự ổ.
- Chạy `gdformat` + `gdlint` trước khi commit.
- Commit nhỏ. Quy tắc commit, nhánh và phiên bản: xem mục 13.

## 11. Giới hạn & lưu ý pháp lý

- **Không commit** ROM, ISO, BIOS, file game, ảnh bìa game hay asset có bản quyền vào repo.
- Dự án dành cho việc dùng cá nhân với game người dùng sở hữu hợp pháp.
- Không bypass DRM hay chống copy.

## 12. Lệnh thường dùng

```powershell
# Mở project Godot trong editor
godot --editor --path launcher

# Chạy launcher không qua editor
godot --path launcher

# Xuất ra export/RetroDisc.exe (cần cài export template: Editor → Manage Export Templates)
godot --headless --path launcher --export-release "Windows Desktop" ../export/RetroDisc.exe

# Format + lint GDScript
gdformat launcher/scripts launcher/scenes
gdlint launcher/scripts launcher/scenes
```
(Giả định `godot` đã có trong PATH. Nếu chưa, dùng đường dẫn đầy đủ tới file `Godot_v4.7.x-stable_win64.exe`.)

## 13. Git: commit, nhánh, phiên bản — BẮT BUỘC

### 13.1 Commit message
- Viết bằng **tiếng Anh**, gồm **đúng một câu**.
- Ghi **chính xác thay đổi của từng file** trong commit, không ghi chung chung kiểu "Updated files" hay "Fixed bugs".
- **Không dùng dấu câu để nối ý**: không phẩy, không chấm, không chấm phẩy, không gạch ngang, không hai chấm. Chỉ nối bằng từ: `and`, `with`, `or`, `to`, `for`, `in`… Dấu chấm và `/` **nằm trong tên file hay đường dẫn** (ví dụ `home.gd`, `launcher/project.godot`) thì được giữ vì là một phần của tên.
- **Viết hoa từ đầu tiên**, câu **bắt đầu bằng một động từ chia ở thì quá khứ** đúng với thay đổi chính: `Added`, `Changed`, `Removed`, `Fixed`, `Renamed`, `Moved`, `Reformatted`, `Rebuilt`… Không phải lúc nào cũng là `Added`: sửa lỗi thì `Fixed`, chỉ định dạng lại thì `Reformatted`… Các vế sau trong câu cũng dùng động từ quá khứ phù hợp với từng file.
- Ví dụ đúng:
  `Added the Library autoload in library.gd with load and save of library.json and registered it as an autoload in project.godot`
- Ví dụ sai: `Update library, fix bugs.` (chung chung, sai thì, có dấu phẩy và dấu chấm)
- Commit message **chỉ gồm câu mô tả đó**: không thêm dòng ghi công (`Co-Authored-By`…), không thêm thân message hay trailer nào khác.

### 13.2 Phiên bản `X.Y.Z`
- **X** +1 khi **kiến trúc lớn thay đổi** (khi đó Y và Z về 0).
- **Y** +1 khi **thêm hoặc thay đổi một tính năng** (khi đó Z về 0).
- **Z** +1 khi **thay đổi nhỏ hoặc sửa lỗi**.
- Bắt đầu từ **1.0.0**.
- Số phiên bản lưu ở `config/version` trong `launcher/project.godot` và gắn **git tag** `vX.Y.Z` lên commit tương ứng.
- **Chỉ commit khi chủ dự án ra lệnh.** Khi được yêu cầu commit: tư vấn nên nâng phiên bản thế nào (giữ nguyên, tăng X, Y hay Z, kèm lý do) và đưa commit message đề xuất, rồi làm theo quyết định của chủ dự án.

### 13.3 Nhánh
- **Không code trực tiếp trên `main`.**
- Mọi việc làm trên nhánh **`branch_1x`**, kể cả khi X tăng.
- **Chỉ đổi hoặc tạo nhánh khác khi chủ dự án yêu cầu.** Merge vào `main` cũng chỉ khi được yêu cầu.
