# Apex Control

A native macOS utility for the wired SteelSeries Apex Pro TKL Gen 3, USB `1038:1642`. It runs in the menu bar and talks directly to the keyboard's vendor HID interface.

**0.2.2 source beta** · macOS 14+ · Swift 6 · [MIT](LICENSE) · [Coverage and roadmap](CODEX_HANDOFF.md)

Apex Control is an independent project. Only the wired TKL Gen 3 is targeted. Close SteelSeries GG before testing live effects.

## Build and launch

```sh
git clone https://github.com/dmytriikorolov/apex-control.git
cd apex-control
./Scripts/build-app.sh
open "build/Apex Control.app"
```

The build script signs locally with an ad hoc signature. No Developer ID or notarized download is included. Quit any earlier copy before launching a replacement. Recheck Input Monitoring after an update. A previous build can still appear enabled even when macOS rejects the new signature. Remove the old entry and add the rebuilt app if needed. Developers with a valid Apple signing certificate can set `APEX_SIGN_IDENTITY` to the same signing identity across builds.


Open `build/Apex Control.app`, or run `./Scripts/build-app.sh` from the project directory to rebuild. The build uses Swift 6 Command Line Tools and targets macOS 14 or newer. Keep the app at a stable path after installing hooks, since their commands point to its bundled executable.

Apex Control starts in the menu bar. Click its keyboard icon and choose **Open Apex Control** to edit settings. Closing the window keeps the live OLED and RGB running. Enable **Launch at login** under Integrations to start quietly when you sign in. **Quit Apex Control** releases the live OLED and RGB overrides so the keyboard can use its onboard configuration.

## OLED

Choose a fixed widget or expand **Rotate widgets** to cycle selected views every 3–60 seconds. Choosing a fixed mode pauses rotation and keeps the selected widgets. Expand the rotation controls and click **Resume Rotation** to return to the cycle.

For a static image, turn on **Live display** and click **Choose Image…** on the OLED page. Selecting a file applies it immediately. **Show Image** returns to the saved image without reopening the file. If the keyboard is in control, resume Apex Control first. Turn off **Live display** to release the OLED.

- Show your keyboard language with agent status, custom text, a clock, calendar or active Mac profile. Override the language label per input source.
- Start a 25-minute focus session followed by a five-minute break. The timer resets when the app quits.
- Display CPU and estimated memory percentages, laptop battery, a pixel wave, or an imported image. GIFs play the first 120 frames at 4 fps.
- Now Playing listens for track changes broadcast by Spotify or Music. Availability varies by player. Typing rate is an optional estimate using counts of typing keys over the last minute divided by five.
- Enable two-second language overlays or blank the OLED after five minutes without typing or pointer movement.

Before spending time in the onboard menu, choose **Use Keyboard Controls** from the OLED page or menu bar. This hands the OLED and RGB back together and closes the app’s USB connection until you resume, even if the app stays open or the cable is reconnected. Tap the media button under the roller to back out of each menu level, then choose **Resume Apex Control**. The physical button exits the onboard menu. **Restore Dashboard** sends the current layout and status immediately and reapplies app lighting if it is enabled. While the dashboard is active the app also refreshes the frame every eight seconds, so brief firmware overlays cannot leave it stale indefinitely once the firmware menu has closed.

SteelSeries uses the number row to indicate actuation or Rapid Trigger after **SS + T**. The onboard menu and its shortcuts are described in the [Gen 3 product guide](https://downloads.steelseriescdn.com/guides/KB_apex_pro_tkl_gen3_pig_web.pdf) and [Rapid Trigger instructions](https://support.steelseries.com/hc/en-us/articles/18742108024717-How-to-activate-Rapid-Trigger).

## Lighting

Explore 19 presets including Deep Ocean, Sakura, Cyberpunk, Northern Lights, Matrix, Supernova, Midnight, Dracula, Competitive and Reading. Right-click a built-in preset to favorite it. **Share** imports or exports a lighting design as JSON. Load a design and save it under a new name to duplicate it.

Choose one to preview it, then adjust the effect, colors, or brightness before applying. **Save Preset…** stores your current effect, colors, brightness, and per-key paint under a name. **Load Preset** restores it into the editor. **Apply Lighting** saves the profile you are editing and uses it for live RGB. If another profile is linked to the foreground app, the manual choice lasts until you switch to a different app outside Apex Control.

**Water ripple** sends rings out from each pressed key. **Key fade** lights just the key you press. **Aurora** and **Comet** animate without input. With app lighting enabled, click a preview key to send a pulse to the physical keyboard as well. Unsaved effects revert to the applied profile after the last pulse expires. When disconnected, paused or using onboard lighting, clicks stay on screen. The pulse counter tracks successful USB frames while a pulse is active. If the count rises but LEDs stay still, quit SteelSeries GG and apply again. Use **Apply & Test on Keyboard** to save the draft and send a synthetic strike. Adjust background, fade duration, ripple width and speed for contrast. For physical typing, enable **Input Monitoring** from the Lighting page. Reactive lighting listens only to the Apex keyboard while an applied effect, the lighting preview or the optional typing widget needs it. It keeps temporary key positions in memory and does not save what you type. **Use Onboard Lighting** gives RGB control back to the keyboard. Local profiles can be linked to the foreground app or imported and exported as JSON.

## Enable agent status

In **Integrations**, select **Install Hook** for each agent. Codex requires a one-time review in its Hooks settings or via `/hooks`. Reload Claude Code to pick up the new settings. **Remove** deletes the hooks registered for this installation. The app preserves other hooks and keeps a backup beside each agent's config when it changes an existing file.

Hook records contain only the agent identifier, session identifier, status, and timestamp. They stay in `~/Library/Application Support/Apex Control`. If the OLED seems stuck, quit SteelSeries GG to stop competing display writes, then toggle **Live display**.

## Keyboard settings

**Experimental per-key controls** let you select a group such as WASD, assign a separate depth and enable Rapid Trigger only on that group. Each action replaces the corresponding table for all 68 switches. Sensitivity is global. These controls need physical verification.

The **Keyboard** page sends live global actuation and Rapid Trigger settings, toggles existing Rapid Tap pairs, and remaps ordinary keys in the base layer after a complete readback. A remap preserves every other binding, then reads back the result. Reload an onboard profile to return to its stored settings.

## Configurations and macros

In **Profiles**, choose an onboard slot and click **Read Slot**. Supported configurations show their device name and can be backed up as a checksum-verified binary image. Use the keyboard’s **Profiles** menu to switch onboard slots. The named Mac profiles below it store RGB and foreground-app rules.

In **Macros**, record a sequence, adjust or remove strokes, and save it to a Ctrl+Option+1–9 shortcut. **Enable Playback** requests macOS permission. Saved shortcuts play on the Mac in the foreground app. For a firmware macro using the keyboard alone, pause Apex Control and use on-the-fly recording from the Gen 3 product guide.

## Physical keys do not trigger a ripple

If the preview works, check **Lighting → Reactive input**. The app can send RGB frames over USB even when macOS blocks keyboard input. Under **System Settings → Privacy & Security → Input Monitoring**, enable the exact copy of Apex Control you launch. If a rebuilt app still reports missing permission, remove its old entry and add the current app. Quit and reopen when prompted. Select Deep Ocean and apply it. Physical presses should change the status to receiving and increase the pulse-frame count.

For a two-minute check, quit the app and run the following from the project directory with a reactive effect already applied.

```sh
open -g --stdout "$PWD/build/lighting-check.log" "$PWD/build/Apex Control.app" --args --diagnose-lighting
```

This sends one synthetic pulse and writes periodic connection, permission, interface and frame counts to `build/lighting-check.log`. No key identities are included. A rising pulse count on startup verifies USB transfers. Check for `input=receivingKeys` after physically pressing a key.

## Diagnostics

Quit Apex Control before running exclusive hardware diagnostics from its bundle.

```sh
cli="build/Apex Control.app/Contents/MacOS/apexctl"
"$cli" probe
"$cli" oled-test
"$cli" oled-release
"$cli" lighting-test
"$cli" reactive-test
```

An accepted report confirms the HID transfer. The visible result must be checked on the keyboard itself. If opening the vendor interface is denied, check **System Settings → Privacy & Security → Input Monitoring** for the app. The keyboard language indicator uses the system input source and does not record keystrokes.

## Current coverage

The app implements live OLED and lighting, local profiles and macros, onboard profile read and backup, and agent connectors. The live settings reports follow the published wired Gen 3 protocol. The base-layer binding read works on the attached keyboard, which reports firmware 1.17.7. Settings writes and physical behavior still need testing. Rapid Tap pair editing, Protection Mode, dual actuation and Fn layers, firmware macro editing, and onboard writes remain pending. Onboard backup uses the publicly documented [Gen 3 profile protocol](https://github.com/Rikearon/apex-control/blob/master/docs/PROTOCOL.md); unsupported reads display an error. The backup reader supports schema 7 and schema 8, each with its own checksum boundary.

The report framing was informed by public [wired Gen 3 protocol notes](https://github.com/SilasDaSilva/apex-pro-tkl-gen3-linux/blob/main/docs/PROTOCOL.md) and checked against the attached keyboard's HID descriptor.

Run the automated checks with `./Scripts/test.sh`.
