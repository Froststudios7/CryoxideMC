<p align="center">
  <img src="branding/icon-1024.png" width="128" alt="CryoxideMC icon">
</p>

<h1 align="center">CryoxideMC</h1>

<p align="center">
  <b>Native Minecraft: Java Edition 26.3 for iPhone &amp; iPad — powered by Rust &amp; Metal.</b><br>
  <b>No JIT · No Jailbreak · 100% Free &amp; Zero Ads · Open Source</b>
</p>

<p align="center">
  <a href="https://froststudios.org">Website</a> ·
  <a href="https://github.com/Froststudios7/CryoxideMC/releases/latest">Download IPA</a> ·
  <a href="https://froststudios.org/source.json">SideStore / AltStore Source</a> ·
  <a href="https://github.com/Froststudios7/CryoxideMC/issues">Issues</a>
</p>

---

**Not an official Minecraft product. Not approved by or associated with Mojang or Microsoft.**  
CryoxideMC ships **zero** Mojang files — you sign in with your own Microsoft account that owns Minecraft: Java Edition, and the app downloads and prepares your game files directly from Mojang.

## Why CryoxideMC?

CryoxideMC runs [Horizon](https://github.com/horizon-rust/horizon) (a Rust rewrite of Minecraft: Java Edition 26.3) natively ahead-of-time on Apple silicon via Metal. Because it doesn't run a JVM during gameplay, **you never need JIT, AltJIT, StikJIT, or a jailbreak**.

### Features
- **No JIT, No Jailbreak:** Sideload once and tap to play like a normal iOS app.
- **100% Free &amp; Zero Ads:** No banners, no ad SDKs, no trackers, no paywalls.
- **Real Java 26.3 Multiplayer &amp; Singleplayer:** Join the same Java Edition 26.3 servers as PC players, or play Survival &amp; Creative worlds locally.
- **Built-in Engine Optimization Mods** (live toggles in **Mods** / **Pause → Customize**):
  - **CryoRender** *(Sodium / EntityCulling / ImmediatelyFast-style)* — GPU, cave, hidden-leaf &amp; async entity/particle culling, block-entity geometry caching, and smooth chunk upload pacing.
  - **CryoMem** *(FerriteCore-style anti-Jetsam)* — 96 MB texture cap, SDR framebuffers, automatic 30s &amp; iOS memory-warning RAM compaction, plus a 1-tap **Purge Memory Now** button with live free RAM readout.
  - **CryoDynamic** — scales 3D world resolution (75–100%) to hold 60 FPS while keeping HUD &amp; menus native sharp.
  - **CryoTick** *(Lithium-style)* — parallel world ticking and efficient frame pacing.
  - **Cool Phone Mode** — 30 FPS menus, 60 FPS cap, and lighter background threads.
- **Customizable Touch Controls &amp; Input:**
  - Drag &amp; resize every on-screen button from the Home Screen or Pause menu
  - Switch **Sneak** between **Hold** and **Toggle**
  - Dedicated **Right Click / Use** button
  - **10 selectable mouse cursor styles** for menus and title screen
  - Full Bluetooth controller and hardware keyboard &amp; mouse support
- **Floating Mod Bar:** Live **FPS**, **XYZ Coordinates**, **L|R CPS**, **Sprint/Sneak**, and **Server** HUD with a built-in Settings gear button.
- **Live Friends System:** See when friends are online, what Java server they're playing on, and join in one tap.

## Install

### Option 1: SideStore / AltStore Source (Auto-Updates)
Add this source URL in **SideStore** or **AltStore**:
```
https://froststudios.org/source.json
```
Or tap **Add to SideStore / Add to AltStore** on [froststudios.org](https://froststudios.org).

### Option 2: Direct IPA Download
1. Download `CryoxideMC.ipa` from [GitHub Releases](https://github.com/Froststudios7/CryoxideMC/releases/latest).
2. Sign &amp; install it with **SideStore**, **AltStore**, **Feather**, or **Sideloadly**.
3. Open CryoxideMC, sign in with your Microsoft account that owns Minecraft: Java Edition, and tap **Set up** (or copy a PC-prepared `26.3` folder into **On My iPhone › CryoxideMC** via the Files app).
4. Tap **Start** and play!

## Repository Layout

```text
app/                     iOS Swift/SwiftUI launcher, Touch Controls, Mod Bar, Optimization UI
horizon/apply.sh         CryoxideMC patches applied to Horizon for iPhone & Metal
horizon/files/           Engine hooks (cryoxide.rs optimization mods, touch/IME, iOS JVM setup)
horizon/cryoxide-horizon Rust static library bridged to Swift via C FFI
docs/                    Website (froststudios.org) & AltStore/SideStore source.json
friends-service/         Live Friends presence & server-join Cloudflare Worker
java-mod/                Optional PC Fabric mod for cross-platform Cryoxide Friends
scripts/                 Local macOS/Xcode build script (scripts/build-local.sh)
```

Horizon's unmodified upstream source lives on the `horizon-src` branch. GitHub Actions ([`.github/workflows/build-ipa.yml`](.github/workflows/build-ipa.yml)) checks out `horizon-src`, applies `horizon/apply.sh`, builds `CryoxideMC.ipa`, publishes a GitHub release, and updates `docs/source.json`.

## Build Locally on a Mac

Requires macOS with Xcode and Rust (`aarch64-apple-ios`):
```bash
TEAM=YOUR_APPLE_TEAM_ID ./scripts/build-local.sh
```

## Licence

- **CryoxideMC** (copyright © 2026 Frost Studios): Free software under the [GNU Affero General Public License, version 3 or later](LICENSE).
- **Horizon**: [GNU Lesser General Public License, version 3 or later](https://github.com/horizon-rust/horizon) (older parts MIT); full notices are on the `horizon-src` branch and in the app's **Settings → Licences** screen.
