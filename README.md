# NextNamaz for the Mac menu bar

Your mosque's prayer times in the Mac menu bar, the same times as your
[NextNamaz](https://www.nextnamaz.com) screen.

- A countdown to the next prayer: **Maghrib in 00:36**
- Click it to see all of today's times
- A reminder 20 minutes before each prayer

<img src="screenshots/menu.png" alt="The menu bar shows Isha in 01:28; the open menu lists Fajr 06:40, Sunrise 08:40, Dhuhr 12:06, Asr 13:17, Maghrib 15:30 and Isha 17:23, then Change screen link, Open at login and Quit" width="424">

## Install

Open **Terminal** (press ⌘ Space, type *Terminal*, press Return), paste this
line and press Return:

```bash
curl -fsSL https://raw.githubusercontent.com/nextnamaz/nextnamaz-mac/main/install.sh | bash
```

NextNamaz opens and asks for your **screen link**:

- Have a NextNamaz screen? Copy the address of its TV page,
  `https://www.nextnamaz.com/tv/…`, and paste it.
- No screen yet? Choose **Get a link**, pick your city and times on
  nextnamaz.com, and copy the address of the page you land on.

That's all. From then on NextNamaz opens by itself when you log in, and macOS
asks once whether it may show reminders: choose **Allow**.

The times follow your screen: whatever the mosque chose there (Vaktija.eu,
Vaktija.ba, Islamiska Förbundet, AlAdhan, a calculation, or its own fixed
times) is what you see, and a change on the screen reaches the menu bar within
half an hour.

The link is the screen's password: anyone who has it can see and change that
screen's settings. Keep it to yourself.

## Update, change or remove

- **Update:** run the install line again.
- **Another screen:** click the times in the menu bar, then **Change screen link…**
- **Not at login:** click the times, then untick **Open at login**.
- **Remove:** click the times, **Quit NextNamaz**, then drag
  *NextNamaz* from Applications to the Bin.

Needs macOS 13 (Ventura) or newer, on Apple silicon or Intel.

## Why a Terminal line and not a download?

NextNamaz is not signed with an Apple Developer ID yet. An app downloaded in a
browser would then be stopped by macOS until you allow it under System
Settings → Privacy & Security. The install line downloads it with `curl`, which
macOS does not stop, and puts it in Applications. You can read what it does
first: [install.sh](install.sh).

## For developers

`Sources/NextNamazCore` holds the logic (link parsing, countdown, reminders)
and `swift test` covers it. `Sources/NextNamaz` is the menu bar app (AppKit).
`scripts/build-app.sh` builds `build/NextNamaz.app` for Apple silicon and Intel;
it needs Xcode. The app reads `GET /api/screens/<id>/times` from the server in
the link, every 30 minutes, and keeps the last answer for when it is offline.

Every push builds the app on a GitHub Mac, installs it with `install.sh`,
gives it a screen and checks the menu bar shows that screen's times
(`scripts/ci-smoke.sh`). A tag `v*` publishes the release that `install.sh`
downloads, and then a fresh GitHub Mac runs the install line exactly as written
above and checks the app again.

It is the Mac sibling of
[nextnamaz-gnome](https://github.com/nextnamaz/nextnamaz-gnome). AGPL-3.0,
like NextNamaz.
