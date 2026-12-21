<p align="center">
  🌐 <a href="README.md">English</a> | <strong>Tiếng Việt</strong>
</p>

# Antigravity Switcher

Ứng dụng **macOS Menu Bar** native (Objective-C / Cocoa / `WKWebView`) giúp quản lý nhiều tài khoản **Google Antigravity**, theo dõi quota, tự động chuyển đổi tài khoản theo độ ưu tiên, đồng bộ qua **LAN / Cloudflare Tunnel**, và **đồng bộ Custom Skills 2 chiều** có đánh phiên bản (version) + giao diện **Compare/Diff** trực quan.

> **Bảo mật 100% cục bộ:** Mọi token được lưu trong **macOS Keychain**. Ứng dụng chỉ giao tiếp trực tiếp với API chính thức của Google và máy ngang hàng (LAN / Tunnel) mà bạn chủ động bật kèm mã **PIN 6 chữ số**.

> [!WARNING]
> **Cảnh báo — Không phải API chính chủ & Rủi ro chính sách**
>
> - Đây là **công cụ bên thứ ba không chính thức**, **không** thuộc về và **không** được Google chứng thực hay hỗ trợ.
> - Các thao tác chuyển tài khoản, đọc/ghi session và kiểm tra quota dựa trên **kho lưu trữ session cục bộ và các endpoint nội bộ (không phải API công khai chính thức)**.
> - Việc sử dụng công cụ này (chuyển đổi nhiều tài khoản, tự động kiểm tra quota, đồng bộ session qua nhiều máy) **có thể vi phạm chính sách hoặc Điều khoản dịch vụ (ToS) của Google / Antigravity**, dẫn đến nguy cơ bị thu hồi phiên, giới hạn tốc độ hoặc hạn chế/khóa tài khoản.
> - Hãy **cân nhắc cẩn thận trước khi dùng và tự chịu hoàn toàn trách nhiệm**. Tác giả không chịu trách nhiệm đối với bất kỳ vấn đề tài khoản hay mất mát dữ liệu nào phát sinh.

---

## Tính năng chính

- **Đa ngôn ngữ (Tiếng Việt / English)**
  - Chuyển đổi nhanh 1-click bằng nút **`VI / EN`** trên thanh tiêu đề hoặc trong **Cài đặt (`⚙`)**.
- **Quản lý & chuyển đổi nhiều tài khoản Antigravity (hỗ trợ Antigravity 2.42+)**
  - Tự động đọc phiên đăng nhập hiện tại từ Keychain / `~/.gemini/jetski-standalone-oauth-token-unified`.
  - Chuyển đổi an toàn (chờ `language_server` thoát hẳn, ghi cả store `unified` & `legacy`, tự tạo marker `~/.gemini/antigravity-unified-session`, tránh lỗi logout & popup onboarding).
  - Tự động lưu phiên mới ngay khi bạn đăng nhập tài khoản mới trên Antigravity.
- **Theo dõi Quota & Smart / Auto Switch**
  - Hiển thị phần trăm quota còn lại theo model & thời gian reset.
  - Cấu hình thứ tự ưu tiên **Tier** (`ultra` → `pro_paid` → `pro_trial` → `free`), **Model** (`neon` → `hydrogen`), chế độ **Low / Medium / High** và độ ưu tiên từng tài khoản (`1`–`5`, hữu ích cho nhóm Family).
  - Nút bật/tắt `⚡ Auto: BẬT/TẮT` ngay ngoài thanh công cụ; tự chuyển khi quota xuống dưới ngưỡng (mặc định `10%`).
- **Đồng bộ LAN & Cloudflare Tunnel**
  - Chia sẻ tài khoản + cấu hình ưu tiên giữa 2 máy Mac qua cùng mạng Wi-Fi/LAN hoặc ngoài mạng qua **Cloudflare Tunnel (TryCloudflare miễn phí)**.
- **Tự động cập nhật từ GitHub Releases**
  - Mọi máy Mac đều có thể cập nhật trực tiếp trong **Cài đặt (`⚙`) → `⬇ Cập nhật từ GitHub`** mà không cần máy 1 đang mở.
  - Đóng gói bản phát hành bằng `make release` rồi upload `AntigravitySwitcher.zip` lên GitHub Releases.
- **Đồng bộ Custom Skills 2 chiều (có Version & Compare/Diff)**
  - Quét toàn bộ skill tự định nghĩa trong `~/.gemini/config/skills/<skill-name>/` (hỗ trợ cả `SKILL.md` và các file text đi kèm trong thư mục skill).
  - Tự động băm nội dung (`SHA-256`) và tăng số phiên bản (`v1`, `v2`, `v3`, ...) mỗi khi nội dung thay đổi.
  - Khi bấm **Đồng bộ Skills**:
    - Skill chỉ có ở 1 máy hoặc chỉ 1 bên thay đổi kể từ lần sync trước → **tự động merge 2 chiều**.
    - Skill giống hệt nhau → **tự động đồng bộ version**.
    - Skill khác nhau trên cả 2 máy (ví dụ cùng có `/seo` nhưng nội dung khác nhau) → mở màn hình **So sánh & Đồng bộ Skills (Compare/Diff)** với chế độ **2 cột (Split)** hoặc **1 cột (Unified)**, highlight rõ từng dòng thêm/xóa/sửa và **highlight chi tiết từng từ/đoạn text khác nhau** trên mỗi dòng.
    - Cho phép chọn từng skill: **Giữ máy này (`Local → Peer`)**, **Dùng máy kia (`Remote → Local`)**, hoặc **Bỏ qua**.

---

## Cài đặt trên macOS

### Yêu cầu
- macOS 12 Monterey trở lên
- **Xcode Command Line Tools**:
  ```bash
  xcode-select --install
  ```
- Đã cài đặt `/Applications/Antigravity.app`
- *(Tùy chọn)* `cloudflared` nếu muốn sync khác mạng LAN:
  ```bash
  brew install cloudflared
  ```

### Cách 1: Build & cài đặt từ mã nguồn (khuyên dùng)

```bash
git clone https://github.com/toda93/antigravity-switcher.git
cd antigravity-switcher
make install
```

Các lệnh hỗ trợ trong `Makefile`:
| Lệnh | Mô tả |
| :--- | :--- |
| `make build` | Biên dịch tạo `AntigravitySwitcher.app` trong thư mục hiện tại |
| `make install` | Build, copy vào `/Applications/`, cài **LaunchAgent** tự khởi động cùng macOS và mở app |
| `make update` | Build lại và cập nhật nóng `/Applications/AntigravitySwitcher.app` |
| `make dev` | Chạy chế độ Dev (symlink thư mục `web/` để sửa UI không cần build lại) |
| `make autostart-remove` | Tắt tự khởi động cùng macOS |
| `make clean` | Xóa file build tạm |

### Cách 2: Cài từ bản build sẵn (`.zip` / `.app`)

1. Tải file `AntigravitySwitcher.zip` và giải nén.
2. Kéo `AntigravitySwitcher.app` vào thư mục `/Applications/`.
3. Vì app dùng chữ ký ad-hoc (chưa notarize Apple Developer), nếu macOS báo cảnh báo *"Apple could not verify AntigravitySwitcher"*, chạy lệnh sau trong Terminal:
   ```bash
   xattr -cr /Applications/AntigravitySwitcher.app
   open /Applications/AntigravitySwitcher.app
   ```

---

## Hướng dẫn cho Windows

> **Lưu ý:** Kho mã nguồn này là ứng dụng **macOS native** (viết bằng `Objective-C`, `Cocoa`, `WKWebView`, dùng `macOS Keychain`), nên **không chạy trực tiếp trên Windows**.

Nếu bạn dùng **Windows**:
1. **Chuyển đổi tài khoản Antigravity trên Windows:**
   - Sử dụng bản cross-platform [antigravity-switcher](https://github.com/suutamebooktruyentranh2025-hub/antigravity-switcher) (hoặc phiên bản Electron/Tauri tương thích Windows) để quản lý tài khoản trên Windows.
2. **Đường dẫn Custom Skills trên Windows:**
   - Antigravity trên Windows lưu custom skills tại:
     ```text
     %USERPROFILE%\.gemini\config\skills\<skill-name>\SKILL.md
     ```
     *(tương đương `~/.gemini/config/skills/<skill-name>/SKILL.md` trên macOS)*
3. **Đồng bộ Custom Skills giữa macOS và Windows:**
   - Bạn có thể đưa thư mục `~/.gemini/config/skills` (macOS) / `%USERPROFILE%\.gemini\config\skills` (Windows) lên một **Git repository riêng** (hoặc Google Drive / Syncthing) để pull/push thủ công.
   - Hoặc quản lý trực tiếp cấu trúc thư mục giống nhau (`skills/<skill-name>/SKILL.md`) để đảm bảo Antigravity tự động nhận diện trên cả hai hệ điều hành.

---

## Hướng dẫn sử dụng

### 1. Lưu & chuyển đổi tài khoản
1. Mở **Antigravity.app** và đăng nhập tài khoản Google thứ nhất.
2. Click icon **AG** trên macOS Menu Bar → bấm **`+ Lấy phiên hiện tại`**.
3. Đăng nhập tài khoản thứ 2 trên Antigravity → app sẽ tự động lưu lại (hoặc bấm **`+ Lấy phiên hiện tại`**).
4. Bấm **`Chuyển sang`** trên bất kỳ thẻ tài khoản nào để đổi nhanh, hoặc click chuột phải icon **AG** để dùng **Quick Switch**.

### 2. Cấu hình ưu tiên & Auto Switch
1. Bấm icon **`⚙` (Cài đặt)**.
2. Điều chỉnh:
   - **Thứ tự ưu tiên Tài khoản:** `ultra, pro_paid, pro_trial, free`
   - **Thứ tự ưu tiên Model:** `neon, hydrogen`
   - **Chế độ Model:** `low` / `medium` / `high`
   - **Ngưỡng % còn lại để tự switch:** mặc định `10%`
3. Bấm **`Sửa`** trên từng tài khoản để đặt **Nhãn**, **Độ ưu tiên (1–5)** hoặc ghi đè **Loại gói (Pro Paid / Pro Trial)**.
4. Dùng nút **`⚡ Auto: BẬT/TẮT`** ngay thanh công cụ để bật/tắt tự động switch.

### 3. Đồng bộ giữa 2 máy (LAN Sync & Cloudflare Tunnel)
**Trên Máy 1 (máy nguồn):**
1. Bấm icon **`⇄`** → tick **`Bật chia sẻ qua mạng LAN`**.
2. *(Nếu khác mạng Wi-Fi)* Tick **`Mở Cloudflare Tunnel (Sync ngoài LAN)`** để tạo link `https://*.trycloudflare.com`.
3. Copy **IP / URL** và **Mã PIN 6 số**.

**Trên Máy 2 (máy nhận):**
1. Bấm icon **`⇄`** → nhập **IP / URL** và **Mã PIN** của Máy 1.
2. Chọn thao tác:
   - **`Đồng bộ Acc`**: Đồng bộ toàn bộ tài khoản & cấu hình ưu tiên từ Máy 1 (mirror đầy đủ).
   - **`⬇ Cập nhật App`**: Tải bản build mới nhất từ Máy 1, cài vào `/Applications/` và tự khởi động lại.
   - **`🧩 Đồng bộ Skills`**: So sánh & đồng bộ custom skills **2 chiều**.

### 4. Đồng bộ Custom Skills 2 chiều & Compare/Diff
Cấu trúc một skill chuẩn trong Antigravity:
```text
~/.gemini/config/skills/
└── seo/
    ├── SKILL.md
    └── references/
        └── checklist.md
```
Khi bấm **`🧩 Đồng bộ Skills`**:
- Nếu **không có xung đột**, ứng dụng tự động nhận skill mới từ máy kia và gửi skill mới từ máy này sang.
- Nếu **có skill khác nhau trên cả 2 máy** (ví dụ `/seo` có `v2` trên Máy 1 và `v3` trên Máy 2):
  1. Cửa sổ **So sánh & Đồng bộ Skills** sẽ mở ra (bạn có thể bấm **`⤢`** để mở rộng toàn cửa sổ).
  2. Chọn từng skill bị xung đột trên thanh tab, và chọn file cần xem trong dropdown (mặc định mở `SKILL.md`).
  3. Chuyển đổi giữa chế độ **`2 cột`** (side-by-side) và **`1 cột`** (unified).
  4. Dòng thêm (xanh lá), dòng xóa (đỏ) và **đoạn text khác nhau trong dòng** sẽ được highlight rõ ràng.
  5. Chọn **`← Giữ máy này`**, **`→ Dùng máy kia`**, hoặc **`Bỏ qua`** cho từng skill.
  6. Bấm **`Áp dụng & Đồng bộ`** để cập nhật 2 chiều và tự động nâng version chung lên `max(vLocal, vRemote) + 1`.

---

## Xử lý sự cố thường gặp

| Vấn đề | Cách khắc phục |
| :--- | :--- |
| **"Apple could not verify AntigravitySwitcher"** | Chạy `xattr -cr /Applications/AntigravitySwitcher.app` trong Terminal rồi mở lại app. |
| **Máy 2 báo 404 khi bấm Đồng bộ Skills** | Máy 1 (hoặc Máy 2) đang chạy bản cũ. Bấm **`⇄ → ⬇ Cập nhật App`** trên Máy 2 để đồng bộ phiên bản mới nhất. |
| **Popup mở ra bị trắng / đen** | Click chuột phải vào icon **AG** trên Menu Bar → chọn **`Reload UI`**. |
| **Không tạo được link Cloudflare Tunnel** | Kiểm tra đã cài `cloudflared` (`brew install cloudflared`), hoặc để trống Token/Domain trong **Cài đặt** để dùng TryCloudflare miễn phí. |
| **Tài khoản hiển thị quota 100% không đổi** | Một số gói **Google Workspace Teams Standard** dùng quota dùng chung và API Google không trả về countdown 5h/tuần nên luôn hiển thị `100%`. |

---

## Bảo mật & Quyền riêng tư

- Không gửi token, email hay custom skill lên bất kỳ máy chủ bên thứ ba nào.
- Token OAuth & Sync PIN được lưu an toàn trong **macOS Keychain** (`com.tongdang.AntigravitySwitcher`).
- Metadata version của skill được lưu cục bộ tại `~/Library/Application Support/AntigravitySwitcher/skills_meta.json`.
- HTTP server LAN Sync chỉ hoạt động khi bạn chủ động bật và yêu cầu header `X-Sync-Pin` hợp lệ cho mọi endpoint (`/api/sync`, `/api/app-bundle`, `/api/skills`, `/api/skills/apply`).

---

## License

MIT License — Sử dụng tự do cho mục đích cá nhân & nội bộ.
