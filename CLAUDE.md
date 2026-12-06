# CLAUDE.md — RetroDisc Console

> Tên dự án tạm thời, có thể đổi sau.

## 1. Dự án là gì

Một **launcher game kiểu console** chạy trên PC Windows. Mục tiêu là cảm giác dùng console:

- Bật máy là vào thẳng launcher toàn màn hình.
- Giao diện Home kiểu console hiện đại: **ảnh nền lớn đổi theo game đang chọn**, **hàng tile game** ngang, **hàng thẻ lớn** bên dưới (xem mục 7).
- Điều khiển được bằng **chuột + bàn phím** và **gamepad** (xem mục 7.3).

**Launcher chỉ QUẢN LÝ và CHẠY game, KHÔNG tự cài game.**

- Mỗi game trong thư viện là một entry trỏ tới **file `.exe`** (hoặc URI như `steam://`). Bấm tile thì chạy file đó.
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
| Icon cho `.exe` khi export | **rcedit** | Cấu hình trong Editor Settings → Export → Windows |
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
   │  ├─ game_options/          # Menu tùy chọn của tile: Play / Rename / Remove from Library
   │  ├─ settings/              # Menu cài đặt
   │  └─ components/            # GameTile, Card, ButtonPrompt, Toast...
   ├─ scripts/
   │  ├─ autoload/              # Singleton toàn cục (xem mục 5)
   │  └─ json_file.gd           # Đọc/ghi JSON an toàn (ghi file tạm rồi đổi tên)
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
| `Sfx` | Phát âm thanh UI (di chuyển, chọn, quay lại, đĩa vào, thêm game xong) |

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
                └─ "Install from Disc"                                  │
                     ▼                                                  │
                "Please insert a disc"  [Open Tray] [Cancel]            │
                     ▼ disc_inserted                                    │
                "Disc detected: <label>"  [Open Disc] [Run Setup*] [Cancel]
                     ▼                                                  │
                Launcher thu nhỏ, mở Explorer / setup.exe               │
                "Waiting for installation…"  [Done Installing] [Cancel] │
                     ▼                                                  ▼
                Gợi ý shortcut mới ─────────────▶ Xác nhận tên + ảnh ──▶ Library.add() ──▶ Home (tile mới)
```
\* "Run Setup" chỉ hiện khi trên đĩa có `setup.exe` hoặc `autorun.inf`.

Nếu đưa đĩa vào khi đang ở Home thì chỉ hiện toast "Disc detected: <label>" kèm lựa chọn mở luồng "Install from Disc".

### 5.3 Phát hiện đĩa

- Godot không biết ổ nào là ổ đĩa quang. Lúc khởi động, `DiscWatcher` hỏi Windows **một lần**:
  ```powershell
  Get-CimInstance Win32_CDROMDrive | Select-Object -ExpandProperty Drive
  ```
  Sau đó chỉ poll các ổ đó. Có thể ghi đè bằng `settings.json` (`disc_drives`).
- Có đĩa khi `DirAccess.dir_exists_absolute("E:/")` trả về `true`. Tên đĩa (volume label):
  ```powershell
  (Get-Volume -DriveLetter E).FileSystemLabel
  ```
- Poll **không được chặn UI**. Đọc ổ quang lúc đang quay đĩa có thể chậm, nên chạy kiểm tra trong `Thread` / `WorkerThreadPool`.
- Để test không cần đĩa thật: chuột phải một file `.iso` → Mount. Windows gán cho nó một ký tự ổ như ổ đĩa quang.

### 5.4 Mở khay đĩa (Eject)
Godot không có API sẵn. Gọi PowerShell qua `OS.execute`:
```powershell
(New-Object -ComObject Shell.Application).Namespace(17).ParseName("E:").InvokeVerb("Eject")
```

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
- **`kind: "uri"`** (ví dụ `steam://rungameid/<id>`): `OS.shell_open(uri)`. **Không theo dõi được tiến trình**, quay về bằng tổ hợp nút Home hoặc khi cửa sổ launcher được focus lại.
- Khi game chạy: launcher **thu nhỏ cửa sổ**, dừng animation, tắt nhạc nền, bật `low_processor_mode`. Khi game thoát: khôi phục cửa sổ, đưa lên trước.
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
      └─ art/              # CHỈ chứa ảnh/metadata, KHÔNG chứa dữ liệu game
         ├─ cover.png      # tile, 600×600 (vuông)
         ├─ hero.jpg       # nền toàn màn hình, 1920×1080
         ├─ logo.png       # tùy chọn, nền trong suốt, đặt đè lên hero
         └─ card.jpg       # tùy chọn, thẻ ngang 1280×720
```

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
      "play_count": 0
    }
  ]
}
```
- `launch.kind`: `"exe" | "uri"`. Với `uri` thì `target` là URI (ví dụ `"steam://rungameid/1145360"`).
- `target` là **đường dẫn tuyệt đối**, dùng `/`.
- `working_dir` để trống = thư mục chứa `target`.
- `wait_process`: tên exe thật cần theo dõi, để trống nếu không cần.
- `id`: tạo từ tên game (slug), thêm hậu tố `-2`, `-3` nếu trùng.
- **"Remove from Library" chỉ gỡ game khỏi launcher:** xóa entry + thư mục `games/<id>/` của launcher (chỉ chứa ảnh), **tuyệt đối không đụng tới file game trên ổ**. Launcher không có chức năng xóa / gỡ cài đặt game.

### 6.3 `settings.json`
```json
{
  "format_version": 1,
  "library_path": "",
  "disc_drives": [],
  "scan_folders": ["C:/Games"],
  "steamgriddb_api_key_env": "STEAMGRIDDB_API_KEY",
  "audio": { "music": 0.6, "sfx": 0.8 }
}
```
- `library_path` rỗng = `user://library`.
- `disc_drives` rỗng = tự phát hiện ổ đĩa quang (mục 5.3).
- API key SteamGridDB đọc từ **biến môi trường**, không lưu trong file, không commit.

## 7. Giao diện (UI/UX)

### 7.1 Chung
- **Ngôn ngữ giao diện: tiếng Anh.** Mọi chữ hiển thị cho người dùng (nút, tiêu đề, thông báo, toast, gợi ý nút) viết bằng tiếng Anh. Chú thích trong code và giao tiếp với chủ dự án vẫn bằng tiếng Việt (mục 2).
- **Toàn màn hình**, 1920×1080 làm chuẩn, `stretch mode = canvas_items`, `aspect = expand`.
- Âm thanh cho mọi thao tác: di chuyển, chọn, quay lại, đĩa vào, thêm game xong.
- Phong cách lấy cảm hứng từ home screen console hiện đại, nhưng **không dùng logo, icon, màu đặc trưng, font hay âm thanh có bản quyền của Microsoft / Sony / Nintendo**. Tự chọn màu nhấn riêng.

### 7.2 Home
```
┌──────────────────────────────────────────────────────────────┐
│ Tên máy / người chơi   [Thư viện][Tìm][Cài đặt]   💿  13:45  │  ← TopBar
│                                                              │
│      ẢNH NỀN LỚN (hero) của game đang chọn + logo (nếu có)   │  ← HeroBackground
│      lớp tối dần ở nửa dưới                                  │
│                                                              │
│ ┌────┐ ╔════════╗ ┌────┐┌────┐┌────┐┌────┐┌────┐┌────┐       │
│ │Thư │ ║ ĐANG   ║ │    ││    ││    ││    ││    ││    │       │  ← GameRow
│ │viện│ ║ CHỌN   ║ └────┘└────┘└────┘└────┘└────┘└────┘       │
│ └────┘ ╚════════╝                                            │
│ ┌──────────┐┌──────────┐┌──────────┐┌──────────┐             │  ← CardRow
│ │Chơi gần  ││   ...    ││   ...    ││  [ + ]   │             │
│ │đây       ││          ││          ││Thêm game │             │
│ └──────────┘└──────────┘└──────────┘└──────────┘             │
└──────────────────────────────────────────────────────────────┘
```
- **HeroBackground**: 2 `TextureRect` chồng nhau, crossfade bằng Tween khi đổi game. Thiếu `hero.jpg` thì dùng `cover.png` làm mờ.
- **GameRow**: game sắp theo `last_played` mới nhất. Tile đang chọn phóng to ~1,6×, viền sáng, tên game đè lên ảnh. Cuộn mượt bằng Tween (easing out cubic).
- **CardRow**: các thẻ lớn 16:9, có card **[ + ] Thêm game**.
- Lên/xuống chuyển giữa 2 hàng.
- **TopBar**: đồng hồ, biểu tượng đĩa khi có đĩa trong ổ.

### 7.3 Điều khiển: chuột + bàn phím + gamepad
Mọi màn hình **trong launcher** đều dùng được cả hai loại. Code chỉ dùng **action** trong Input Map, không xử lý phím/nút thô. Các action bổ sung được **đăng ký bằng code** trong `InputMode._register_actions()` (dễ đọc hơn định dạng của `project.godot`); muốn đổi phím thì sửa ở đó.

| Action | Bàn phím | Chuột | Gamepad |
|---|---|---|---|
| `ui_left/right/up/down` | Mũi tên, WASD | Lăn chuột = trái/phải | D-pad, cần trái |
| `ui_accept` | Enter, Space | Click trái | A |
| `ui_cancel` (quay lại) | Esc, Backspace | Nút Back của chuột | B |
| `options` (menu của tile) | M | Click phải | Y hoặc Start |
| `eject` | E | — | Select/View |
| `home_combo` | — | — | Giữ Select + Start |

- **Chuột trỏ là chọn**: rê chuột lên tile thì chọn tile đó, click để mở. Chỉ xử lý hover khi chuột **thật sự di chuyển**, để không giành lựa chọn khi đang dùng gamepad.
- **`InputMode`**: dùng gamepad thì ẩn con trỏ, gợi ý nút dạng **Ⓐ Select Ⓑ Back** (kiểu Xbox hay PlayStation tùy `Input.get_joy_name()`); dùng chuột/phím thì hiện con trỏ, gợi ý **Enter Select / Esc Back**.
- Menu và popup dùng **hệ thống focus có sẵn** của Godot (`grab_focus()`, focus neighbor). Riêng hàng tile ở Home tự viết logic cuộn.
- `input_devices/joypads/ignore_joypad_on_unfocused_application = false`, để `home_combo` hoạt động khi đang chơi game `uri`. Khi `GameRunner.is_game_running == true`, launcher **bỏ qua mọi input trừ `home_combo`**.
- Những chỗ chỉ dùng được chuột/phím (chấp nhận được): kéo thả file, hộp thoại chọn file của Windows, gõ tên game, bộ cài game, UAC.

## 8. Thêm game & quản lý ảnh

### 8.1 Nguồn để trỏ tới file `.exe` (màn hình "Chọn file .exe")
1. **Gợi ý shortcut** (dùng được bằng gamepad): đọc file `.lnk` trên Desktop và Start Menu bằng PowerShell:
   ```powershell
   $s = (New-Object -ComObject WScript.Shell).CreateShortcut("<file.lnk>")
   $s.TargetPath; $s.Arguments; $s.WorkingDirectory
   ```
   Sau luồng "Cài từ đĩa": chỉ gợi ý shortcut **được tạo sau thời điểm bắt đầu chờ**.
2. **Quét thư mục** (dùng được bằng gamepad): quét `scan_folders` + các thư mục phổ biến nếu có (`C:/Games`, `C:/GOG Games`, `C:/Program Files (x86)/GOG Galaxy/Games`). Mỗi thư mục con = một game; tìm `.exe` sâu tối đa 3 cấp, lọc bỏ `unins*`, `setup*`, `vcredist*`, `dxsetup*`, `*CrashHandler*`, `*redist*`… Ưu tiên exe trùng tên thư mục, sau đó exe nặng nhất.
   - Thứ tự hiển thị trong "Find installed games": shortcut có đường dẫn "giống game" (`game`, `steam`, `epic`, `gog`, tên giả lập…) → game từ quét thư mục → các shortcut còn lại. Game đã có trong thư viện bị loại.
   - Shortcut `.url` (ví dụ game Steam tạo trên Desktop) chưa được hỗ trợ.
3. **Hộp thoại chọn file của Windows**: `FileDialog` với `use_native_dialog = true`, lọc `*.exe`.
4. **Kéo thả** file `.exe` vào cửa sổ launcher: signal `get_window().files_dropped`.

Tên mặc định = tên shortcut hoặc tên thư mục chứa exe. Sửa tên bằng bàn phím trong menu của tile.

### 8.2 Ảnh của game
Thứ tự ưu tiên khi hiển thị:
1. Ảnh người dùng tự đặt trong `games/<id>/art/`.
2. Ảnh tải từ **SteamGridDB** (grid → `cover`, hero → `hero`, logo → `logo`).
3. Ảnh mặc định sinh ra: nền màu + tên game.

Cách người dùng thêm ảnh:
- Chép file vào `art/` với đúng tên ở mục 6.1, rồi chọn "Refresh".
- Kéo thả ảnh vào cửa sổ khi đang chọn một game → chọn ô (bìa / nền / logo / thẻ).
- Menu của tile → "Change Artwork" → lưới ảnh SteamGridDB, chọn bằng gamepad.

Ảnh ngoài project nạp lúc chạy bằng `Image.load_from_file()` + `ImageTexture.create_from_image()`. Khi import, thu nhỏ ảnh quá lớn (nền tối đa 1920×1080, bìa tối đa 600×600) để cuộn không giật.

## 9. Lộ trình phát triển

- [x] **Giai đoạn 0** — Khởi tạo repo, project Godot trống (renderer Compatibility, cửa sổ 1920×1080), `.gitignore` (bỏ `.godot/`, `export/`; **giữ** các file `*.import` vì Godot 4 cần chúng), README.
- [x] **Giai đoạn 1** — Home: ảnh nền đổi theo game, GameRow + CardRow, dữ liệu giả, điều khiển chuột/phím/gamepad (`InputMode`), âm thanh UI.
- [x] **Giai đoạn 2** — `Settings`, `Library`, `Artwork`, `GameRunner`: đọc thư viện thật, thêm game bằng file `.exe` (hộp thoại, kéo thả, gợi ý shortcut, quét thư mục), chạy game, thoát game thì về Home.
  - [x] **2a** — 4 autoload trên + dialog Add Game (hộp thoại Windows, kéo thả) + chạy game / quay về Home.
  - [x] **Menu tùy chọn của tile** (kéo lên từ GĐ 5) — Play / Rename / Remove from Library (chỉ gỡ khỏi launcher, không xóa file game).
  - [x] **2b** — Gợi ý shortcut `.lnk` + quét `scan_folders` (thêm game bằng gamepad).
- [ ] **Giai đoạn 3** — `DiscWatcher` + luồng "Cài từ đĩa": chờ đĩa, mở khay, mở Explorer / setup, chờ cài, gợi ý shortcut mới.
- [ ] **Giai đoạn 4** — Quản lý ảnh: kéo thả ảnh, SteamGridDB, ảnh mặc định.
- [ ] **Giai đoạn 5** — Boot screen, menu cài đặt, `home_combo`, khởi động cùng Windows, export ra `.exe`.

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
- **Viết hoa từ đầu tiên**, động từ chia ở **thì quá khứ**: `Added`, `Changed`, `Removed`, `Fixed`, `Renamed`, `Moved`…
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
