# Contributing to DeltaCoop

Thanks for wanting to help! DeltaCoop is a small fan project made by a few people in their free time.
It is experimental, so there is plenty to do, and help of every size counts.

## Ways to help

- **Play and report bugs.** Two-PC (or three/four-PC) sessions find most of the real problems. A good report
  with logs is worth a lot: see [Reporting bugs](README.md#reporting-bugs).
- **Test specific things.** Chapters 2-5, bosses, unusual party setups, LAN / direct-IP mode, slow connections.
- **Code.** GML (the mod itself, `src/game/`), C# (the helper process, `src/sidecar/`, and the patcher,
  `tools/patcher/`), Rust (the launcher, `launcher/`), Python (tools and tests, `tools/`, `tests/`).
- **Documentation and translations.** The launcher speaks English and Russian; the player guide is in Russian
  (`dist/README_RU.md`) and could use an English twin.

If you are unsure where to start, open an issue or a discussion and ask. Issues labelled
`good first issue` (when there are some) are a good entry point.

## The one hard rule: no game files

**Never commit, attach or upload DELTARUNE's files or any other copyrighted game assets**: `data.win`,
music, sounds, sprites, fonts from the game, decompiled code dumps, or save files. This includes pull
requests, issues, screenshots of code dumps, and release assets.

DeltaCoop only contains its own code. It patches each player's own copy of the game on their own PC.
`.gitignore` blocks the common file types, and the package builder refuses to build a package that
contains anything that looks like a game file, but please check what you add.

Short quotes of the game's code in a discussion (a few lines, to explain a hook) are fine; whole files
or large excerpts are not.

## Getting set up

See [For developers](README.md#for-developers) in the README:

- the mod: .NET 10 SDK, Python 3, and two DLLs from UndertaleModTool 0.9.2.0 (the exact files are listed in
  [`.github/actions/mod-deps/action.yml`](.github/actions/mod-deps/action.yml));
- the launcher: Rust stable (`launcher/README.md`);
- the game-driven tests need your own DELTARUNE (Steam). They run real game instances on one PC and never
  touch your Steam installation's files.

## Making a change

1. **Open an issue first for anything bigger than a small fix**, so we can agree on the approach. The
   cooperative systems are subtle (who decides what is in [`docs/AUTHORITY_MODEL.md`](docs/AUTHORITY_MODEL.md)),
   and a quick chat can save you a lot of work.
2. Fork, create a branch, and keep the pull request focused on one thing.
3. **Test what you changed, and say how.** The project's habit is to be exact about this: "unit-tested",
   "ran scenario `exits2` on one PC", "played 30 min between two PCs", or "not tested". Untested is fine to
   submit, as long as it is said.
4. Run the headless checks (CI runs them too):
   ```
   python tools/gml_lint.py --with-tests
   python -m unittest discover -s tests/python
   cd launcher/core && cargo test
   ```
5. Update the docs when behaviour changes (`docs/`, `CHANGELOG.md` under *Unreleased*).
6. Open the pull request and fill in the template.

### Style

- Follow the style of the code around you. GML has some sharp edges (see the notes at the top of
  `tools/gml_lint.py`), and every DeltaCoop entry point must fail safely: the game's own code must never
  stop because of DeltaCoop.
- Network protocol changes bump the protocol version (`docs/PROTOCOL.md`): versions that cannot talk to each
  other must refuse each other clearly.
- Launcher: keep the backend (`launcher/core`) free of UI code; the UI is in `launcher/app`. Keep the visual
  style (black, white pixel frames, yellow selection, the DeltaCoop Operator font). The launcher must never
  modify the user's Steam installation or real saves.

## Releases

Maintainers publish releases (see [`docs/RELEASING.md`](docs/RELEASING.md)). Updates are signed with a key
that is kept offline; pull requests never need it.

## Licence

The project has not chosen a licence for its own code yet. Until it does, please only contribute code you
are happy to have distributed as part of DeltaCoop, and say so in your pull request if you have any
condition. Third-party components keep their own licences (README, *Legal*).

## Be kind

Be respectful and patient with each other. This is a hobby project for a game we all like.
