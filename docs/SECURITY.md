# Keeping GyroGolf safe

**Who uses it and where:** a private project, installed by hand on Daniel's own phone and TV and played on home Wi-Fi. There are no accounts, payments, ads or analytics.

**What matters most:** the phone it runs on, the signing key, and the player's calibration, settings and imported courses.

## What could go wrong, and the rule
- **A fake update.** Anyone with the signing key can make an app that Android accepts as an update. Before the repo becomes public or gains a collaborator, move the key to GitHub Actions secrets and replace it (`INSTALL.md`, Signing).
- **The game contacting unexpected places.** The game page fetches outside data only through the allow-list in `shared/course.js` (`PROXY_ALLOW`) and `LocalApi.kt` (`ALLOW`). Keep it HTTPS-only, keep both lists identical, and never add a wildcard.
- **Bad data from outside.** Treat imported courses, network messages and QR links as untrusted. Check course ids against the existing pattern before using them as file names, keep the message size limits, and show outside text as text, never as HTML.
- **Another device on the Wi-Fi interfering.** Only the local game may act as host (`canHost`). Keep the player and connection limits.
- **Too much access to the phone.** Add a permission only when a feature needs it, and tell Daniel which and why. Never request location, contacts or microphone. The phone game doesn't need the camera today.
- **Swing data leaving the phone.** Recordings stay on the phone unless the player shares them.
- **Losing saved data.** Updates must install over the top and keep calibration, settings and courses.
- **Unsafe build automation.** Keep workflow permissions to `contents: write`, and never print keys or passwords in logs.

## Accepted risks
- The signing key and its passwords are in this private repo, so every build signs the same way.
- Phone-to-TV traffic on home Wi-Fi is not encrypted.
- Web debugging is on in released apps. It needs a computer the phone has already approved.
- The browser version's server has no sign-in. Run it only on a trusted home network, and stop it afterwards. <!-- verify: README also suggests a public tunnel, which exposes it to the internet while running -->
