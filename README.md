# Darter

**Shortcuts for Adobe Lightroom Classic.** Adjust Develop sliders with paired
keys or hold one key and scroll. Open tools and apply presets from the keyboard.

Darter is an independent, open-source project built with Adobe’s public Lightroom SDK.

Requires **Lightroom Classic** and an **Apple silicon Mac running macOS 13 or later**
for the downloadable build.

---

## What it does

| | |
|---|---|
| **Sliders** | Press paired keys or hold one key and scroll to adjust a Develop slider. Hold a modifier for finer or coarser steps. |
| **Tools** | One key each for Crop, Auto Straighten, Rotate Crop Aspect, Reset Crop, White Balance picker, Remove, Masking. |
| **Presets** | Assign any Develop preset to ⌘1–⌘0 and apply it instantly. |
| **Profiles** | Bundled starter layouts, plus import/export so you can back up or share a setup. |

### Slider modes

Choose one mode in **Settings → Sliders**. Each mode remembers its own keys
and step sizes. Both share modifier settings. Tool and preset shortcuts work in either mode.

- **Dual Key Mode** is the default. Press one key to decrease and another to increase.
- **Mouse Wheel Mode** uses one key per slider. For example, hold **Q** and roll
  the wheel up to warm the photo or down to cool it. You can also scroll on a
  trackpad, drag horizontally over the photo, or press arrow keys while
  holding the slider key. Right and Up increase, Left and Down decrease.
  The toast shows the slider’s value and position in its range.
  Middle-click while holding the key to reset just that slider.
  Release the key to resume normal scrolling. A quick tap without
  scrolling invokes Lightroom’s usual shortcut.

In Mouse Wheel Mode, tune wheel and trackpad sensitivity separately or
reverse the direction for both. Devices reporting precise pixel scrolling
use the trackpad setting. Update both the app and plug-in for live values
and reset support.

Hold **/** to see your shortcuts. Change the guide key in **Settings → Tools**.
Use **Settings → Overlays** to show or hide the toast and adjust its height,
size and background opacity.

In Masking, select a mask to adjust it with either mode. The toast labels
local values with **Mask**. Vibrance and crop adjustments are unavailable
while masking. Close Masking to adjust the whole photo.

Hold **G** in Mouse Wheel Mode to zoom the crop around its current center.
The step is a percentage of the largest crop that fits at that center and
aspect ratio. Middle-click to return to that largest frame.

Release the **Zoom Crop** or **Crop Angle** key after adjusting to confirm the crop. In either
mode, tap **Crop** (Tab by default) to leave it open, or hold it while cropping
and release to confirm.

### Default shortcuts

| Slider | Decrease | Increase | Hold Key | Step |
|---|---|---|---|---|
| Temperature | Q | W | Q | 100 |
| Tint | A | S | A | 3 |
| Exposure | E | R | E | 0.1 |
| Contrast | D | F | D | 10 |
| Highlights | Z | X | Z | 10 |
| Shadows | C | V | C | 10 |
| Saturation | B | N | B | 10 |
| Crop Angle | - | = | - | 0.5 |
| Zoom Crop | Unbound | Unbound | G | 5 |
| Whites, Blacks, Vibrance, Texture, Clarity, Dehaze | Unbound | Unbound | Unbound | 10 |

| Tool | Key |
|---|---|
| Shortcut Guide | Hold / |
| Crop | Tab |
| Auto Straighten | L |
| Rotate Crop Aspect | ⇧Tab |
| White Balance Picker | I |
| Info Overlay | ⇧I |
| Reset Crop / Remove / Masking | unbound — set your own |

Hold **Option** for a smaller step (×0.5), **Shift** for a larger one (×2.5) —
both modifiers are configurable, including turning them off so combinations like
Option+S stay available to other apps. **Shift+Esc** toggles everything on/off.

---

## Install

Grab the latest zip from [Releases](../../releases), or
[build it yourself](#build-from-source).

### 1. Install the Lightroom plugin

1. Lightroom Classic → **File → Plug-in Manager → Add**
2. Select `Darter.lrdevplugin`
3. **Done**

Keep that folder somewhere permanent — Lightroom loads it from wherever it sits,
so don't leave it in Downloads or the Trash.

### 2. Install the app (and get past Gatekeeper)

Drag `Darter.app` into your Applications folder.

Release builds are signed with a self-signed certificate but **not notarized by
Apple** — notarization requires a paid Apple Developer account. macOS will
therefore refuse to open it the first time. To allow it:

1. Double-click `Darter.app`. macOS blocks it — dismiss the warning.
2. Open **System Settings → Privacy & Security**.
3. Scroll to **Security**. You'll see *"Darter.app was blocked to protect your Mac."*
4. Click **Open Anyway** and confirm with Touch ID or your password.
5. Click **Open** on the final dialog.

One-time only; it opens normally afterwards.

<details>
<summary>Alternatives if that doesn't work</summary>

On **older macOS**, right-click (or Control-click) the app → **Open** → **Open**.
Newer macOS removed that bypass, which is why the System Settings route above is
the reliable one.

If the app was downloaded through a browser it carries a quarantine flag, which
you can clear directly:

```bash
xattr -d com.apple.quarantine /Applications/Darter.app
```

Or avoid Gatekeeper entirely by [building from source](#build-from-source) —
a locally built app isn't quarantined.
</details>

### 3. Grant Accessibility permission

Darter needs **Accessibility** to see key presses while Lightroom is frontmost.
This is required for any global-shortcut app, and it's the only permission used.

macOS should prompt on first launch. If not:
**System Settings → Privacy & Security → Accessibility → +** → select Darter → toggle **on**.

> Input Monitoring is *not* required. An active `CGEventTap` and the Accessibility
> API are both gated on Accessibility alone.

### 4. Try it

Open a photo in the **Develop** module and press **Q** or **W** — Temperature
should move. Configure everything from the menu bar icon → **Settings**.

---

## Build from source

No Xcode project needed — it's a Swift package.

```bash
git clone https://github.com/af1/darter.git
cd darter/mac-app
./scripts/build-app.sh
open Darter.app
```

That produces `mac-app/Darter.app`. Because you built it locally it has no
quarantine flag, so Gatekeeper won't block it.

To install the build in Applications, quit Darter and run `./scripts/install-app.sh`.
The installer refuses to replace a newer release with an older one.

Then install the plugin from `lightroom-plugin/Darter.lrdevplugin` as described
above.

### Stable code signing (optional but recommended)

`build-app.sh` falls back to ad-hoc signing, which re-hashes the binary on every
build — macOS then treats each rebuild as a new app and **drops your Accessibility
grant**. Creating a local self-signed identity keeps that grant stable:

```bash
mkdir -p mac-app/signing && cd mac-app/signing

openssl req -x509 -newkey rsa:2048 -keyout darter-dev.key -out darter-dev.crt \
  -days 3650 -nodes -subj "/CN=Darter Local Dev" \
  -addext "extendedKeyUsage=critical,codeSigning" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "basicConstraints=critical,CA:false"

openssl pkcs12 -export -out darter-dev.p12 -inkey darter-dev.key \
  -in darter-dev.crt -passout pass:darter -legacy

security import darter-dev.p12 -k ~/Library/Keychains/login.keychain-db \
  -P darter -T /usr/bin/codesign -T /usr/bin/security
security add-trusted-cert -d -r trustRoot -p codeSign \
  -k ~/Library/Keychains/login.keychain-db darter-dev.crt
```

`build-app.sh` picks the identity up automatically on the next build.

> The `-legacy` flag matters: OpenSSL 3.x's default PKCS#12 encryption isn't
> compatible with macOS's importer and fails with "MAC verification failed".

`scripts/make-share.sh` builds a distributable zip (app + plugin + install
instructions) named from the app's version.

---

## How it works

Two cooperating pieces:

**`lightroom-plugin/Darter.lrdevplugin`** registers as a Lightroom `URLHandler`.
Lightroom is already the system handler for `lightroom://` URLs, so the plugin
receives requests addressed to its own toolkit identifier and applies them with
`LrDevelopController`. One-time install, no per-session setup.

**`mac-app`** is a SwiftUI menu bar app. It installs a global `CGEventTap`,
matches key presses against your config, and fires the matching `lightroom://`
URL — fire-and-forget, no socket or persistent connection to manage.

A couple of actions have no SDK hook at all (the crop panel's *Auto* straighten
button, and rotate-crop-aspect). Those are driven through the Accessibility API
or by synthesizing Lightroom's own native shortcut, guarded so they only fire in
the right context.

### Notes on behavior

- Shortcuts only fire while Lightroom Classic is frontmost, and are suppressed
  while a text field — or a launcher overlay like Raycast or Spotlight — has
  keyboard focus.
- Holding an arrow key in Lightroom can keep scrolling after you release; that's
  Lightroom queueing photos faster than it renders them, not Darter. **Settings →
  Tools → Photo Navigation** offers a *Paced* mode that bounds it, and building
  Standard-Sized Previews reduces it at the source.

---

## Contributing

Issues and pull requests welcome. The Lua plugin side is small and readable;
the Swift side is a standard SwiftUI + AppKit menu bar app with no dependencies.

## License

[MIT](LICENSE) — use it, fork it, modify it, share it. Provided as-is, with no
warranty and no support.

Lightroom, Lightroom Classic, and Adobe are trademarks of Adobe Inc.
Darter is independent and unaffiliated with Adobe.
