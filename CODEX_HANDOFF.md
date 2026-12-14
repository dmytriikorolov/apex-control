# Apex Control handoff · 0.2.2 beta

## Start here

Build with ./Scripts/build-app.sh and test with ./Scripts/test.sh. The menu bar app owns a single keyboard. Quit any earlier build before opening a replacement. Settings and saved presets live in Application Support/Apex Control. Development builds are ad hoc signed. Check Input Monitoring again after replacing the executable.

## OLED fixed display

A single selected rotation widget previously overrode every fixed display choice. Selecting a fixed display or importing an image now pauses rotation without clearing the list. Existing settings without rotationPaused retain their prior behavior. Import leaves hardware handoff and Live display untouched. Test image replacement, resume rotation and a cold launch with a saved image.

## Reactive lighting follow-up

Preview clicks previously passed hardware=false. With app lighting enabled, the controller now queues the selected design before the USB pulse and restores the active profile on expiry. Apply reasserts direct lighting mode. The writer also reacquires direct mode after idle and timestamps each pulse on its own queue. Check the pulse-frame count separately from periodic idle writes. GG was running during diagnosis, but interference has not been established.

## Evidence and open work

The connected wired 1038:1642 advertised an eight-byte boot keyboard and a 32-byte NKRO keyboard. The baseline had 16 passing tests despite reported failures for both physical effects. The new suite adds callback deduplication, configurable pulse expiry, old lighting JSON, all presets on both layouts, OLED rotation and switch packets. With GG and the previous instance closed, the writer and the packaged app each submitted 53 Deep Ocean pulse frames without USB errors. The packaged app reported USB=true, input=needsPermission and interfaces=0. After clearing only the stale ListenEvent entry, adding the running build and reopening it, macOS granted access and the user confirmed physical Water ripple works. See README for the bounded --diagnose-lighting launch option. macOS logged a failed code requirement match for ListenEvent after an ad hoc rebuild even with the switch enabled. Avoid rebuilding during a permission check. Use a consistent Apple signing identity via APEX_SIGN_IDENTITY when available.

1. Quit the old instance normally. Run the packaged CLI probe and reactive-test with GG closed. Expect two expanding rings and then isolated fading keys. USB success alone cannot establish visibility.
2. Launch the new app. Test preview clicks without Input Monitoring, Apply & Test, then physical typing with permission. Compare interface count, receiving status and write count. Verify simultaneous keys, re-presses, modifiers, ISO keys, foreground rules, sleep, replug, pause and quit. Never record raw key events. If duplicate pulses appear, compare callback timing using aggregate counts. PressGate merges same-usage callbacks within 12 ms.
3. Check OLED rotation, media notifications, battery readings, idle blanking, permission denial and firmware menus. GIF playback is capped at 120 frames and 4 fps. CPU/RAM shows busy CPU and an estimate from active, wired and compressed pages. Music metadata depends on the player broadcasting changes.
4. Verify live switch settings with a restorable profile. Experimental group controls replace all 68 values for the chosen parameter. Confirm sensitivity and thresholds before widening ranges.

## GG coverage and priorities

| Area | Current evidence | Next work |
|---|---|---|
| RGB | Renderer and report tests | Physical verification, layered timeline, custom gradients and game events |
| OLED | Packing and rotation tests | Track progress, keyboard setting readback, activity graphs, GIF timing and higher refresh |
| Switches | Packet tests | Hardware validation, reusable game configurations, editable Rapid Tap pairs and Protection Mode |
| Bindings | Base readback and packet tests | Preserve Fn masks and firmware shortcuts, dual actuation and secondary actions |
| Macros | Local Mac editor and playback | Firmware macro format and editing |
| Profiles | Application rules, schema 7/8 backup checks | Verified restore procedure before onboard writes |
| Distribution | Local ad hoc build | Clean-install screenshots, Developer ID signing, notarization and release automation |

See README for public protocol references. Never infer support for wireless or other Apex devices from a matching product name.
