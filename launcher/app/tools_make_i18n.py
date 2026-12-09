# Generates src/i18n/en.json and src/i18n/ru.json (kept as one table so both languages stay in sync).
import json, os

T = {
 "app.disclaimer": ("Unofficial fan project. Not affiliated with Toby Fox or 8-4.", "Неофициальный фанатский проект. Не связан с Toby Fox и 8-4."),
 "backend.steam": ("Steam", "Steam"),
 "backend.udp": ("LAN / IP", "LAN / IP"),
 "channel.dev": ("BETA", "БЕТА"),
 "channel.stable": ("STABLE", "СТАБИЛЬНЫЙ"),
 "common.cancel": ("Cancel", "Отмена"),
 "common.none": ("—", "—"),

 "nav.home": ("HOME", "ГЛАВНАЯ"),
 "nav.install": ("INSTALL", "УСТАНОВКА"),
 "nav.multiplayer": ("MULTIPLAYER", "МУЛЬТИПЛЕЕР"),
 "nav.news": ("NEWS", "НОВОСТИ"),
 "nav.credits": ("CREDITS", "АВТОРЫ"),
 "nav.settings": ("CONFIG", "НАСТРОЙКИ"),

 "side.tag": ("LAUNCHER", "ЛАУНЧЕР"),
 "side.menu": ("MENU", "МЕНЮ"),
 "side.steamOn": ("Steam is running", "Steam запущен"),
 "side.steamOff": ("Steam is not running", "Steam не запущен"),
 "side.installed": ("DeltaCoop {v} installed", "DeltaCoop {v} установлен"),
 "side.notInstalled": ("Not installed", "Не установлен"),

 "op.install": ("Installing", "Установка"),
 "op.repair": ("Repairing", "Восстановление"),
 "op.verify": ("Checking files", "Проверка файлов"),
 "op.update": ("Updating DeltaCoop", "Обновление DeltaCoop"),
 "op.rollback": ("Going back", "Откат версии"),
 "op.launcherUpdate": ("Updating the launcher", "Обновление лаунчера"),
 "op.uninstall": ("Removing", "Удаление"),
 "op.import": ("Importing package", "Импорт пакета"),
 "op.launch": ("Starting", "Запуск"),

 "stage.start": ("Preparing", "Подготовка"),
 "stage.originals": ("Reading the original game files", "Чтение оригинальных файлов игры"),
 "stage.copy": ("Copying the game", "Копирование игры"),
 "stage.patch": ("Applying DeltaCoop", "Установка DeltaCoop"),
 "stage.verify": ("Checking files", "Проверка файлов"),
 "stage.finish": ("Finishing", "Завершение"),
 "stage.done": ("Done", "Готово"),
 "stage.download": ("Downloading", "Загрузка"),
 "stage.unpack": ("Unpacking", "Распаковка"),

 "home.eyebrow": ("A CO-OP MOD FOR DELTARUNE", "КООП-МОД ДЛЯ DELTARUNE"),
 "home.tagline": ("Play DELTARUNE together. Every player runs their own game, and DeltaCoop keeps your worlds in step.", "Играйте в DELTARUNE вместе. У каждого игрока своя игра, а DeltaCoop держит ваши миры в одном ритме."),
 "home.play": ("PLAY", "ИГРАТЬ"),
 "home.running": ("RUNNING", "ИДЁТ ИГРА"),
 "home.installCta": ("INSTALL DELTACOOP", "УСТАНОВИТЬ DELTACOOP"),
 "home.ready": ("Ready to play", "Всё готово к игре"),
 "home.notInstalled": ("DeltaCoop is not installed yet", "DeltaCoop ещё не установлен"),
 "home.runningHint": ("DeltaCoop is running. Choose Multiplayer in the chapter select.", "DeltaCoop запущен. В меню выбора главы выберите Multiplayer."),
 "home.helperStopped": ("The DeltaCoop helper stopped. Multiplayer needs a restart.", "Помощник DeltaCoop остановился. Для мультиплеера перезапустите игру."),
 "home.unofficial": ("UNOFFICIAL FAN PROJECT", "НЕОФИЦИАЛЬНЫЙ ФАН-ПРОЕКТ"),
 "home.latest": ("LATEST NEWS", "ПОСЛЕДНИЕ НОВОСТИ"),
 "home.allNews": ("All news", "Все новости"),
 "home.quick": ("Quick actions", "Быстрые действия"),
 "home.connection": ("Connection", "Соединение"),

 "tile.install": ("INSTALLATION", "УСТАНОВКА"),
 "tile.notInstalled": ("Not installed", "Не установлен"),
 "tile.notInstalledSub": ("Open Installation to set it up", "Откройте «Установку», чтобы начать"),
 "tile.files": ("{n} files verified at install", "{n} файлов проверено при установке"),
 "tile.updates": ("UPDATES", "ОБНОВЛЕНИЯ"),
 "tile.updOff": ("Not set up", "Не настроены"),
 "tile.updOffSub": ("This build has no update source", "В этой сборке нет источника обновлений"),
 "tile.updAvail": ("Update available", "Есть обновление"),
 "tile.updOk": ("Up to date", "Всё обновлено"),
 "tile.updOkSub": ("Checked this session", "Проверено в этом сеансе"),
 "tile.updErr": ("Check failed", "Проверка не удалась"),
 "tile.updErrSub": ("See News for details", "Подробности — в «Новостях»"),
 "tile.updUnknown": ("Not checked", "Не проверялись"),
 "tile.updUnknownSub": ("Use Check for updates", "Нажмите «Проверить обновления»"),
 "tile.channel": ("CHANNEL", "КАНАЛ"),
 "tile.stableSub": ("Tested public builds", "Проверенные публичные сборки"),
 "tile.devSub": ("Builds for testers", "Сборки для тестеров"),
 "tile.steam": ("STEAM", "STEAM"),
 "tile.steamOn": ("Client running", "Клиент запущен"),
 "tile.steamOff": ("Client not running", "Клиент не запущен"),
 "tile.modeSteam": ("Mode: Steam lobbies", "Режим: лобби Steam"),
 "tile.modeUdp": ("Mode: LAN / direct IP", "Режим: LAN / прямой IP"),

 "upd.check": ("Check for updates", "Проверить обновления"),
 "upd.checking": ("Checking...", "Проверка..."),
 "upd.modAvail": ("DeltaCoop {v} is available.", "Доступна DeltaCoop {v}."),
 "upd.modDownload": ("DeltaCoop {v} can be downloaded.", "Можно загрузить DeltaCoop {v}."),
 "upd.install": ("Update", "Обновить"),
 "upd.download": ("Download", "Загрузить"),
 "upd.needsLauncher": ("DeltaCoop {v} needs launcher {l} or newer. Update the launcher first.", "Для DeltaCoop {v} нужен лаунчер {l} или новее. Сначала обновите лаунчер."),
 "upd.launcherAvail": ("Launcher {v} is available.", "Доступен лаунчер {v}."),
 "upd.updateLauncher": ("Update launcher", "Обновить лаунчер"),

 "install.eyebrow": ("MANAGED COPY", "УПРАВЛЯЕМАЯ КОПИЯ"),
 "install.title": ("Installation", "Установка"),
 "install.subtitle": ("DeltaCoop runs on its own copy of your game. Your Steam installation and your DELTARUNE saves are never changed.", "DeltaCoop работает с отдельной копией вашей игры. Установка Steam и сохранения DELTARUNE никогда не изменяются."),
 "install.source": ("Your DELTARUNE", "Ваша DELTARUNE"),
 "install.fromSteam": ("From Steam", "Из Steam"),
 "install.fromFolder": ("From a folder", "Из папки"),
 "install.steamNotFound": ("Not found in your Steam libraries.", "Не найдена в библиотеках Steam."),
 "install.noFolder": ("No folder chosen.", "Папка не выбрана."),
 "install.choose": ("Choose folder", "Выбрать папку"),
 "install.valid": ("DELTARUNE found", "DELTARUNE найдена"),
 "install.invalid": ("Incomplete folder", "Неполная папка"),
 "install.missing": ("Missing: {files}", "Не хватает: {files}"),
 "install.build": ("build {b}", "сборка {b}"),
 "install.package": ("DeltaCoop version", "Версия DeltaCoop"),
 "install.noPackage": ("No DeltaCoop version downloaded yet. Check for updates or import a package.", "Версия DeltaCoop ещё не загружена. Проверьте обновления или импортируйте пакет."),
 "install.importPackage": ("Import package (.zip)", "Импорт пакета (.zip)"),
 "install.installTitle": ("Create the DeltaCoop copy", "Создать копию DeltaCoop"),
 "install.reinstallTitle": ("Rebuild the DeltaCoop copy", "Пересобрать копию DeltaCoop"),
 "install.note": ("Copies your game, applies DeltaCoop to the copy and checks every file. About a minute.", "Копирует игру, применяет DeltaCoop к копии и проверяет каждый файл. Около минуты."),
 "install.install": ("Install", "Установить"),
 "install.reinstall": ("Reinstall", "Переустановить"),
 "install.current": ("installed", "установлена"),
 "install.installedTitle": ("Installed copy", "Установленная копия"),
 "install.copy": ("Game copy", "Копия игры"),
 "install.from": ("Copied from", "Скопировано из"),
 "install.saves": ("DeltaCoop saves", "Сохранения DeltaCoop"),
 "install.savesEmpty": ("empty until you save", "пусто до первого сохранения"),
 "install.files": ("Verified files", "Проверенные файлы"),
 "install.verify": ("Verify files", "Проверить файлы"),
 "install.repair": ("Repair", "Восстановить"),
 "install.allGood": ("All files are intact.", "Все файлы в порядке."),
 "install.problems": ("{n} problem(s) found. Repair restores them; saves are not touched.", "Найдено проблем: {n}. «Восстановить» исправит их; сохранения не затрагиваются."),
 "install.noneTitle": ("Nothing installed yet", "Пока ничего не установлено"),
 "install.noneBody": ("Choose your DELTARUNE and a DeltaCoop version, then press Install.", "Выберите DELTARUNE и версию DeltaCoop, затем нажмите «Установить»."),
 "install.disk": ("Disk space", "Место на диске"),
 "install.free": ("{n} free", "Свободно {n}"),
 "install.needs": ("needs about {n}", "нужно около {n}"),
 "install.lowDisk": ("Not enough free space for a DeltaCoop copy.", "Недостаточно места для копии DeltaCoop."),

 "un.title": ("Uninstall", "Удаление"),
 "un.note": ("Your Steam DELTARUNE and its saves are never touched. To remove the launcher itself, delete its .exe afterwards.", "Ваша DELTARUNE в Steam и её сохранения не затрагиваются. Чтобы удалить сам лаунчер, затем удалите его .exe."),
 "un.game": ("Remove the DeltaCoop game copy", "Удалить копию игры DeltaCoop"),
 "un.data": ("Remove downloaded versions and settings", "Удалить загруженные версии и настройки"),
 "un.saves": ("Also delete DeltaCoop saves", "Также удалить сохранения DeltaCoop"),
 "un.go": ("Uninstall", "Удалить"),
 "un.confirmTitle": ("Remove DeltaCoop?", "Удалить DeltaCoop?"),
 "un.confirmBody": ("The selected DeltaCoop files will be removed. Your DeltaCoop saves are kept.", "Выбранные файлы DeltaCoop будут удалены. Сохранения DeltaCoop останутся."),
 "un.confirmSavesTitle": ("Delete your DeltaCoop saves?", "Удалить сохранения DeltaCoop?"),
 "un.confirmSavesBody": ("This permanently deletes {dir} and the launcher's save backups. It cannot be undone.", "Папка {dir} и резервные копии сохранений будут удалены навсегда. Это нельзя отменить."),
 "un.confirmSaves": ("Delete saves", "Удалить сохранения"),

 "mp.eyebrow": ("PLAY TOGETHER", "ИГРАЕМ ВМЕСТЕ"),
 "mp.title": ("Multiplayer", "Мультиплеер"),
 "mp.subtitle": ("Lobbies, invites and character choice happen inside the game, in the chapter select's Multiplayer menu. This page shows what the launcher manages.", "Лобби, приглашения и выбор персонажа — внутри игры, в меню Multiplayer при выборе главы. Здесь — то, чем управляет лаунчер."),
 "mp.version": ("MOD VERSION", "ВЕРСИЯ МОДА"),
 "mp.versionSub": ("All players need the same version", "У всех игроков должна быть одна версия"),
 "mp.helper": ("HELPER", "ПОМОЩНИК"),
 "mp.running": ("Running", "Работает"),
 "mp.stopped": ("Not running", "Не запущен"),
 "mp.runningSub": ("Started with the game", "Запущен вместе с игрой"),
 "mp.stoppedSub": ("Starts automatically with Play", "Запускается сам при «Играть»"),
 "mp.steam": ("STEAM CLIENT", "КЛИЕНТ STEAM"),
 "mp.steamOnSub": ("Needed for Steam lobbies", "Нужен для лобби Steam"),
 "mp.steamOffSub": ("Start Steam and sign in", "Запустите Steam и войдите"),
 "mp.mode": ("Connection mode", "Режим соединения"),
 "mp.modeBody": ("Steam: friends host and join lobbies through Steam. LAN / IP: connect by address, without Steam.", "Steam: друзья создают лобби и входят через Steam. LAN / IP: подключение по адресу, без Steam."),
 "mp.ports": ("Local ports", "Локальные порты"),
 "mp.lobby": ("Lobby", "Лобби"),
 "mp.lobbyValue": ("Created in the game", "Создаётся в игре"),
 "mp.how": ("How to play", "Как играть"),
 "mp.s1": ("Start Steam", "Запустите Steam"),
 "mp.s1b": ("Sign in with the account your friends know. Steam must keep running.", "Войдите в аккаунт, который знают друзья. Steam должен оставаться запущенным."),
 "mp.s2": ("Press Play", "Нажмите «Играть»"),
 "mp.s2b": ("The launcher starts the helper and the DeltaCoop copy of the game.", "Лаунчер запустит помощника и копию игры DeltaCoop."),
 "mp.s3": ("Open Multiplayer", "Откройте Multiplayer"),
 "mp.s3b": ("In the chapter select, choose Multiplayer. The host creates a lobby; friends join by invite or lobby ID.", "В меню выбора главы выберите Multiplayer. Хост создаёт лобби, друзья входят по приглашению или ID лобби."),
 "mp.s4": ("Pick characters and start", "Выберите персонажей и начните"),
 "mp.s4b": ("Each player takes a free character; the host starts the chapter when everyone is ready.", "Каждый берёт свободного персонажа; хост запускает главу, когда все готовы."),
 "mp.trouble": ("Troubleshooting", "Если что-то не так"),
 "mp.t1": ("“Steam is not running”", "«Steam не запущен»"),
 "mp.t1b": ("Start Steam, sign in, then press Play again.", "Запустите Steam, войдите и снова нажмите «Играть»."),
 "mp.t2": ("“Port in use”", "«Порт занят»"),
 "mp.t2b": ("Another DeltaCoop helper is still running, perhaps from the old installer. Close it and try again.", "Работает другой помощник DeltaCoop, возможно, от старого установщика. Закройте его и попробуйте снова."),
 "mp.t3": ("Something else", "Другая проблема"),
 "mp.t3b": ("Send the log files to the host: Settings → Diagnostics → Open logs.", "Отправьте логи хосту: Настройки → Диагностика → Открыть логи."),

 "news.eyebrow": ("RELEASE NOTES", "ЗАМЕТКИ К ВЫПУСКАМ"),
 "news.title": ("News", "Новости"),
 "news.subtitle": ("What changed in each DeltaCoop release, straight from the signed update feed.", "Что изменилось в каждом выпуске DeltaCoop — прямо из подписанного канала обновлений."),
 "news.latest": ("Latest", "Новое"),
 "news.earlier": ("Earlier", "Ранее"),
 "news.installed": ("Installed", "Установлена"),
 "news.noNotes": ("No release notes for this version.", "Для этой версии нет описания."),
 "news.emptyTitle": ("No news yet", "Новостей пока нет"),
 "news.empty": ("Release notes appear here after an update check.", "Описания выпусков появятся здесь после проверки обновлений."),
 "news.emptyShort": ("Release notes appear after an update check.", "Описания выпусков появятся после проверки обновлений."),
 "news.emptyOff": ("This launcher build has no update source, so there is no release feed to show.", "В этой сборке лаунчера нет источника обновлений, поэтому показывать нечего."),
 "news.emptyErr": ("The last update check failed:", "Последняя проверка обновлений не удалась:"),

 "credits.eyebrow": ("THE PEOPLE AND TOOLS", "ЛЮДИ И ИНСТРУМЕНТЫ"),
 "credits.title": ("Credits", "Авторы"),
 "credits.subtitle": ("DeltaCoop stands on the work of others. Thank you.", "DeltaCoop опирается на чужой труд. Спасибо."),
 "credits.made": ("DELTACOOP AND THIS LAUNCHER", "DELTACOOP И ЭТОТ ЛАУНЧЕР"),
 "credits.by": ("Made by the DeltaCoop contributors: an unofficial fan project that lets friends play DELTARUNE together.", "Создано участниками проекта DeltaCoop — неофициальный фанатский проект, чтобы друзья могли играть в DELTARUNE вместе."),
 "credits.builtWith": ("BUILT WITH", "СДЕЛАНО С ПОМОЩЬЮ"),
 "credits.umt": ("Reads and patches the game's data files.", "Читает и изменяет файлы данных игры."),
 "credits.steamworks": ("Steam lobbies and peer-to-peer networking in the helper.", "Лобби Steam и сетевое соединение в помощнике."),
 "credits.gpui": ("The GPU-accelerated UI framework this launcher is drawn with.", "UI-фреймворк с GPU-ускорением, на котором нарисован лаунчер."),
 "credits.inter": ("Interface typeface.", "Шрифт интерфейса."),
 "credits.unbounded": ("Display typeface for titles.", "Шрифт заголовков."),
 "credits.pixelify": ("Pixel typeface for small accents.", "Пиксельный шрифт для акцентов."),
 "credits.rust": ("Update signatures, downloads and packages.", "Подписи обновлений, загрузки и пакеты."),
 "credits.tauri": ("The previous launcher (0.1), kept as a fallback.", "Предыдущий лаунчер (0.1), оставлен как запасной."),
 "credits.game": ("DELTARUNE is © Toby Fox. You need your own copy of the game; DeltaCoop contains no game files.", "DELTARUNE © Toby Fox. Нужна собственная копия игры; DeltaCoop не содержит файлов игры."),

 "set.eyebrow": ("PREFERENCES", "ПАРАМЕТРЫ"),
 "settings.title": ("Settings", "Настройки"),
 "set.subtitle": ("Saved immediately to the launcher's settings file.", "Сохраняются сразу в файл настроек лаунчера."),
 "set.general": ("General", "Общие"),
 "settings.language": ("Language", "Язык"),
 "set.languageDesc": ("Language of the launcher. The game has its own language setting.", "Язык лаунчера. У игры своя настройка языка."),
 "set.updates": ("Updates", "Обновления"),
 "settings.channel": ("Update channel", "Канал обновлений"),
 "set.channelDesc": ("Stable: the tested release. Beta: newer builds for testers. HOME offers updates from this channel.", "Стабильный: проверенный выпуск. Бета: новые сборки для тестеров. ГЛАВНАЯ предлагает обновления из этого канала."),
 "settings.devWarn": ("Beta builds are for testers and may contain more bugs. Everyone in one game needs the same version.", "Бета-сборки для тестеров, в них может быть больше ошибок. У всех игроков в одной игре должна быть одна версия."),
 "settings.autoCheck": ("Check on start", "Проверять при запуске"),
 "set.autoDesc": ("Look for new versions when the launcher opens. Nothing installs without your click.", "Искать новые версии при открытии лаунчера. Без вашего нажатия ничего не устанавливается."),
 "settings.updateUrl": ("Update source", "Источник обновлений"),
 "set.urlNone": ("No update source configured.", "Источник обновлений не задан."),
 "set.urlPaste": ("Paste address", "Вставить адрес"),
 "set.urlReset": ("Reset", "Сбросить"),
 "set.urlBad": ("The clipboard does not hold an https:// address.", "В буфере обмена нет адреса https://."),
 "set.keyOk": ("Signed updates", "Подписанные обновления"),
 "set.keyMissing": ("No update key", "Нет ключа обновлений"),
 "set.connection": ("Connection", "Соединение"),
 "set.appearance": ("Appearance", "Оформление"),
 "set.motion": ("Reduce motion", "Меньше движения"),
 "set.motionDesc": ("Stops the star field, hero animation and page transitions.", "Останавливает звёздный фон, анимацию на главной и переходы страниц."),
 "set.installation": ("Installation", "Установка"),
 "settings.gameDir": ("Game folder", "Папка игры"),
 "set.openCopy": ("Open copy", "Открыть копию"),
 "settings.rollback": ("Go back to {v}", "Вернуть {v}"),
 "set.rollbackDesc": ("Re-applies the previous DeltaCoop version to your copy. Saves are not touched.", "Заново применит предыдущую версию DeltaCoop к копии. Сохранения не затрагиваются."),
 "set.rollbackGo": ("Go back", "Вернуть"),
 "set.diagnostics": ("Diagnostics", "Диагностика"),
 "settings.logs": ("Logs", "Логи"),
 "settings.openLogs": ("Open logs", "Открыть логи"),
 "settings.launcher": ("Launcher", "Лаунчер"),

 "toast.busy": ("Another operation is still running.", "Ещё выполняется другая операция."),
 "toast.started": ("DeltaCoop started", "DeltaCoop запущен"),
 "toast.startedBody": ("Choose Multiplayer in the chapter select.", "Выберите Multiplayer в меню выбора главы."),
 "toast.gameClosed": ("The game was closed", "Игра закрыта"),
 "toast.launchFailed": ("Could not start DeltaCoop", "Не удалось запустить DeltaCoop"),
 "toast.installed": ("DeltaCoop is installed", "DeltaCoop установлен"),
 "toast.installedBody": ("Every file was verified. Press Play when you are ready.", "Все файлы проверены. Нажмите «Играть», когда будете готовы."),
 "toast.installFailed": ("Installation failed", "Установка не удалась"),
 "toast.repaired": ("Repair finished", "Восстановление завершено"),
 "toast.repairedNone": ("No problems were found.", "Проблем не найдено."),
 "toast.repairedN": ("{n} problem(s) fixed.", "Исправлено проблем: {n}."),
 "toast.repairFailed": ("Repair failed", "Восстановление не удалось"),
 "toast.verifyOk": ("All files are intact", "Все файлы в порядке"),
 "toast.verifyBad": ("Problems found — use Repair", "Найдены проблемы — нажмите «Восстановить»"),
 "toast.verifyFailed": ("Verification failed", "Проверка не удалась"),
 "toast.updated": ("DeltaCoop {v} installed", "DeltaCoop {v} установлена"),
 "toast.updateFailed": ("Update failed — nothing was changed", "Обновление не удалось — ничего не изменено"),
 "toast.rolledBack": ("Back on DeltaCoop {v}", "Возвращена DeltaCoop {v}"),
 "toast.rollbackFailed": ("Rollback failed", "Откат не удался"),
 "toast.uninstalled": ("DeltaCoop removed", "DeltaCoop удалён"),
 "toast.removedN": ("{n} item(s) removed.", "Удалено объектов: {n}."),
 "toast.uninstallFailed": ("Uninstall failed", "Удаление не удалось"),
 "toast.folderOk": ("DELTARUNE folder selected", "Папка DELTARUNE выбрана"),
 "toast.folderBad": ("This is not a complete DELTARUNE folder", "Это не полная папка DELTARUNE"),
 "toast.imported": ("DeltaCoop {v} imported", "DeltaCoop {v} импортирована"),
 "toast.importFailed": ("Import failed", "Импорт не удался"),
 "toast.settingsFailed": ("Could not save the setting", "Не удалось сохранить настройку"),
}

T['home.subtitle'] = ('A CO-OP MOD FOR DELTARUNE', 'КООП-МОД ДЛЯ DELTARUNE')
T['home.lineInstalled'] = ('DeltaCoop {v} is installed. {n} files were checked.', 'DeltaCoop {v} установлен. Проверено файлов: {n}.')
T['home.lineNotInstalled'] = ("DeltaCoop isn't installed yet. Choose INSTALL DELTACOOP.", 'DeltaCoop ещё не установлен. Выберите «Установить DeltaCoop».')
T['home.lineSteamOn'] = ('Steam is running. Friends can find your lobby.', 'Steam запущен. Друзья смогут найти ваше лобби.')
T['home.lineSteamOff'] = ("Steam isn't running. Start it to play online.", 'Steam не запущен. Запустите его для игры по сети.')
T['home.lineUpdOff'] = ("Updates aren't set up in this build.", 'В этой сборке обновления не настроены.')
T['home.lineUpdChecking'] = ('Looking for updates...', 'Ищем обновления...')
T['home.lineUpdOk'] = ('Everything is up to date.', 'Всё обновлено.')
T['home.lineUpdAvail'] = ('DeltaCoop {v} is available!', 'Доступна DeltaCoop {v}!')
T['home.lineLauncherAvail'] = ('A new launcher, {v}, is available!', 'Доступен новый лаунчер {v}!')
T['home.lineUpdErr'] = ('The update check failed. Try again later.', 'Проверка обновлений не удалась. Попробуйте позже.')
T['home.lineUpdUnknown'] = ("Updates weren't checked yet.", 'Обновления ещё не проверялись.')
T['home.lineChannel'] = ("You're on the {c} channel.", 'Канал обновлений: {c}.')
T['home.menuUpdate'] = ('Update to {v}', 'Обновить до {v}')
T['home.menuLauncherUpdate'] = ('Update launcher to {v}', 'Обновить лаунчер до {v}')
T['home.newsTitle'] = ('DELTACOOP {v}', 'DELTACOOP {v}')
T['home.corner'] = ('UNOFFICIAL FAN PROJECT', 'НЕОФИЦИАЛЬНЫЙ ФАН-ПРОЕКТ')
T['credits.madeHead'] = ('MADE BY', 'АВТОРЫ')
T['credits.madeBy'] = ('THE DELTACOOP CONTRIBUTORS', 'УЧАСТНИКИ ПРОЕКТА DELTACOOP')
T['credits.typeHead'] = ('TYPEFACE', 'ШРИФТ')
T['credits.typeLicence'] = ('SIL Open Font License 1.1 / CC-BY-SA 4.0', 'SIL Open Font License 1.1 / CC-BY-SA 4.0')
T['credits.typeCyr'] = ('Cyrillic: the DeltaCoop contributors', 'Кириллица: участники проекта DeltaCoop')
T['credits.thanksHead'] = ('AND YOU', 'И ВЫ')
T['credits.thanks'] = ('Thank you for playing together.', 'Спасибо, что играете вместе.')
T['install.current_title'] = ('INSTALLED COPY', 'УСТАНОВЛЕННАЯ КОПИЯ')
T['install.copyLine'] = ('COPY: {p}', 'КОПИЯ: {p}')
T['install.fromLine'] = ('FROM: {p}', 'ИСТОЧНИК: {p}')
T['install.savesLine'] = ('SAVES: {p}', 'СОХРАНЕНИЯ: {p}')
T['install.diskLine'] = ('FREE SPACE: {f}', 'СВОБОДНО: {f}')
T['install.diskNeed'] = ('Free space: {f}. A copy needs about {n}.', 'Свободно: {f}. Для копии нужно около {n}.')
T['install.empty'] = ('[EMPTY]', '[ПУСТО]')
T['install.emptySlot'] = ('[EMPTY]', '[ПУСТО]')
T['install.filesN'] = ('{n} FILES', 'ФАЙЛОВ: {n}')
T['mp.you'] = ('YOU', 'ВЫ')
T['mp.friends'] = ('FRIENDS', 'ДРУЗЬЯ')
T['mp.needVersion'] = ('Same version', 'Та же версия')
T['mp.players'] = ('Players', 'Игроки')
T['mp.playersValue'] = ('Up to 4', 'До 4')
T['mp.logsHint'] = ('Logs: {p}', 'Логи: {p}')
T['news.banner'] = ('[[HOT]] NEWS!!! [[HOT]]', '[[ГОРЯЧО]] НОВОСТИ!!! [[ГОРЯЧО]]')
T['news.kicker'] = ('FRESH FROM THE {c} CHANNEL', 'СВЕЖЕЕ С КАНАЛА {c}')
T['news.headline'] = ('NOW AVAILABLE!!!', 'УЖЕ ДОСТУПНО!!!')
T['news.installedNow'] = ('[INSTALLED]', '[УСТАНОВЛЕНО]')
T['news.earlierTitle'] = ('EARLIER RELEASES', 'ПРЕДЫДУЩИЕ ВЫПУСКИ')
T['set.keysHint'] = ('[UP/DOWN] SELECT  [LEFT/RIGHT] CHANGE  [Z] CONFIRM', '[ВВЕРХ/ВНИЗ] ВЫБОР  [ВЛЕВО/ВПРАВО] ИЗМЕНИТЬ  [Z] ОК')
T['set.rollbackAsk'] = ('Go back to DeltaCoop {v}? Your saves are not touched.', 'Вернуть DeltaCoop {v}? Сохранения не затрагиваются.')
T['set.urlDesc'] = ('Copy an update address, then choose this to paste it. Current:', 'Скопируйте адрес обновлений и выберите этот пункт, чтобы вставить его. Сейчас:')
T['set.urlNoneShort'] = ('NONE', 'НЕТ')
T['set.urlSet'] = ('SET', 'ЗАДАН')
T['set.urlResetDesc'] = ('Go back to the update address built into this launcher.', 'Вернуть адрес обновлений, встроенный в лаунчер.')
T['settings.on'] = ('ON', 'ВКЛ')
T['settings.off'] = ('OFF', 'ВЫКЛ')
T['un.yes'] = ('Yes', 'Да')
T['un.no'] = ('No', 'Нет')
T['un.yesDelete'] = ('Delete', 'Удалить')
T['home.mail'] = ('MAIL', 'ПОЧТА')
T['home.mailNew'] = ('NEW MAIL!', 'НОВОЕ ПИСЬМО!')
T['home.mailOff'] = ("Updates aren't set up in this build.", 'Обновления в этой сборке не настроены.')
T['install.progress'] = ('WORKING', 'В ПРОЦЕССЕ')
T['mp.link'] = ('LINK', 'СВЯЗЬ')
T['news.inbox'] = ('INBOX', 'ВХОДЯЩИЕ')
T['news.letter'] = ('LETTER', 'ПИСЬМО')
T['news.new'] = ('[NEW]', '[НОВОЕ]')
T['news.noMail'] = ("There's no mail.", 'Писем нет.')
T['news.from'] = ('FROM', 'ОТ')
T['news.subject'] = ('SUBJECT', 'ТЕМА')
T['news.dateK'] = ('DATE', 'ДАТА')
T['news.channelK'] = ('CHANNEL', 'КАНАЛ')
T['news.count'] = ('Letter {n} of {m}', 'Письмо {n} из {m}')
T['set.panel'] = ('OPTIONS', 'ПАРАМЕТРЫ')
# ---- 0.4: INSTALL in three steps, the version selector
T['ins.subtitle'] = ('Three steps. DeltaCoop plays from its own copy of the game: your Steam DELTARUNE and your saves are never changed.', 'Три шага. DeltaCoop работает с собственной копией игры: DELTARUNE в Steam и ваши сохранения не изменяются.')
T['ins.s1'] = ('YOUR DELTARUNE', 'ВАША DELTARUNE')
T['ins.s1Body'] = ('Where the launcher copies the game from. DELTARUNE from Steam is found automatically.', 'Откуда лаунчер копирует игру. DELTARUNE из Steam находится автоматически.')
T['ins.chooseHint'] = ('Use this if DELTARUNE was not found, or to use another copy of the game.', 'Если DELTARUNE не нашлась или нужна другая копия игры.')
T['ins.s2'] = ('DELTACOOP VERSION', 'ВЕРСИЯ DELTACOOP')
T['ins.s3'] = ('INSTALL', 'УСТАНОВКА')
T['ver.installed'] = ('INSTALLED', 'УСТАНОВЛЕНА')
T['ver.latest'] = ('LATEST STABLE', 'ПОСЛЕДНЯЯ СТАБИЛЬНАЯ')
T['ver.selected'] = ('SELECTED', 'ВЫБРАНА')
T['ver.tagLatest'] = ('LATEST', 'ПОСЛЕДНЯЯ')
T['ver.tagInstalled'] = ('INSTALLED', 'УСТАНОВЛЕНА')
T['ver.tagBeta'] = ('BETA', 'БЕТА')
T['ver.tagLocal'] = ('ON THIS PC', 'НА ЭТОМ ПК')
T['ver.tagNeedsLauncher'] = ('NEEDS LAUNCHER {v}', 'НУЖЕН ЛАУНЧЕР {v}')
T['ver.none'] = ('No versions yet. Check for updates, or use a package file.', 'Версий пока нет. Проверьте обновления или выберите файл пакета.')
T['ver.older'] = ('OLDER VERSIONS', 'СТАРЫЕ ВЕРСИИ')
T['ver.beta'] = ('BETA VERSIONS', 'БЕТА-ВЕРСИИ')
T['ver.betaNote'] = ('Betas are for testers: newer, but less tested. Everyone in one game needs the same version.', 'Бета-версии для тестеров: новее, но хуже проверены. У всех игроков в одной игре должна быть одна версия.')
T['ver.srcOk'] = ('Signed version list, checked {ago}. The signature is valid.', 'Подписанный список версий, проверен {ago}. Подпись верна.')
T['ver.srcOffline'] = ('No connection to the update server: showing the list saved {ago}. Details are in the log.', 'Нет связи с сервером обновлений: показан список, сохранённый {ago}. Подробности в журнале.')
T['ver.srcRefused'] = ('The new version list was refused: its signature is not valid. Showing the list saved {ago}.', 'Новый список версий отклонён: его подпись неверна. Показан список, сохранённый {ago}.')
T['ver.srcErr'] = ('Could not load the version list: {e}', 'Не удалось загрузить список версий: {e}')
T['ver.srcOff'] = ('This build has no update source, so only packages on this PC are listed.', 'В этой сборке нет источника обновлений: показаны только пакеты на этом ПК.')
T['ver.refresh'] = ('Check for new versions', 'Проверить новые версии')
T['ver.import'] = ('Use a package file (.zip), for testers', 'Выбрать файл пакета (.zip), для тестеров')
T['ver.justNow'] = ('just now', 'только что')
T['ver.minAgo'] = ('{n} min ago', '{n} мин назад')
T['ver.hAgo'] = ('{n} h ago', '{n} ч назад')
T['ver.dAgo'] = ('{n} days ago', '{n} дн. назад')
T['ins.actInstall'] = ('Install', 'Установить')
T['ins.actUpdate'] = ('Update to', 'Обновить до')
T['ins.actDowngrade'] = ('Go back to', 'Вернуться на')
T['ins.actReinstall'] = ('Reinstall', 'Переустановить')
T['ins.bodyInstall'] = ('Copies DELTARUNE from {src} into DeltaCoop\'s own folder (about {gb}) and applies DeltaCoop {v}. Takes a few minutes.', 'Копирует DELTARUNE из {src} в отдельную папку DeltaCoop (около {gb}) и устанавливает DeltaCoop {v}. Займёт несколько минут.')
T['ins.bodyUpdate'] = ('Switches your copy from {old} to {v}. Your DeltaCoop saves are kept, and you can go back in CONFIG.', 'Переводит вашу копию с {old} на {v}. Сохранения DeltaCoop остаются, вернуться можно в НАСТРОЙКАХ.')
T['ins.bodyDowngrade'] = ('Switches your copy back from {old} to {v}. Your DeltaCoop saves are kept. Everyone in one game needs the same version.', 'Возвращает вашу копию с {old} на {v}. Сохранения DeltaCoop остаются. У всех игроков в одной игре должна быть одна версия.')
T['ins.bodyReinstall'] = ('You already have {v}. Reinstall copies the game again from {src} and applies DeltaCoop anew. Only needed if Repair did not help.', 'У вас уже стоит {v}. Переустановка заново копирует игру из {src} и ставит DeltaCoop. Нужна, только если «Восстановить» не помогло.')
T['ins.srcSteam'] = ('Steam', 'Steam')
T['ins.srcFolder'] = ('the chosen folder', 'выбранной папки')
T['ins.download'] = ('Download: {mb}, checked against its SHA-256 before use.', 'Загрузка: {mb}, перед установкой сверяется по SHA-256.')
T['ins.blockRunning'] = ('Close the game first.', 'Сначала закройте игру.')
T['ins.blockBusy'] = ('Wait until the current operation has finished.', 'Дождитесь окончания текущей операции.')
T['ins.blockNoVersion'] = ('Choose a version in step 2.', 'Выберите версию в шаге 2.')
T['ins.blockLauncher'] = ('This version needs launcher {v} or newer. Update the launcher on HOME first.', 'Для этой версии нужен лаунчер {v} или новее. Сначала обновите лаунчер на ГЛАВНОЙ.')
T['ins.blockNotAvailable'] = ('This version is not on this PC. Check for new versions in step 2.', 'Этой версии нет на этом ПК. Проверьте новые версии в шаге 2.')
T['ins.blockSource'] = ('Choose where DELTARUNE is in step 1.', 'Укажите, где находится DELTARUNE, в шаге 1.')
T['ins.verifyHint'] = ('Checks every file of your copy. Changes nothing.', 'Проверяет каждый файл копии. Ничего не меняет.')
T['ins.repairHint'] = ('Puts back damaged or missing files from the originals.', 'Возвращает повреждённые или пропавшие файлы из оригиналов.')
T['toast.updatedTo'] = ('DeltaCoop is updated', 'DeltaCoop обновлён')
T['toast.downgraded'] = ('The older version is installed', 'Старая версия установлена')
T['toast.reinstalled'] = ('DeltaCoop is reinstalled', 'DeltaCoop переустановлен')
here = os.path.dirname(os.path.abspath(__file__))
out = os.path.join(here, "src", "i18n")
os.makedirs(out, exist_ok=True)
for i, lang in enumerate(("en", "ru")):
    with open(os.path.join(out, f"{lang}.json"), "w", encoding="utf-8") as f:
        json.dump({k: v[i] for k, v in T.items()}, f, ensure_ascii=False, indent=1, sort_keys=True)
print(len(T), "keys")
