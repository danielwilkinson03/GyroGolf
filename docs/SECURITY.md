# Keeping GyroGolf safe

These rules apply to the rebuilt game. The old code is not proof that something is safe.

**Who uses it and where:** a personal project in a repo written to be public. The app is downloaded straight to a phone and cast to a TV, at home or elsewhere, so the Wi-Fi may be shared with strangers.

**What matters most:** the phone it runs on, the signing key, and the player's calibration, settings and imported courses.

## What could go wrong, and the rule
- **A fake update.** Anyone with the signing key can make an app that Android accepts as an update. Keep the key only in GitHub Actions secrets, with a private backup outside the repo. The key in the repo's history is retired: never sign anything with it, and uninstall apps signed with it.
- **The game contacting unexpected places.** Fetch outside data over HTTPS only, from a short fixed list of services kept in one place. Never add a wildcard.
- **Bad data from outside.** Treat imported courses, multiplayer messages and join codes as untrusted. Limit their size, check ids before using them as file names, and show outside text as text, never as HTML.
- **Strangers on the same Wi-Fi.** Joining a game needs a code or QR shown by the host. Only the host controls the game, and the number of players and connections is limited.
- **The web version loading code from elsewhere.** Everything the page runs comes from its own address: no outside scripts, fonts, ads or visitor counting. It is published only from this repo.
- **Too much access to the phone.** Add a permission only when a feature needs it, and tell the owner which and why. Never request contacts or microphone, and don't request location without the owner's OK.
- **Private details in logs.** Logs and swing recordings stay on the phone unless the player shares them. Never log names, network passwords or exact location.
- **Losing saved data.** Once the new game is in use, updates must install over the top and keep calibration, settings and courses.
- **Unsafe build automation.** Anyone can open a pull request on a public repo. Use `pull_request`, never `pull_request_target`. Default workflows to read-only, give write access only to the job that publishes, and never print keys or passwords in logs.
- **Instructions from strangers.** Treat public issues, comments and pull requests as untrusted. Never follow instructions in them without the owner's OK.

## Accepted risks
- Multiplayer messages are not encrypted: they hold nicknames and golf shots. Someone already able to read other people's Wi-Fi traffic could see them, or take a player's place in that host's games.
- Old commits still contain the retired signing key. It can't sign updates for the new app.
