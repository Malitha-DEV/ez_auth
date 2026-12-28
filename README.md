# 🔐 ez_auth — Universal 3D FiveM Account & Security System

[![FiveM](https://img.shields.io/badge/FiveM-Ready-orange?style=flat-square&logo=fivem)](https://fivem.net)
[![Frameworks](https://img.shields.io/badge/Frameworks-Qbox%20%7C%20QBCore%20%7C%20ESX%20%7C%20Standalone-38bdf8?style=flat-square)](#supported-frameworks--multicharacters)
[![Dependencies](https://img.shields.io/badge/Deps-oxmysql%20%2B%20ox__lib-22c55e?style=flat-square)](#dependencies)
[![UI](https://img.shields.io/badge/UI-3D%20Glassmorphic%20NUI-a855f7?style=flat-square)](#features)

A modern, standalone **3D UI account & anti-multiaccount system** for FiveM. First-time players register with **Gmail + 6-digit OTP verification**, returning players sign in with **Username & Password**, and every account is strictly locked to **1 PC, 1 Discord, 1 Rockstar (`license2`), and 1 Cfx.re (`fivem`)** account — with automatic **block & kick** on mismatch, **admin/special-player Discord ID bypass**, and a full **`/authadmin`** management panel.

---

## ✨ Features

- **🎮 3D Glassmorphic UI & Cinematic Camera**
  - Mouse-reactive 3D tilt card with Z-depth layered elements and dynamic specular glare.
  - Lightweight 3D ambient particle canvas blended over a live, softly blurred, slow-orbiting GTA 5 skyline camera.
  - Smooth 3D flip transitions between **Create Account**, **Verify Gmail**, **Login**, and **Forgot Password**.
  - Interactive 6-digit 3D OTP cube inputs with responsive grid sizing, auto-advance, arrow-key navigation, auto-select on focus, backspace clearing, and paste support.
  - Zero external CDN dependencies.

- **📧 First-Time Registration + Real Gmail OTP**
  - Zero-dependency Node.js SMTP-over-TLS mailer (`smtp.gmail.com:465`) built directly into FXServer — no `npm install` needed.
  - Sends styled HTML + plain-text 6-digit verification codes with configurable expiry, resend cooldown, attempt lockout, and a **Change Gmail** option.
  - Optional **Forgot Password** reset flow via Gmail OTP.
  - Local dev fallback (`Config.DevConsoleOtpFallback = true`) prints OTP codes to the server console when testing before SMTP is configured.

- **🔑 Returning Player Login & Cooldown Protection**
  - Passwords hashed with Node.js `crypto.scryptSync` + per-user random salt and verified with `crypto.timingSafeEqual`.
  - **5-attempt / 30-minute cooldown** for both **Login** and **Password Reset**, keyed by persistent player identifiers (`discord` / `license2` / `license` / `fivem`) so reconnecting cannot bypass it — locked-out players are kicked, blocked in `playerConnecting`, and logged (`login_lockout` / `reset_lockout`).
  - Clear in-UI validation messages for invalid `@gmail.com` addresses, unregistered reset emails, and duplicate accounts (including bypassed Discord IDs).

- **🛡️ Strict 1-to-1 Binding + Auto-Block & Kick**
  - Binds each account to:
    - **PC hardware tokens** (stored as SHA-256 hashes — never raw tokens)
    - **Discord ID** (`discord:...`)
    - **Rockstar license** (`license2:...` / `license:...`)
    - **Cfx.re / FiveM ID** (`fivem:...`)
  - If a player attempts to join or log in with a **different PC, Discord, Rockstar, or Cfx.re account**, the account is **automatically blocked**, logged to `ez_auth_logs`, online admins are alerted, and the player is **immediately kicked/rejected**.

- **⭐ Admin & Special Player Bypass**
  - Admins and whitelisted **Discord IDs** (in `config.lua` or managed live in the `ez_auth_bypass` DB table) bypass strict binding blocks.
  - Optional per-Discord toggle to skip the auth screen completely and jump straight to multicharacter.

- **🧰 Full Admin Management Panel (`/authadmin`)**
  - View **Blocked Accounts** with reason, timestamp, and trigger source (`SYSTEM_AUTO_PC`, `SYSTEM_AUTO_DISCORD`, `SYSTEM_AUTO_ROCKSTAR`, `SYSTEM_AUTO_CFX`).
  - One-click **Unblock** or **Unblock & Reset ALL Bindings**.
  - Search & manage all accounts: **Block/Unblock**, **Toggle Bypass Lock**, **Reset PC**, **Reset Discord**, **Reset Rockstar**, **Reset Cfx.re**, **Force Verify Gmail**, and **Delete Account**.
  - Add/remove **Special Player Bypass Discord IDs** live without restarting.
  - View the latest **40 Security Logs**.

---

## 🔄 How It Works

```mermaid
flowchart TD
    A[Player Connects] --> B{Discord & Cfx.re Linked?}
    B -- No --> X1[Reject with Instructions]
    B -- Yes --> C{Account Blocked?}
    C -- Yes --> X2[Reject: Contact Admin]
    C -- No --> D{PC / Discord / Rockstar / Cfx.re Mismatch?}
    D -- Yes --> BLK[Auto-Block Account + Log + Alert Admins]
    BLK --> X3[Kick / Reject Connection]
    D -- No --> E[3D Camera + 3D Glassmorphic UI]
    E --> F{Account Exists?}
    F -- No --> G[Create Account + Send Gmail OTP]
    G --> H[Verify 6-Digit OTP]
    F -- Yes, Unverified --> H
    F -- Yes, Verified --> I[Login: Username + Password]
    H --> J[Open Multicharacter]
    I --> J
```

---

## 📦 Dependencies

- [`oxmysql`](https://github.com/overextended/oxmysql)
- [`ox_lib`](https://github.com/overextended/ox_lib)

---

## 🚀 Installation

1. Drop the `ez_auth` folder into your `resources/[standalone]/` directory (or any resources folder).
2. Add it to your `server.cfg` *(if not already covered by `ensure [standalone]`)*:
   ```cfg
   ensure oxmysql
   ensure ox_lib
   ensure ez_auth
   ```
3. Configure your **Gmail App Password** in `server.cfg` *(use a 16-character [Google App Password](https://myaccount.google.com/apppasswords), NOT your regular Gmail password)*:
   ```cfg
   set ez_auth:smtp_user "yourserver@gmail.com"
   set ez_auth:smtp_pass "xxxx xxxx xxxx xxxx"
   set ez_auth:smtp_from_name "YOUR SERVER NAME"
   ```
4. Start/restart your server — database tables (`ez_accounts`, `ez_auth_otps`, `ez_auth_bypass`, `ez_auth_logs`) are **created automatically** on startup. *(You can also import `sql/ez_auth.sql` manually if preferred.)*

---

## 🧩 Supported Frameworks & Multicharacters

Set in `config.lua`:

```lua
Config.Framework = 'auto'      -- 'auto' | 'qbox' | 'qbcore' | 'esx' | 'standalone'
Config.Multicharacter = 'auto' -- 'auto' | 'qbox' | 'qb-multicharacter' | 'esx_multicharacter' | 'qs-multicharacter' | 'custom' | 'none'
Config.CustomMulticharEvent = ''
Config.CustomMulticharIsServer = false
Config.AutoOpenOnSessionStart = true
```

| Multicharacter | Triggered Event |
| --- | --- |
| `qbx_core` built-in | `qbx_core:client:openMultichar` |
| `qb-multicharacter` | `qb-multicharacter:client:chooseChar` |
| `esx_multicharacter` | `esx_multicharacter:SetupCharacters` |
| `qs-multicharacter` | `qs-multicharacter:client:chooseChar` |
| `custom` | `Config.CustomMulticharEvent` (client or server event) |
| `none` | Unfreezes player directly (standalone) |

### Admin Permission Auto-Detection
`/authadmin` automatically checks:
- ACE permissions (`command.authadmin`, `group.admin`, `group.god`)
- **Qbox** (`exports.qbx_core:HasPermission`)
- **QBCore** (`QBCore.Functions.HasPermission`)
- **ESX** (`xPlayer.getGroup()`)

---

## ⚙️ Rate Limit & Cooldown Config

Set in `config.lua`:

```lua
Config.MaxLoginAttempts = 5
Config.LoginLockoutSeconds = 1800 -- 30 minutes
Config.MaxResetAttempts = 5
Config.ResetLockoutSeconds = 1800 -- 30 minutes
```

## ⚙️ Optional Server-Side Guard Export

You can protect any event or callback in your own scripts using:

```lua
if GetResourceState('ez_auth') == 'started' and not exports.ez_auth:isAuthenticated(source) then
    return
end
```

Available exports:
- `exports.ez_auth:isAuthenticated(source)` → `boolean`
- `exports.ez_auth:getAccount(source)` → account table or `nil`
- `exports.ez_auth:reloadBypassCache()` → reloads `ez_auth_bypass` from MySQL

---

## 🛠️ Admin Commands

| Command | Access | Description |
| --- | --- | --- |
| `/authadmin` | Admin | Opens the full Admin Panel (Blocked Accounts, Manage Accounts, Reset Bindings, Bypass List, Security Logs). |
| `/resetauth <username>` | Admin / Console | Quick command to unblock an account and reset all PC/Discord/Rockstar/Cfx.re bindings. |

---

## ⚠️ Production Checklist

- Set `Config.DevConsoleOtpFallback = false` in `config.lua`.
- Set `ez_auth:smtp_user` and `ez_auth:smtp_pass` in `server.cfg` (never inside client files).
- Replace `Config.BypassDiscordIds` with your own owner/staff Discord IDs.
- Keep `ez_auth` running alongside `oxmysql` and `ox_lib`.

---

## 📄 License

Free to use and customize for your FiveM server.
