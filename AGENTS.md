# Apex Control engineering guide

Read CODEX_HANDOFF.md and check git status before editing. Preserve unrelated work. Prefer Swift and system frameworks. Support macOS 14+, Swift 6 tools and Swift 5 language mode.

- Keep rendering, packet construction and Codable models in ApexKit. Keep SwiftUI and input lifecycle in ApexControl. Route device operations through HardwareWriter’s serial queue. The CLI shares the exclusive hardware lock.
- Match only wired 1038:1642. Receive keyboard events only from usage page 1, usage 6. Send controls only through vendor page 0xFFC0. Never seize keyboard input, broaden capture to other keyboards or log key data. Keep estimates aggregate and opt-in.
- Pause must close USB, stop observation and survive reconnect. Quit must release RGB and OLED. Never bypass the lock to run diagnostics.
- Validate packet sizes and ranges. Preserve unknown fields. Require complete readback before remapping and verify the result. Keep flash writes disabled until recoverable backups, checksum checks and restore tests exist.
- Preserve stored enum raw values and decode old JSON fixtures. Use monotonic time for animation. Test ANSI and ISO, denied permissions, wake and disconnect.
- Run ./Scripts/test.sh and ./Scripts/build-app.sh. Report automated checks, accepted USB reports and observed physical behavior separately. Update CODEX_HANDOFF.md and README when capabilities or evidence change.
- Keep generated apps, private configuration, credentials and personal paths out of commits.
