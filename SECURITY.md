# Security

DeltaCoop runs code on players' PCs (the launcher, the helper process and a patched game), and the launcher
downloads and installs updates. If you find a way to make it do something it shouldn't, please tell us.

## Reporting a vulnerability

**Please do not open a public issue for security problems.** Use GitHub's private reporting instead:
**Security → Report a vulnerability** on this repository
([direct link](https://github.com/DeltaCoop/DeltaCoop/security/advisories/new)).

Please include what an attacker can do, the versions affected, and steps to reproduce. This is a hobby
project, so we can't promise response times, but we will take every report seriously and credit you in the
fix if you like.

## What is in scope

- **The update system:** anything that makes the launcher accept a manifest that is not signed with the
  project's key, install a file whose SHA-256 does not match the signed manifest, or download from an
  address that is not HTTPS.
- **Package handling:** a mod package that can write outside the launcher's own folders (path traversal),
  or make the launcher touch the Steam installation or the player's real DELTARUNE saves.
- **The helper process and the network protocol:** anything a remote player or a lobby can do beyond the
  game's own actions (for example running code, reading or writing files, or crashing other players' PCs).

Bugs that only let a player in your own lobby cheat or desync the game are normal bugs; please report them
as issues.

## How updates are protected

- The launcher reads one manifest (`release/manifest.json`) and its Ed25519 signature
  (`release/manifest.json.sig`). It verifies the signature with the public key built into the launcher and
  ignores the manifest if it does not verify.
- Every download must match the size and SHA-256 written in the signed manifest; otherwise it is deleted.
- The private signing key is kept offline by the maintainers. It is not on GitHub (not in the repository,
  not in Actions secrets, not in any release), so a compromised GitHub account or workflow cannot sign an
  update.
- Mod packages are checked before use (safe paths only, required files present, no game files). Nothing in
  a manifest is executed.
