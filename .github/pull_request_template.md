## What this changes

<!-- One or two sentences. Link the issue if there is one: "Fixes #123". -->

## How it was tested

<!-- Be exact: "unit tests", "scenario exits2 on one PC", "played 30 min between two PCs", or "not tested".
     Untested changes are welcome; just say so. -->

## Checklist

- [ ] No DELTARUNE game files or other copyrighted game assets are added (data.win, music, sprites, code dumps, saves).
- [ ] Headless checks pass locally, or I explain why not (`tools/gml_lint.py --with-tests`, `tests/python`, `cargo test` in `launcher/core`).
- [ ] Docs / `CHANGELOG.md` updated if behaviour changed.
- [ ] If the network protocol changed: protocol version bumped (`docs/PROTOCOL.md`).
