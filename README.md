<p align="center">
  🌐 <strong>English</strong> | <a href="README.vi.md">Tiếng Việt</a>
</p>

# AI Account Switcher (Antigravity & ChatGPT)

A native **macOS Menu Bar** app (Objective-C / Cocoa / `WKWebView`) for managing multiple **Google Antigravity** and **ChatGPT (Codex Desktop)** accounts, monitoring live quotas, auto-switching by priority, syncing accounts & custom skills **2-way** over **LAN / Cloudflare Tunnel**, and receiving automatic **GitHub Releases** update notifications.

> **100% Local Security:** All OAuth tokens, ChatGPT session files, and Sync PINs are stored in **macOS Keychain**. The app only talks directly to official provider APIs, your local running `language_server`, and peers that you explicitly enable with a **6-digit Sync PIN**.

> [!WARNING]
> **Disclaimer — Unofficial Tool & Policy Risk**
>
> - This project is an **unofficial third-party tool** and is **not** affiliated with, endorsed by, or supported by Google or OpenAI.
> - Account switching, session management, and quota checks rely on **local session stores and unofficial/internal endpoints**, **not** official public APIs.
> - Using these actions (multi-account switching, automated quota polling, or syncing sessions across machines) **may violate Google / Antigravity or OpenAI / ChatGPT Terms of Service or policies**, and could result in session revocation, rate limiting, or account suspension.
> - Use this tool **carefully and entirely at your own risk**. The author assumes no liability for any account restrictions, policy violations, or data loss.

---

## Features

- **4-Tab Unified Interface (`Antigravity` | `AG Skills` | `ChatGPT` | `GPT Skills`)**
  - Manage both **Google Antigravity** and **ChatGPT (`/Applications/ChatGPT.app`)** from a single lightweight Menu Bar popover or detached window.
- **Bilingual UI (English / Vietnamese)**
  - Instant 1-click toggle via the **`EN / VI`** button in the top bar or inside **Settings (`⚙`)**.
  - All labels, error messages, tooltips, and update banners are localized.
- **Google Antigravity Switching & Live Quota (2.42+ / 2.43+ ready)**
  - Reads the active session from macOS Keychain / `~/.gemini/jetski-standalone-oauth-token-unified`.
  - Safe switching: waits for `language_server` to exit cleanly, writes both `unified` and `legacy` stores, ensures the `~/.gemini/antigravity-unified-session` marker exists, and suppresses onboarding prompts.
  - **Live Quota Reader:** Queries the running `language_server` local RPC (`GetUserStatus` + `RetrieveUserQuotaSummary`) to display accurate **Weekly** and **5h** remaining percentages & reset countdowns for both **Gemini** and **Claude/GPT** pools, falling back to CloudCode API when inactive.
  - **Smart / Auto Switch:** Configurable **Tier priority** (`ultra` → `pro_paid` → `pro_trial` → `free`), **Model priority** (`neon` → `hydrogen`), **Low / Medium / High** mode, per-account priority (`1`–`5`), and an external **`⚡ Auto: ON/OFF`** toggle.
- **ChatGPT (Codex Desktop) Account Switching & Live Quota**
  - Targets **`/Applications/ChatGPT.app`** (bundle `com.openai.codex`), storing `~/.codex/auth.json` securely in **macOS Keychain** using chunked storage (handles large tokens > 4 KB without truncation).
  - **Live Quota Reader:** Queries `https://chatgpt.com/backend-api/wham/usage` to display **5h Limit** and **Weekly Limit** remaining percentages, reset countdowns, `plan_type`, and `LIMIT` warnings. Includes per-card refresh and toolbar refresh-all (`↻`).
  - **Safe Multi-Account Login (`+ Acc mới`):** Backs up the active session and clears `~/.codex/auth.json` without calling OpenAI's Sign Out endpoint, preventing `token_revoked` errors on existing saved accounts.
  - Safe switching: auto-saves the outgoing live session before quitting ChatGPT, writing `~/.codex/auth.json` (`0600`), and relaunching.
- **2-Way Account Sync (LAN & Cloudflare Tunnel)**
  - Syncs **Antigravity** and **ChatGPT** accounts **2-way** across Macs over Wi-Fi/LAN or remotely via **Cloudflare Tunnel (free TryCloudflare)**.
  - **Source Machine Badge (`💻 <hostname>`):** Every account shows which Mac originally imported it (searchable).
  - **Deletion Tombstones:** Deleting a broken account on one Mac keeps it deleted across synced peers unless re-imported later.
- **2-Way Custom Skill Sync (with Semver & Visual Compare/Diff)**
  - **Antigravity skills:** `~/.gemini/config/skills/<skill-name>/`
  - **ChatGPT (Codex) skills:** `~/.codex/skills/<skill-name>/` *(automatically skips built-in `.system/` skills)*
  - Searchable **Skills table** with parsed semver `version:` from `SKILL.md` YAML frontmatter (e.g., `version: "1.0.0"` → `v1.0.0`) and multi-line `description: >-` previews. Click any row to inspect file contents.
  - Automatic `SHA-256` content hashing, **2-way auto-merge**, and an interactive **Compare & Sync Skills (Diff)** modal (**Split / 2-column** and **Unified / 1-column** views with row and inline word-level highlights).
  - Live refresh on the peer machine when skills or accounts are pushed.
- **Smart GitHub Releases Auto-Update & Universal Binary CI**
  - Uses conditional **`ETag` / `If-None-Match` (`304 Not Modified`)** checks so unchanged checks cost **0 GitHub API rate-limit quota**.
  - Checks on startup, when opening the popover/window, and on a configurable interval in **Settings (`⚙`)** (minimum & default: **10 minutes**).
  - Shows a non-intrusive **Update Banner** with **`What's new`** (release notes) and **`⬇ Update`** (1-click install).
  - **GitHub Actions** automatically compiles a **Universal Binary (`arm64` + `x86_64`)** and publishes `AntigravitySwitcher.zip` whenever a `v*` tag is pushed.

---

## Installation on macOS

### Prerequisites
- macOS 12 Monterey or later (Apple Silicon & Intel supported via Universal Binary)
- **Xcode Command Line Tools** (only if building from source):
  ```bash
  xcode-select --install
  ```
- `/Applications/Antigravity.app` and/or `/Applications/ChatGPT.app`
- *(Optional)* `cloudflared` for syncing outside your local network:
  ```bash
  brew install cloudflared
  ```

### Option 1: Install from GitHub Releases (Recommended)

1. Download `AntigravitySwitcher.zip` from [Releases](https://github.com/toda93/ai-account-switcher/releases/latest) and unzip it.
2. Move `AntigravitySwitcher.app` into `/Applications/`.
3. Because the app is ad-hoc signed (not notarized with an Apple Developer ID), if macOS shows *"Apple could not verify..."*, run:
   ```bash
   xattr -cr /Applications/AntigravitySwitcher.app
   open /Applications/AntigravitySwitcher.app
   ```

### Option 2: Build & Install from Source

```bash
git clone https://github.com/toda93/ai-account-switcher.git
cd ai-account-switcher
make install
```

Available `Makefile` targets:
| Command | Description |
| :--- | :--- |
| `make build` | Compiles `AntigravitySwitcher.app` in the repository directory |
| `make install` | Builds, installs to `/Applications/`, enables **LaunchAgent** autostart, and launches the app |
| `make update` | Rebuilds and hot-replaces `/Applications/AntigravitySwitcher.app` |
| `make release` | Builds and packages `AntigravitySwitcher.zip` locally |
| `make dev` | Launches Dev Mode (symlinks `web/` for instant UI reloads) |
| `make autostart-remove` | Disables launch at login |
| `make clean` | Removes build artifacts |

> **Local binary note:** The app bundle keeps the filename `/Applications/AntigravitySwitcher.app` and bundle/keychain ID `com.antigravity.switcher` so existing macOS Keychain accounts, LaunchAgents, and auto-updates continue working seamlessly.

---

## Guide for Windows

> **Note:** This repository is a native **macOS** application (`Objective-C`, `Cocoa`, `WKWebView`, `macOS Keychain`) and **does not run natively on Windows**.

For **Windows** users:
1. **Antigravity account switching on Windows:**
   - Use the cross-platform [antigravity-switcher](https://github.com/suutamebooktruyentranh2025-hub/antigravity-switcher) for Windows account management.
2. **Custom Skills locations on Windows:**
   - Antigravity: `%USERPROFILE%\.gemini\config\skills\<skill-name>\SKILL.md`
   - Codex / ChatGPT: `%USERPROFILE%\.codex\skills\<skill-name>\SKILL.md`
3. **Sharing Custom Skills between macOS and Windows:**
   - Sync those skill folders using a **private Git repo**, Google Drive, or Syncthing while keeping the same directory layout.

---

## Usage Guide

### 1. Save & Switch Accounts (`Antigravity` / `ChatGPT`)
1. Open the target app (`Antigravity.app` or `ChatGPT.app`) and sign in to your first account.
2. Click the **AI** icon in the macOS Menu Bar, select the **`Antigravity`** or **`ChatGPT`** tab, and click **`+ Import Active Session`**.
3. **Important for adding a 2nd ChatGPT account:** Do **NOT** click **Sign Out** inside ChatGPT (OpenAI immediately revokes the signed-out token with `401 token_revoked`). Instead, click **`+ Acc mới`** on the **ChatGPT** tab — this backs up your current session, clears `~/.codex/auth.json` locally, and reopens ChatGPT to the login screen without revoking the previous account. Then sign in and click **`+ Import Active Session`**.
4. Click **`Switch`** on any account card (or right-click the **AI** Menu Bar icon for Antigravity Quick Switch).

### 2. Priority & Auto-Switch (Antigravity)
1. Click the **`⚙` (Settings)** icon.
2. Configure **Tier Priority** (`ultra, pro_paid, pro_trial, free`), **Model Priority** (`neon, hydrogen`), **Model Mode** (`low` / `medium` / `high`), and **Auto-switch threshold (%)** (default `10%`).
3. Click **`Edit`** on any account card to set a **Label**, **Priority (1–5)**, or **Plan Tier override** (`Pro Paid` / `Pro Trial`).
4. Toggle auto-switching anytime via **`⚡ Auto: ON/OFF`** in the toolbar.

### 3. 2-Way Sync Between Macs (LAN Sync & Cloudflare Tunnel)
**On Machine 1 (Host):**
1. Click **`⇄`** → enable **`Enable LAN Sharing Server`**.
2. *(Optional, for remote sync)* Enable **`Enable Cloudflare Tunnel`** to generate a free `https://*.trycloudflare.com` URL.
3. Copy the **IP / URL** and **6-digit PIN**.

**On Machine 2 (Client):**
1. Click **`⇄`** → enter Machine 1's **IP / URL** and **PIN**.
2. Click **`Sync Accounts`** for **2-way Antigravity account sync**, or open the **`ChatGPT`** / **`AG Skills`** / **`GPT Skills`** tabs and click **`⇄ 2-Way Sync`**.
   - Machine 1 does **not** need to click anything — its tables update automatically when Machine 2 pushes changes.

### 4. Custom Skills Table & Compare/Diff
Standard skill layout:
```text
~/.gemini/config/skills/   (or ~/.codex/skills/)
└── api-docs/
    ├── SKILL.md
    └── references/
        └── checklist.md
```
Recommended `SKILL.md` frontmatter:
```yaml
---
name: api-docs
version: "1.0.0"
description: >-
  Generate and sync OpenAPI 3.1 docs from source code.
---
```
- Click any row in **`AG Skills`** or **`GPT Skills`** to view its full file contents.
- When **`⇄ 2-Way Sync`** detects conflicting edits on both Macs, the **Compare & Sync Skills** modal opens with **Split** / **Unified** views and inline word highlights. Pick **`← Keep Local`**, **`→ Use Remote`**, or **`Skip`** for each skill, then click **`Apply & Sync`**.

---

## Troubleshooting

| Issue | Fix |
| :--- | :--- |
| **"Apple could not verify..."** | Run `xattr -cr /Applications/AntigravitySwitcher.app` in Terminal, then reopen the app. |
| **`The Internet connection appears to be offline.` on LAN IP** | Open **System Settings → Privacy & Security → Local Network** and enable **AntigravitySwitcher**. |
| **Blank / black popover** | Right-click the **AI** Menu Bar icon → click **`Reload UI`**. |
| **Peer returns 404 on Skill / ChatGPT Sync** | One of the Macs is running an older build. Update via the **Update banner** or **Settings (`⚙`) → `⬇ Update from GitHub`**. |
| **ChatGPT logs out after switching (`token_revoked`)** | The account was signed out manually inside ChatGPT, which revoked its OAuth token on OpenAI's side. Use **`+ Acc mới`** to add accounts without revoking existing ones, then re-import the revoked account once. |
| **ChatGPT says session not found / corrupted in Keychain** | Older versions truncated `~/.codex/auth.json` > 4 KB. Update to `v1.1.1+` (chunked Keychain storage) and re-import the affected account once. |
| **Cloudflare Tunnel URL not generated** | Ensure `cloudflared` is installed (`brew install cloudflared`), or leave Token/Domain empty in **Settings** to use free TryCloudflare. |

---

## Security & Privacy

- No tokens, emails, or custom skills are ever sent to third-party servers.
- OAuth tokens, ChatGPT `auth.json` snapshots, and Sync PINs are stored in **macOS Keychain** (`com.antigravity.switcher`).
- Metadata is stored locally in `~/Library/Application Support/AntigravitySwitcher/` (`accounts.json`, `chatgpt_accounts.json`, `skills_meta.json`, `chatgpt_skills_meta.json`, `settings.json`).
- The LAN Sync HTTP server is off by default and enforces a valid `X-Sync-Pin` header on every endpoint (`/api/sync`, `/api/skills`, `/api/skills/apply`, `/api/chatgpt/sync`, `/api/chatgpt/skills`, `/api/chatgpt/skills/apply`, `/api/app-bundle`).
- Release archives are built cleanly from source on GitHub Actions (`macos-latest`, `permissions: contents: write`, triggered only by `v*` tags).

---

## License

MIT License — Free for personal and internal use.
