<p align="center">
  🌐 <strong>English</strong> | <a href="README.vi.md">Tiếng Việt</a>
</p>

# Antigravity Switcher

A native **macOS Menu Bar** app (Objective-C / Cocoa / `WKWebView`) for managing multiple **Google Antigravity** accounts, monitoring quotas, auto-switching by priority, syncing over **LAN / Cloudflare Tunnel**, and performing **2-way Custom Skill Sync** with automatic versioning and a visual **Compare/Diff** viewer.

> **100% Local Security:** All tokens are stored in **macOS Keychain**. The app only talks directly to official Google APIs and peers that you explicitly enable with a **6-digit Sync PIN**.

> [!WARNING]
> **Disclaimer — Unofficial Tool & Policy Risk**
>
> - This project is an **unofficial third-party tool** and is **not** affiliated with, endorsed by, or supported by Google.
> - Account switching, session management, and quota checks rely on **local session stores and unofficial/internal endpoints**, **not** an official public Google API.
> - Using these actions (multi-account switching, automated quota polling, or syncing sessions across machines) **may violate Google / Antigravity Terms of Service or policies**, and could result in session revocation, rate limiting, or account suspension.
> - Use this tool **carefully and entirely at your own risk**. The author assumes no liability for any account restrictions, policy violations, or data loss.

---

## Features

- **Bilingual UI (English / Vietnamese)**
  - Instant 1-click toggle via the **`EN / VI`** button in the top bar or inside **Settings (`⚙`)**.
- **Multi-Account Switching (Antigravity 2.42+ ready)**
  - Imports the active session from macOS Keychain / `~/.gemini/jetski-standalone-oauth-token-unified`.
  - Safe switching: waits for `language_server` to exit cleanly, writes both `unified` and `legacy` stores, ensures the `~/.gemini/antigravity-unified-session` marker exists, and suppresses onboarding prompts.
  - Auto-imports newly signed-in accounts before switching away.
- **Quota Monitoring & Smart / Auto Switch**
  - Displays remaining quota percentages per model and reset countdowns.
  - Configurable **Tier priority** (`ultra` → `pro_paid` → `pro_trial` → `free`), **Model priority** (`neon` → `hydrogen`), **Low / Medium / High** mode, and per-account priority (`1`–`5`, ideal for Family accounts).
  - External **`⚡ Auto: ON/OFF`** toolbar toggle; automatically switches when quota drops below threshold (default `10%`).
- **LAN Sync & Cloudflare Tunnel**
  - Share accounts and priority settings between Macs on the same LAN or remotely via **Cloudflare Tunnel (free TryCloudflare)**.
- **GitHub Releases Auto-Update**
  - Update the app on any Mac directly from **Settings (`⚙`) → `⬇ Update from GitHub`** without needing a peer machine online.
  - Package a release zip anytime with `make release` and upload `AntigravitySwitcher.zip` to GitHub Releases.
- **2-Way Custom Skill Sync (with Versioning & Compare/Diff)**
  - Scans custom skills in `~/.gemini/config/skills/<skill-name>/` (supports `SKILL.md` and companion text files).
  - Automatically computes a `SHA-256` content hash and increments the version (`v1`, `v2`, `v3`, ...) on every local edit.
  - When syncing skills:
    - Skills present on only one machine or modified on only one side since the last sync → **auto-merged 2-way**.
    - Identical skills → **versions harmonized automatically**.
    - Conflicting skills (e.g., `/seo` modified differently on both machines) → opens the **Compare & Sync Skills (Diff)** modal with **Split (2-column)** and **Unified (1-column)** views, row highlights, and **inline word-level highlights**.
    - Choose per skill: **Keep Local (`Local → Peer`)**, **Use Remote (`Remote → Local`)**, or **Skip**.

---

## Installation on macOS

### Prerequisites
- macOS 12 Monterey or later
- **Xcode Command Line Tools**:
  ```bash
  xcode-select --install
  ```
- `/Applications/Antigravity.app` installed
- *(Optional)* `cloudflared` for syncing outside your local network:
  ```bash
  brew install cloudflared
  ```

### Option 1: Build & Install from Source (Recommended)

```bash
git clone https://github.com/toda93/antigravity-switcher.git
cd antigravity-switcher
make install
```

Available `Makefile` targets:
| Command | Description |
| :--- | :--- |
| `make build` | Compiles `AntigravitySwitcher.app` in the repository directory |
| `make install` | Builds, installs to `/Applications/`, enables **LaunchAgent** autostart, and launches the app |
| `make update` | Rebuilds and hot-replaces `/Applications/AntigravitySwitcher.app` |
| `make dev` | Launches Dev Mode (symlinks `web/` for instant UI reloads) |
| `make autostart-remove` | Disables launch at login |
| `make clean` | Removes build artifacts |

### Option 2: Install from Prebuilt Archive (`.zip` / `.app`)

1. Download and unzip `AntigravitySwitcher.zip`.
2. Move `AntigravitySwitcher.app` into `/Applications/`.
3. Because the app is ad-hoc signed (not notarized with an Apple Developer ID), if macOS shows *"Apple could not verify AntigravitySwitcher"*, run:
   ```bash
   xattr -cr /Applications/AntigravitySwitcher.app
   open /Applications/AntigravitySwitcher.app
   ```

---

## Guide for Windows

> **Note:** This repository is a native **macOS** application (`Objective-C`, `Cocoa`, `WKWebView`, `macOS Keychain`) and **does not run natively on Windows**.

For **Windows** users:
1. **Account switching on Windows:**
   - Use the cross-platform [antigravity-switcher](https://github.com/suutamebooktruyentranh2025-hub/antigravity-switcher) for Windows account management.
2. **Custom Skills location on Windows:**
   - Antigravity stores global custom skills on Windows at:
     ```text
     %USERPROFILE%\.gemini\config\skills\<skill-name>\SKILL.md
     ```
     *(equivalent to `~/.gemini/config/skills/<skill-name>/SKILL.md` on macOS)*
3. **Sharing Custom Skills between macOS and Windows:**
   - Sync `~/.gemini/config/skills` (macOS) and `%USERPROFILE%\.gemini\config\skills` (Windows) using a **private Git repo**, Google Drive, or Syncthing.
   - Keep the exact folder layout (`skills/<skill-name>/SKILL.md`) so Antigravity discovers them identically on both OSes.

---

## Usage Guide

### 1. Save & Switch Accounts
1. Open **Antigravity.app** and sign in to your first Google account.
2. Click the **AG** icon in the macOS Menu Bar → click **`+ Import Active Session`**.
3. Sign in to a second account in Antigravity — the switcher auto-imports it (or click **`+ Import Active Session`**).
4. Click **`Switch`** on any account card, or right-click the **AG** icon for **Quick Switch**.

### 2. Priority & Auto-Switch Setup
1. Click the **`⚙` (Settings)** icon.
2. Configure:
   - **Tier Priority:** `ultra, pro_paid, pro_trial, free`
   - **Model Priority:** `neon, hydrogen`
   - **Model Mode:** `low` / `medium` / `high`
   - **Auto-switch threshold (%):** default `10%`
3. Click **`Edit`** on any account card to assign a **Label**, **Priority (1–5)**, or **Plan Tier override** (`Pro Paid` / `Pro Trial`).
4. Toggle auto-switching anytime via **`⚡ Auto: ON/OFF`** in the main toolbar.

### 3. Sync Between Two Macs (LAN Sync & Cloudflare Tunnel)
**On Machine 1 (Source):**
1. Click **`⇄`** → enable **`Enable LAN Sharing Server`**.
2. *(Optional, for remote sync)* Enable **`Enable Cloudflare Tunnel`** to generate a `https://*.trycloudflare.com` URL.
3. Copy the **IP / URL** and **6-digit PIN**.

**On Machine 2 (Target):**
1. Click **`⇄`** → enter Machine 1's **IP / URL** and **PIN**.
2. Choose an action:
   - **`Sync Accounts`**: Full mirror of accounts and priority settings from Machine 1.
   - **`⬇ Update App`**: Downloads the latest app bundle from Machine 1, installs it into `/Applications/`, and restarts.
   - **`🧩 Sync Skills`**: Compares and syncs custom skills **2-way**.

### 4. 2-Way Custom Skill Sync & Compare/Diff
Standard Antigravity skill layout:
```text
~/.gemini/config/skills/
└── seo/
    ├── SKILL.md
    └── references/
        └── checklist.md
```
When you click **`🧩 Sync Skills`**:
- If there are **no conflicts**, new/updated skills are automatically pulled and pushed in both directions.
- If a skill **differs on both machines** (e.g., `/seo` at `v2` locally vs `v3` remotely):
  1. The **Compare & Sync Skills** modal opens (click **`⤢`** to expand the window).
  2. Switch between conflicting skills using the top tabs and pick files via the dropdown (defaults to `SKILL.md`).
  3. Toggle between **`Split`** (2-column) and **`Unified`** (1-column) views.
  4. Added lines (green), removed lines (red), and **exact differing words inside modified lines** are highlighted.
  5. Pick **`← Keep Local`**, **`→ Use Remote`**, or **`Skip`** for each skill.
  6. Click **`Apply & Sync`** to sync both machines and bump the shared version to `max(vLocal, vRemote) + 1`.

---

## Troubleshooting

| Issue | Fix |
| :--- | :--- |
| **"Apple could not verify AntigravitySwitcher"** | Run `xattr -cr /Applications/AntigravitySwitcher.app` in Terminal, then reopen the app. |
| **Machine 2 returns 404 on Skill Sync** | One of the machines is running an older build. Click **`⇄ → ⬇ Update App`** on Machine 2. |
| **Blank / black popover** | Right-click the **AG** Menu Bar icon → click **`Reload UI`**. |
| **Cloudflare Tunnel URL not generated** | Ensure `cloudflared` is installed (`brew install cloudflared`), or leave Token/Domain empty in **Settings** to use free TryCloudflare. |
| **Account quota always shows 100%** | Some **Google Workspace Teams Standard** plans use pooled quota and do not return 5h/weekly countdown buckets via the API. |

---

## Security & Privacy

- No tokens, emails, or custom skills are ever sent to third-party servers.
- OAuth tokens and Sync PINs are stored in **macOS Keychain** (`com.tongdang.AntigravitySwitcher`).
- Skill version metadata is stored locally in `~/Library/Application Support/AntigravitySwitcher/skills_meta.json`.
- The LAN Sync HTTP server is off by default and enforces a valid `X-Sync-Pin` header on every endpoint (`/api/sync`, `/api/app-bundle`, `/api/skills`, `/api/skills/apply`).

---

## License

MIT License — Free for personal and internal use.
