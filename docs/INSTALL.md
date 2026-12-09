# Installing DeltaCoop

> DeltaCoop is **experimental**. Expect bugs, and keep a backup of your saves.

## With the launcher (recommended)

**You need:** Windows 10 or 11 (64-bit), DELTARUNE from Steam, about 2 GB of free disk space.

1. **Download the launcher:**
   [`DeltaCoopLauncher.exe`](https://github.com/DeltaCoop/DeltaCoop/releases/latest/download/DeltaCoopLauncher.exe).
   It is a single file; put it anywhere (for example on the desktop) and run it.
2. **If Windows says "Windows protected your PC"**, click **More info**, then **Run anyway**. This happens
   to every new program that is not code-signed; the launcher's source code is in this repository.
3. Open **INSTALL** (bottom bar) and go through the three steps:
   1. **Your DELTARUNE.** The Steam copy is found automatically ("Found"). If it is not found, choose
      *Choose folder* and select the folder that contains `DELTARUNE.exe`.
   2. **DeltaCoop version.** The newest stable version is already selected (`[LATEST]`). You only need
      *Older versions* or *Beta versions* if your friends play one of those: everyone in one game needs the
      same version.
   3. **Install.** The button says what it will do. The launcher downloads the package, checks its signature
      and SHA-256, copies the game into its own folder (`%LOCALAPPDATA%\DeltaCoop\Game`) and applies DeltaCoop.
4. Go to **HOME** and press **PLAY**. To play together, see [Playing with friends](../README.md#playing-with-friends).

### What the launcher does and doesn't touch

- It **never changes** your Steam installation of DELTARUNE or your normal saves
  (`%LOCALAPPDATA%\DELTARUNE`).
- DeltaCoop's own copy of the game: `%LOCALAPPDATA%\DeltaCoop\Game`.
- DeltaCoop's saves: `%LOCALAPPDATA%\DELTARUNE_DeltaCoop` (backed up before every PLAY to
  `%LOCALAPPDATA%\DeltaCoop\Launcher\save_backups`).
- The launcher's data and logs: `%LOCALAPPDATA%\DeltaCoop\Launcher`.

### Updating

The launcher checks for new versions when it starts. HOME then offers *Update to …*, and INSTALL shows the
new version as `[LATEST]`. A new launcher version is offered on HOME too; it replaces itself and restarts.
Going back: CONFIG → *Rollback*, or pick an older version on INSTALL.

### Something is wrong

- **INSTALL → Verify files** checks every file of the copy and changes nothing.
- **INSTALL → Repair** puts back damaged or missing files.
- **Reinstall** (select the installed version on INSTALL) makes a fresh copy.
- Logs: CONFIG → *Open logs*. Please attach them to a [bug report](https://github.com/DeltaCoop/DeltaCoop/issues/new/choose).

### Uninstalling

INSTALL → *Uninstall* (bottom): choose what to remove (the game copy; downloaded versions and settings;
DeltaCoop's saves, which needs a second confirmation). Then delete `DeltaCoopLauncher.exe`.

## Manual installation (testers and developers)

The `DeltaCoop-<version>-package.zip` files on the Releases page are the packages the launcher downloads. They
can be installed by hand, **directly into the Steam copy** (unlike the launcher):

1. Close DELTARUNE, unzip the package anywhere, run `Install.cmd`. The original files are backed up to
   `%LOCALAPPDATA%\DeltaCoop\backups` first.
2. Start the game with `Play.cmd` (it starts the helper process and backs up your saves).
3. `Uninstall.cmd` restores the originals (Steam's *Verify integrity of game files* also works).

Guide in Russian: [`dist/README_RU.md`](../dist/README_RU.md).
