<p align="center">
  <img src="assets/app.png" width="96" alt="XAMPP Apache Monitor icon" />
</p>

<h1 align="center">XAMPP Apache Controller &amp; Live Tray Monitor</h1>

<p align="center">
  A lightweight, zero-dependency Windows desktop utility for controlling (<code>Start</code>, <code>Stop</code>, <code>Restart</code>) and monitoring the XAMPP Apache service (<code>httpd.exe</code>) in real time via a compact dark-mode panel and the <strong>Windows System Tray</strong>.
</p>

---

## Why Use This Tool? (Performance & Monitoring Efficiency)

The standard **XAMPP Control Panel** (`xampp-control.exe`) initializes and continuously checks multiple services (Apache, MySQL, FileZilla, Mercury, Tomcat), port states, and log viewers. On lower-spec laptops, older machines, or resource-constrained development environments, keeping the full control panel open can feel sluggish and consume unnecessary system resources — especially when you **only need Apache**.

**XAMPP Apache Controller & Live Tray Monitor** solves this by focusing exclusively on fast, low-overhead Apache management:

- **Focused Single-Service Scope**: Monitors only `httpd.exe` on a lightweight `1.5s` timer (`$timer.Interval = 1500`) instead of polling every XAMPP module.
- **Minimal Resource Footprint**: Built purely with native **Windows PowerShell WinForms** and **.NET Framework** — zero Electron, zero Node.js, and zero third-party runtimes.
- **Always-Visible Tray Status**: A dynamic, color-coded System Tray icon (Green = *Running*, Red = *Stopped*, Amber = *Starting/Stopping*) lets you check server health at a glance without keeping a heavy control panel window open.
- **Instant One-Click Control**: Start, Stop, Restart, or open `http://localhost` directly from the System Tray context menu or compact `360 × 248` dark-mode panel.
- **Direct Process Control & Automatic Stale PID Cleanup**: Launches `httpd.exe` silently in the background, removes stale `httpd.pid` files automatically, and prompts for UAC elevation only when stopping an elevated Apache process.
- **Zero-Dependency Native Installer**: Ships with a lightweight per-user Windows Setup `.exe` (no Administrator privileges required) plus a Portable `.zip` option.

### Comparison: XAMPP Control Panel vs. XAMPP Apache Monitor

| Aspect | Full XAMPP Control Panel | XAMPP Apache Monitor |
| --- | --- | --- |
| **Monitored Services** | Apache, MySQL, FileZilla, Mercury, Tomcat | Apache (`httpd.exe`) only |
| **Runtime & Overhead** | Heavy multi-module control UI & status checks | Lightweight native PowerShell WinForms + .NET |
| **Everyday Monitoring** | Requires keeping the full control window open/accessible | Live color-coded icon directly in Windows System Tray |
| **Stale `httpd.pid` Handling** | Often requires manual cleanup on crash | Automatically removed when Apache is stopped |
| **Window Footprint** | Large multi-service dashboard | Compact `360 × 248` frameless dark-mode panel (`hide-to-tray`) |
| **Installer Size & Privileges** | Full XAMPP suite | Small per-user Setup `.exe` (no UAC needed to install) |

---

## Key Features

- **Direct Apache Control (`httpd.exe`)**: `Start`, `Stop`, and `Restart` XAMPP Apache silently in the background (`-WindowStyle Hidden`) with automatic cleanup of stale `httpd.pid` files.
- **Safe Stop with UAC Escalation**: Stops any running Windows service prefixed with `Apache*` and terminates the `httpd.exe` process tree via `taskkill.exe /F /T`. If Apache refuses to stop because it was started as Administrator, a confirmation dialog lets you retry with UAC elevation (`-Verb RunAs`).
- **Real-Time Monitoring**: Polls process status every `1.5` seconds (`$timer.Interval = 1500`) and displays the live state (`RUNNING`, `STOPPED`, `STARTING`, `STOPPING`), `PID`, and *uptime* (`HH:MM:SS`).
- **Startup Failure Detection**: Captures the exit code if `httpd.exe` terminates immediately or exceeds the `10`-second timeout (`$actionTimeout = 10`), prompting you to check for port `80`/`443` conflicts or `error.log`.
- **Windows System Tray Integration**: Dynamic tray icon colors (Green = *Running*, Red = *Stopped*, Amber = *Starting/Stopping*). Left-click toggles the control panel; right-click opens a full context menu.
- **Compact Dark-Mode UI**: Frameless `360 × 248` window with a draggable header bar, branded app icon, Windows 11 rounded corners via `dwmapi.dll`, `PIN` (*Always on Top*) toggle, *hide-to-tray* minimize/close behavior, and quick `Open localhost` link.
- **Single-Instance Protection**: Uses the `Local\XamppApacheMonitorMutex` mutex to prevent multiple monitor instances from running simultaneously.
- **Silent Launch (No Console Flash)**: Runs without popping up a visible console window via either the native `ApacheMonitor.exe` launcher or `ApacheControl.vbs`.

---

## Requirements

- **OS**: Windows 10 / Windows 11
- **PowerShell**: Windows PowerShell 5.1+ with .NET `System.Windows.Forms` and `System.Drawing` (built into Windows)
- **.NET Framework 4.x**: Built into Windows (used by the native `ApacheMonitor.exe` launcher and for building the installer via `csc.exe`)
- **Windows Script Host**: `wscript.exe` (built into Windows, only needed for `ApacheControl.vbs`)
- **XAMPP**: Installed on the machine (default path: `C:\xampp`)

---

## Project Structure

| File / Folder | Description |
| --- | --- |
| `ApacheControl.vbs` | VBScript launcher that runs `ApacheMonitor.ps1` hidden (`-WindowStyle Hidden`, `-STA`, `-ExecutionPolicy Bypass`). |
| `ApacheMonitor.ps1` | Main WinForms GUI, real-time status monitor, Apache process controller, and System Tray icon. Supports optional `config.json`. |
| `assets/` | Application icon assets: `app.png` (512×512 transparent) and `app.ico` (multi-resolution `16`–`256`). |
| `src/` | Native .NET (C#) sources: `ApacheMonitorLauncher.cs` (`.exe` launcher), `Installer.cs` (dark-mode setup wizard), and `Uninstaller.cs` (dark-mode uninstaller). |
| `scripts/Convert-PngToIco.ps1` | Utility script to convert PNG/JPG artwork into rounded-corner transparent `app.png` and multi-size `app.ico`. |
| `build.ps1` | Automated build script using Windows' built-in `csc.exe` to generate the Setup `.exe` and Portable `.zip` in `dist/`. |
| `.gitignore` | Ignores generated `build/` and `dist/` directories. |
| `LICENSE` | MIT License. |
| `README.md` | Usage, installation, build, and configuration documentation. |

---

## Installation & Usage

Choose the installation method that best fits your workflow:

### Option A: Windows Installer (Recommended)

#### Step 1: Get or Build the Installer (`.exe`)

- **From Releases:** Download `XAMPPApacheMonitor-Setup-1.0.0.exe` from the repository's **Releases** page (if published).
- **Build Locally (no external tools needed):**
  ```powershell
  git clone https://github.com/leonferdian/apache_controller.git
  cd apache_controller
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
  ```
  The compiled installer will be created at **`dist\XAMPPApacheMonitor-Setup-1.0.0.exe`**.

> **Note:** Look inside the **`dist\`** folder for the `.exe` installer. The `.cs` files inside `src\` (`Installer.cs`, `Uninstaller.cs`, `ApacheMonitorLauncher.cs`) are C# source code, not runnable installers.

#### Step 2: Run the Dark-Mode Setup Wizard

1. Open the **`dist\`** folder (or your Downloads folder) and double-click **`XAMPPApacheMonitor-Setup-1.0.0.exe`**.
   - *If Windows SmartScreen appears* (common for unsigned open-source builds), click **More info** → **Run anyway**.
2. Confirm or browse the **Install Location** (default: `%LocalAppData%\Programs\XAMPP Apache Monitor`). This is a **per-user** install and does **not** require Administrator/UAC privileges.
3. Confirm or browse your **XAMPP Directory** (default: `C:\xampp`). The setup wizard automatically checks whether `apache\bin\httpd.exe` exists there.
4. Select your preferred options:
   - *Create Start Menu shortcut*
   - *Create Desktop shortcut*
   - *Start automatically with Windows*
   - *Launch XAMPP Apache Monitor after setup*
5. Click **Install**, then click **Finish**.

#### Step 3: Open & Use the App

Launch **XAMPP Apache Monitor** from the **Start Menu**, the **Desktop shortcut**, or reopen the panel anytime by clicking the status icon inside the Windows **System Tray** (`^` *hidden icons* area).

#### Silent / Unattended Install (CLI)

```powershell
.\dist\XAMPPApacheMonitor-Setup-1.0.0.exe /S
```

Example with custom options:

```powershell
.\dist\XAMPPApacheMonitor-Setup-1.0.0.exe /S --xampp-dir="C:\xampp" --autostart
```

| Flag | Description |
| --- | --- |
| `/S` or `--silent` | Run the installer silently without showing the wizard UI. |
| `--install-dir="<path>"` | Override the default per-user installation directory. |
| `--xampp-dir="<path>"` | Set the XAMPP root folder written to `config.json`. |
| `--no-desktop` | Skip creating the Desktop shortcut. |
| `--no-startmenu` | Skip creating the Start Menu shortcuts. |
| `--autostart` | Enable automatic launch on Windows login (`HKCU\...\Run`). |
| `--no-launch` | Do not launch the app automatically after setup finishes. |

#### Upgrading & Uninstalling

- **Upgrading:** Simply run a newer `XAMPPApacheMonitor-Setup-<version>.exe`. It closes the running monitor instance safely and preserves custom `serviceUrl` and `actionTimeout` values from your existing `config.json`.
- **Uninstalling:** Open **Windows Settings → Apps → Installed apps**, find **XAMPP Apache Monitor**, and click **Uninstall** (or use the *Uninstall XAMPP Apache Monitor* shortcut in the Start Menu). Uninstalling removes only the monitor app and **never** affects `httpd.exe` or your XAMPP directory.

### Option B: Portable Package

1. Extract **`dist\XAMPPApacheMonitor-Portable-1.0.0.zip`** to any folder.
2. Double-click **`ApacheMonitor.exe`** to launch the app (no installation or registry entries created).

### Option C: Run Directly from Source (No Build Needed)

#### 1. Clone the Repository

```powershell
git clone https://github.com/leonferdian/apache_controller.git
cd apache_controller
```

#### 2. Launch the App

**Recommended (no console window):**
Double-click `ApacheControl.vbs`.

**Alternative via PowerShell:**

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File ".\ApacheMonitor.ps1"
```

#### 3. Optional: Auto-Start with Windows

1. Press `Win + R`, type `shell:startup`, and press **Enter**.
2. Create a shortcut to `ApacheControl.vbs` (or `ApacheMonitor.exe`) inside that Startup folder.

---

## Building the Installer & Portable Package

No Inno Setup, NSIS, or external dependencies required — the build uses the `csc.exe` (.NET Framework 4.x) compiler built into Windows:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
```

Build outputs are created in `dist/`:
- `dist\XAMPPApacheMonitor-Setup-1.0.0.exe` (Dark-mode Setup wizard + Uninstaller + `app.ico`)
- `dist\XAMPPApacheMonitor-Portable-1.0.0.zip` (Standalone portable archive)

To build with a custom version number:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build.ps1 -Version 1.1.0
```

---

## Configuration

The app reads an optional **`config.json`** file located next to `ApacheMonitor.ps1` (created automatically by the installer). If `config.json` is not present, the built-in defaults in `ApacheMonitor.ps1` are used:

```json
{
  "xamppPath": "C:\\xampp",
  "serviceUrl": "http://localhost",
  "actionTimeout": 10
}
```

| Key / Variable | Default Value | Description |
| --- | --- | --- |
| `xamppPath` / `$xamppPath` | `"C:\xampp"` | Root directory of your XAMPP installation. |
| `$httpdExe` | `C:\xampp\apache\bin\httpd.exe` | Path to the Apache executable (derived from `$xamppPath`). |
| `$pidFile` | `C:\xampp\apache\logs\httpd.pid` | Apache PID file cleaned up when stale (derived from `$xamppPath`). |
| `$errorLog` | `C:\xampp\apache\logs\error.log` | Apache error log path referenced on startup failures. |
| `serviceUrl` / `$serviceUrl` | `"http://localhost"` | URL opened by the `Open localhost` link and tray menu item. |
| `actionTimeout` / `$actionTimeout` | `10` | Timeout in seconds before a startup warning notification is shown. |

---

## UI & System Tray Controls

### Main Window Controls

| Element | Action |
| --- | --- |
| **Header Bar** | Click and drag to reposition the window. |
| **`PIN`** | Toggle *Always on Top* mode. |
| **`–` (Minimize)** | Hide the window to the System Tray (*hidden icons* area). |
| **`×` (Close)** | Hide the window to the System Tray without stopping the monitor. |
| **`Start`** | Start `httpd.exe` (enabled when *Stopped*). |
| **`Stop`** | Stop the Apache service/process (enabled when *Running*). |
| **`Restart`** | Stop and restart Apache (enabled when *Running*). |
| **`Open localhost`** | Open `$serviceUrl` (`http://localhost`) in your default browser. |
| **`Exit App`** | Close the monitor application completely. |

### System Tray

- **Left-Click**: Show or hide the control panel (*toggle*).
- **Right-Click**: Open the context menu with:
  - `Open Control Panel`
  - `Status: ...` (live state and PID when running)
  - `Start Apache` / `Stop Apache` / `Restart Apache`
  - `Open localhost`
  - `Exit Monitor`

> **Note:** Selecting **`Exit App`** or **`Exit Monitor`** only closes the monitor application and does **not** stop a running Apache service.

---

## Troubleshooting

- **`Apache executable not found`**
  Make sure XAMPP is installed. If it is not in `C:\xampp`, update `xamppPath` in `config.json` (or `$xamppPath` at the top of `ApacheMonitor.ps1`).
- **`Apache exited immediately` or `Apache failed to start`**
  Check whether port `80` or `443` is already used by another application, and inspect `C:\xampp\apache\logs\error.log` for details.
- **`Could not stop Apache normally`**
  Apache may have been started with Administrator privileges. Click **Yes** on the dialog and approve the UAC prompt to stop it with elevation.
- **`Apache Monitor is already running`**
  An instance is already running in the background. Click the up arrow (`^`) in the System Tray (*hidden icons*) and click the Apache Monitor status icon (green/red/amber circle) to reopen the panel.

---

## License

This project is released under the **MIT License** — see [LICENSE](LICENSE) for details.

Copyright (c) 2026 leon ferdian
