# Keeping GyroGolf safe

These rules apply to the rebuilt game. The old code is not proof that something is safe.

**Who uses it and where:** a private project. Daniel downloads the app straight to his phone and casts it to a TV, at home or elsewhere, so the Wi-Fi may not be his.

**What matters most:** the phone it runs on, the signing key, and the player's calibration, settings and imported courses.

## What could go wrong, and the rule
- **A fake update.** Anyone with the signing key can make an app that Android accepts as an update. Before the repo becomes public or gains a collaborator, move the key to GitHub Actions secrets and replace it.
- **The game contacting unexpected places.** Fetch outside data over HTTPS only, from a short fixed list of services kept in one place. Never add a wildcard.
- **Bad data from outside.** Treat imported courses, multiplayer messages and join codes as untrusted. Limit their size, check ids before using them as file names, and show outside text as text, never as HTML.
- **Strangers on the same Wi-Fi.** Joining a game needs a code or QR shown by the host. Only the host controls the game, and the number of players and connections is limited.
- **Too much access to the phone.** Add a permission only when a feature needs it, and tell Daniel which and why. Never request contacts or microphone, and don't request location without his OK.
- **Private details in logs.** Logs and swing recordings stay on the phone unless the player shares them. Never log names, network passwords or exact location.
- **Losing saved data.** Once the new game is in use, updates must install over the top and keep calibration, settings and courses.
- **Unsafe build automation.** Give workflows only the permissions they use, and never print keys or passwords in logs.

## Accepted risks
- The signing key and its passwords are in this private repo, so every build signs the same way.
