<p align="center">
  🌐 <a href="README.md">English</a> | <strong>Tiếng Việt</strong>
</p>

# AI Account Switcher (Antigravity & ChatGPT)

Ứng dụng **macOS Menu Bar** native (Objective-C / Cocoa / `WKWebView`) giúp quản lý nhiều tài khoản **Google Antigravity** và **ChatGPT (Codex Desktop)**, theo dõi quota trực tiếp, tự động chuyển tài khoản theo độ ưu tiên, đồng bộ tài khoản & custom skills **2 chiều** qua **LAN / Cloudflare Tunnel**, và tự động thông báo cập nhật từ **GitHub Releases**.

> **Bảo mật 100% cục bộ:** Mọi token OAuth, bản sao phiên ChatGPT và mã PIN đồng bộ đều được lưu trong **macOS Keychain**. Ứng dụng chỉ giao tiếp trực tiếp với API chính thức, `language_server` cục bộ trên máy và máy ngang hàng (LAN / Tunnel) mà bạn chủ động bật kèm mã **PIN 6 chữ số**.

> [!WARNING]
> **Cảnh báo — Không phải API chính chủ & Rủi ro chính sách**
>
> - Đây là **công cụ bên thứ ba không chính thức**, **không** thuộc về và **không** được Google hay OpenAI chứng thực hay hỗ trợ.
> - Các thao tác chuyển tài khoản, đọc/ghi session và kiểm tra quota dựa trên **kho lưu trữ session cục bộ và các endpoint nội bộ (không phải API công khai chính thức)**.
> - Việc sử dụng công cụ này (chuyển đổi nhiều tài khoản, tự động kiểm tra quota, đồng bộ session qua nhiều máy) **có thể vi phạm chính sách hoặc Điều khoản dịch vụ (ToS) của Google / Antigravity hoặc OpenAI / ChatGPT**, dẫn đến nguy cơ bị thu hồi phiên, giới hạn tốc độ hoặc hạn chế/khóa tài khoản.
> - Hãy **cân nhắc cẩn thận trước khi dùng và tự chịu hoàn toàn trách nhiệm**. Tác giả không chịu trách nhiệm đối với bất kỳ vấn đề tài khoản hay mất mát dữ liệu nào phát sinh.

---

## Tính năng chính

- **Giao diện hợp nhất 4 tab (`Antigravity` | `AG Skills` | `ChatGPT` | `GPT Skills`)**
  - Quản lý cả **Google Antigravity** và **ChatGPT (`/Applications/ChatGPT.app`)** ngay trên 1 popover Menu Bar nhỏ gọn hoặc cửa sổ rời.
- **Đa ngôn ngữ (Tiếng Việt / English)**
  - Chuyển đổi nhanh 1-click bằng nút **`VI / EN`** trên thanh tiêu đề hoặc trong **Cài đặt (`⚙`)**.
  - Toàn bộ giao diện, thông báo lỗi, tooltip và banner cập nhật đều song ngữ.
- **Chuyển đổi tài khoản & đọc Quota live cho Antigravity (hỗ trợ 2.42+ / 2.43+)**
  - Đọc phiên đăng nhập từ Keychain / `~/.gemini/jetski-standalone-oauth-token-unified`.
  - Chuyển đổi an toàn: chờ `language_server` thoát hẳn, ghi cả store `unified` & `legacy`, tự tạo marker `~/.gemini/antigravity-unified-session` và bỏ qua popup onboarding.
  - **Đọc quota live:** Gọi trực tiếp local RPC của `language_server` (`GetUserStatus` + `RetrieveUserQuotaSummary`) để lấy chính xác % còn lại & thời gian reset của cả **Weekly** và **5h** (cả nhóm **Gemini** lẫn **Claude/GPT**), tự fallback sang CloudCode API khi không phải tài khoản đang mở.
  - **Smart / Auto Switch:** Cấu hình thứ tự ưu tiên **Tier** (`ultra` → `pro_paid` → `pro_trial` → `free`), **Model** (`neon` → `hydrogen`), chế độ **Low / Medium / High**, ưu tiên từng tài khoản (`1`–`5`) và nút **`⚡ Auto: BẬT/TẮT`** ngay thanh công cụ.
- **Chuyển đổi tài khoản & xem Quota live cho ChatGPT (Codex Desktop)**
  - Hỗ trợ trực tiếp **`/Applications/ChatGPT.app`** (bundle `com.openai.codex`), sao lưu `~/.codex/auth.json` an toàn trong **macOS Keychain** theo cơ chế chia nhỏ (`chunked storage`) để không bao giờ bị cắt dữ liệu khi token > 4 KB.
  - **Đọc quota live:** Gọi `https://chatgpt.com/backend-api/wham/usage` để hiển thị **`5h Limit`**, **`Weekly Limit`**, % còn lại, thời gian reset, `plan_type` và badge `LIMIT`. Có nút làm mới từng card và nút **`↻`** làm mới tất cả.
  - **Thêm tài khoản an toàn (`+ Acc mới`):** Tự sao lưu phiên đang dùng rồi tạm gỡ `~/.codex/auth.json` mà **không** gọi Sign Out lên OpenAI, tránh lỗi `401 token_revoked` làm mất phiên acc cũ.
  - Chuyển đổi an toàn: tự lưu phiên hiện tại trước khi thoát ChatGPT, ghi `~/.codex/auth.json` (quyền `0600`) rồi mở lại app.
- **Đồng bộ tài khoản 2 chiều (LAN & Cloudflare Tunnel)**
  - Đồng bộ tài khoản **Antigravity** và **ChatGPT** **2 chiều** giữa các máy Mac qua Wi-Fi/LAN hoặc ngoài mạng bằng **Cloudflare Tunnel (TryCloudflare miễn phí)**.
  - **Nhãn máy nguồn (`💻 <tên-máy>`):** Mỗi thẻ tài khoản hiển thị rõ máy nào đã import tài khoản đó (hỗ trợ tìm kiếm theo tên máy).
  - **Đồng bộ trạng thái xóa (Tombstones):** Xóa tài khoản lỗi ở 1 máy sẽ đồng bộ xóa luôn ở máy kia, không tự hồi sinh lại (trừ khi import lại mới hơn).
- **Đồng bộ Custom Skills 2 chiều (Semver & Compare/Diff trực quan)**
  - **Skills Antigravity:** `~/.gemini/config/skills/<tên-skill>/`
  - **Skills ChatGPT (Codex):** `~/.codex/skills/<tên-skill>/` *(tự động bỏ qua thư mục built-in `.system/`)*
  - **Bảng danh sách Skills** có tìm kiếm, tự đọc **`version:`** chuẩn semver từ YAML frontmatter của `SKILL.md` (ví dụ `version: "1.0.0"` → `v1.0.0`) và hiển thị mô tả nhiều dòng (`description: >-`). Bấm vào từng dòng để xem toàn bộ nội dung file.
  - Tự băm `SHA-256`, **auto-merge 2 chiều** khi không xung đột, và mở màn hình **So sánh & Đồng bộ Skills (Diff)** (**2 cột** / **1 cột**, highlight từng dòng & từng từ khác nhau) khi 2 máy sửa khác nhau.
  - Máy 1 không cần bấm gì — danh sách tài khoản & skills tự cập nhật live khi Máy 2 đẩy dữ liệu sang.
- **Tự kiểm tra cập nhật GitHub Releases thông minh & Universal Binary CI**
  - Dùng **`ETag` / `If-None-Match` (`304 Not Modified`)**: khi chưa có bản mới **không tốn rate-limit** của GitHub API.
  - Tự kiểm tra khi khởi động, khi mở popup/cửa sổ và theo **chu kỳ tùy chỉnh trong Cài đặt (`⚙`)** (mặc định & thấp nhất: **10 phút**).
  - Hiện banner **`✨ Có bản mới vX.X.X`** kèm nút **`Xem thay đổi`** và **`⬇ Cập nhật`** (1-click).
  - **GitHub Actions** tự động build **Universal Binary (`arm64` + `x86_64`)** và đăng Release `AntigravitySwitcher.zip` mỗi khi push tag `v*`.

---

## Cài đặt trên macOS

### Yêu cầu
- macOS 12 Monterey trở lên (hỗ trợ cả Apple Silicon & Intel qua Universal Binary)
- **Xcode Command Line Tools** *(chỉ cần khi build từ mã nguồn)*:
  ```bash
  xcode-select --install
  ```
- Đã cài `/Applications/Antigravity.app` và/hoặc `/Applications/ChatGPT.app`
- *(Tùy chọn)* `cloudflared` nếu muốn sync khác mạng LAN:
  ```bash
  brew install cloudflared
  ```

### Cách 1: Tải từ GitHub Releases (khuyên dùng)

1. Tải `AntigravitySwitcher.zip` tại [Releases](https://github.com/toda93/ai-account-switcher/releases/latest) và giải nén.
2. Kéo `AntigravitySwitcher.app` vào thư mục `/Applications/`.
3. Vì app dùng chữ ký ad-hoc (chưa notarize Apple Developer), nếu macOS báo cảnh báo *"Apple could not verify..."*, chạy lệnh sau trong Terminal:
   ```bash
   xattr -cr /Applications/AntigravitySwitcher.app
   open /Applications/AntigravitySwitcher.app
   ```

### Cách 2: Build & cài đặt từ mã nguồn

```bash
git clone https://github.com/toda93/ai-account-switcher.git
cd ai-account-switcher
make install
```

Các lệnh hỗ trợ trong `Makefile`:
| Lệnh | Mô tả |
| :--- | :--- |
| `make build` | Biên dịch tạo `AntigravitySwitcher.app` trong thư mục hiện tại |
| `make install` | Build, copy vào `/Applications/`, cài **LaunchAgent** tự khởi động cùng macOS và mở app |
| `make update` | Build lại và cập nhật nóng `/Applications/AntigravitySwitcher.app` |
| `make release` | Build và đóng gói `AntigravitySwitcher.zip` cục bộ |
| `make dev` | Chạy chế độ Dev (symlink thư mục `web/` để sửa UI không cần build lại) |
| `make autostart-remove` | Tắt tự khởi động cùng macOS |
| `make clean` | Xóa file build tạm |

> **Lưu ý tên binary:** Ứng dụng tạm giữ đường dẫn `/Applications/AntigravitySwitcher.app` và Keychain ID `com.antigravity.switcher` để không làm gián đoạn tài khoản đã lưu, LaunchAgent và tính năng tự cập nhật trên các máy đang cài.

---

## Hướng dẫn cho Windows

> **Lưu ý:** Kho mã nguồn này là ứng dụng **macOS native** (viết bằng `Objective-C`, `Cocoa`, `WKWebView`, dùng `macOS Keychain`), nên **không chạy trực tiếp trên Windows**.

Nếu bạn dùng **Windows**:
1. **Chuyển đổi tài khoản Antigravity trên Windows:**
   - Sử dụng bản cross-platform [antigravity-switcher](https://github.com/suutamebooktruyentranh2025-hub/antigravity-switcher) (hoặc phiên bản tương thích Windows).
2. **Đường dẫn Custom Skills trên Windows:**
   - Antigravity: `%USERPROFILE%\.gemini\config\skills\<tên-skill>\SKILL.md`
   - Codex / ChatGPT: `%USERPROFILE%\.codex\skills\<tên-skill>\SKILL.md`
3. **Đồng bộ Custom Skills giữa macOS và Windows:**
   - Đưa các thư mục skill lên một **Git repository riêng**, Google Drive hoặc Syncthing với cùng cấu trúc thư mục.

---

## Hướng dẫn sử dụng

### 1. Lưu & chuyển đổi tài khoản (`Antigravity` / `ChatGPT`)
1. Mở **Antigravity.app** hoặc **ChatGPT.app** và đăng nhập tài khoản thứ nhất.
2. Click icon **AI** trên macOS Menu Bar → chọn tab **`Antigravity`** hoặc **`ChatGPT`** → bấm **`+ Lấy phiên hiện tại`**.
3. **Lưu ý quan trọng khi thêm acc ChatGPT thứ 2:** **KHÔNG** bấm **Sign Out** bên trong ChatGPT (OpenAI sẽ thu hồi token acc cũ ngay với lỗi `401 token_revoked`). Thay vào đó hãy bấm **`+ Acc mới`** ở tab **ChatGPT** — app sẽ tự sao lưu phiên hiện tại, tạm gỡ `~/.codex/auth.json` cục bộ và mở lại ChatGPT ở màn hình đăng nhập mà không revoke token cũ. Sau khi đăng nhập acc mới, bấm **`+ Lấy phiên hiện tại`**.
4. Bấm **`Chuyển sang`** trên thẻ tài khoản bất kỳ (hoặc click chuột phải icon **AI** để dùng **Quick Switch** cho Antigravity).

### 2. Cấu hình ưu tiên & Auto Switch (Antigravity)
1. Bấm icon **`⚙` (Cài đặt)**.
2. Điều chỉnh **Thứ tự ưu tiên Tài khoản** (`ultra, pro_paid, pro_trial, free`), **Thứ tự ưu tiên Model** (`neon, hydrogen`), **Chế độ Model** (`low` / `medium` / `high`) và **Ngưỡng % tự switch** (mặc định `10%`).
3. Bấm **`Sửa`** trên từng tài khoản để đặt **Nhãn**, **Độ ưu tiên (1–5)** hoặc ghi đè **Loại gói (Pro Paid / Pro Trial)**.
4. Bật/tắt tự động switch bằng nút **`⚡ Auto: BẬT/TẮT`** ngay thanh công cụ.

### 3. Đồng bộ 2 chiều giữa các máy (LAN Sync & Cloudflare Tunnel)
**Trên Máy 1 (máy nguồn):**
1. Bấm icon **`⇄`** → tick **`Bật chia sẻ qua mạng LAN`**.
2. *(Nếu khác mạng Wi-Fi)* Tick **`Mở Cloudflare Tunnel (Sync ngoài LAN)`** để tạo link `https://*.trycloudflare.com` miễn phí.
3. Copy **IP / URL** và **Mã PIN 6 số**.

**Trên Máy 2 (máy nhận):**
1. Bấm icon **`⇄`** → nhập **IP / URL** và **Mã PIN** của Máy 1.
2. Bấm **`Đồng bộ Acc`** để đồng bộ 2 chiều tài khoản Antigravity, hoặc vào các tab **`ChatGPT`**, **`AG Skills`**, **`GPT Skills`** → bấm **`⇄ Đồng bộ 2 chiều`**.
   - Máy 1 **không cần bấm gì** — danh sách tự cập nhật live khi Máy 2 đồng bộ.

### 4. Bảng Skills & Compare/Diff
Cấu trúc một skill chuẩn:
```text
~/.gemini/config/skills/   (hoặc ~/.codex/skills/)
└── api-docs/
    ├── SKILL.md
    └── references/
        └── checklist.md
```
Khuyến nghị YAML frontmatter trong `SKILL.md`:
```yaml
---
name: api-docs
version: "1.0.0"
description: >-
  Quét mã nguồn và sinh tài liệu OpenAPI 3.1 tự động.
---
```
- Bấm vào bất kỳ dòng nào trong tab **`AG Skills`** hoặc **`GPT Skills`** để xem toàn bộ nội dung file.
- Khi **`⇄ Đồng bộ 2 chiều`** phát hiện khác biệt trên cả 2 máy, cửa sổ **So sánh & Đồng bộ Skills** sẽ mở ra với chế độ **`2 cột`** / **`1 cột`**, highlight rõ từng dòng & từng từ khác nhau. Chọn **`← Giữ máy này`**, **`→ Dùng máy kia`** hoặc **`Bỏ qua`** rồi bấm **`Áp dụng & Đồng bộ`**.

---

## Xử lý sự cố thường gặp

| Vấn đề | Cách khắc phục |
| :--- | :--- |
| **"Apple could not verify..."** | Chạy `xattr -cr /Applications/AntigravitySwitcher.app` trong Terminal rồi mở lại app. |
| **Lỗi `The Internet connection appears to be offline.` khi dùng IP LAN** | Vào **Cài đặt hệ thống → Quyền riêng tư & Bảo mật → Mạng cục bộ** và bật quyền cho **AntigravitySwitcher**. |
| **Popup mở ra bị trắng / đen** | Click chuột phải icon **AI** trên Menu Bar → chọn **`Reload UI`**. |
| **Máy kia báo 404 khi đồng bộ Skills / ChatGPT** | Một trong hai máy đang chạy bản cũ. Cập nhật qua **banner cập nhật** hoặc **Cài đặt (`⚙`) → `⬇ Cập nhật từ GitHub`**. |
| **ChatGPT bị logout khi switch (`token_revoked`)** | Tài khoản đó đã bị bấm Sign Out thủ công trong ChatGPT khiến OpenAI thu hồi token. Hãy dùng nút **`+ Acc mới`** để thêm acc mà không revoke token cũ, sau đó đăng nhập & import lại acc bị revoke 1 lần. |
| **ChatGPT báo không tìm thấy phiên / hỏng trong Keychain** | Bản cũ cắt mất `~/.codex/auth.json` > 4 KB. Cập nhật lên `v1.1.1+` (đã lưu dạng chunked Keychain) và bấm **`+ Lấy phiên hiện tại`** lại 1 lần cho acc đó. |
| **Không tạo được link Cloudflare Tunnel** | Kiểm tra đã cài `cloudflared` (`brew install cloudflared`), hoặc để trống Token/Domain trong **Cài đặt** để dùng TryCloudflare miễn phí. |

---

## Bảo mật & Quyền riêng tư

- Không gửi token, email hay custom skill lên bất kỳ máy chủ bên thứ ba nào.
- Token OAuth, bản sao `auth.json` của ChatGPT và Sync PIN được lưu trong **macOS Keychain** (`com.antigravity.switcher`).
- Metadata được lưu cục bộ tại `~/Library/Application Support/AntigravitySwitcher/` (`accounts.json`, `chatgpt_accounts.json`, `skills_meta.json`, `chatgpt_skills_meta.json`, `settings.json`).
- HTTP server LAN Sync chỉ chạy khi bạn chủ động bật và bắt buộc header `X-Sync-Pin` hợp lệ cho mọi endpoint (`/api/sync`, `/api/skills`, `/api/skills/apply`, `/api/chatgpt/sync`, `/api/chatgpt/skills`, `/api/chatgpt/skills/apply`, `/api/app-bundle`).
- File release được build sạch trên GitHub Actions (`macos-latest`, quyền tối thiểu `permissions: contents: write`, chỉ chạy khi push tag `v*`).

---

## License

MIT License — Sử dụng tự do cho mục đích cá nhân & nội bộ.
