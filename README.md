<div align="center">

<img src="images/icon.png" alt="MatchaMusic app icon" width="112">

# MatchaMusic

**A Mac app that turns your display into a stage when you play Apple Music**

**English** · [한국어](README.ko.md)

Light in the album's colors circles the edges of the screen, and the lyrics stack up word by word with the song.

[Getting started](#getting-started) · [Using it](#using-it) · [Permissions and privacy](#permissions-and-privacy) · [Roadmap](#roadmap) · [Development](#development)

![macOS 15 or later](https://img.shields.io/badge/macOS-15%2B-111?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
[![MIT license](https://img.shields.io/badge/license-MIT-A8D470)](LICENSE)

</div>

![The stage: lyrics stacking up word by word beside pink album art, with pink light circling the edges of the screen](images/stage-berry.jpg)

**[Download the latest version](https://github.com/TeamOpenOrbit/MatchaMusic/releases/latest)** · macOS blocks it the first time. See [how to open it](#opening-it-the-first-time).

## About

It's an app to leave up on your display and watch while you study or unwind with music at night. Play a song and the stage opens by itself, and there's nothing else you need to do.

- **Edge light**: Colors taken from the album art circle the edges of every display. The light stays visible while you use other apps, and it doesn't block clicks.
- **Moving lyrics**: Each word appears in a colored box as it's sung, and the words stack up from the bottom. Long-held words come out bigger, and words with a clear meaning, like `rain` or `비` (Korean for rain), get an icon.
- **Album art stage**: During a long instrumental break, or on a song without lyrics, the album art moves to the center of the screen.
- **Clock scene**: A big clock appears, like the one on the Mac's lock screen, and the lyrics flow behind it like a wallpaper. Even with no song playing, the display stays on while the clock is showing, and it turns off when you close the Mac's lid.
- **A window that stays out of the way**: When the stage opens by itself, it doesn't take your keyboard input. If you're typing, it opens in the back.

It's free, with no account and no ads.

The app is shown in Korean or English, following your Mac's language (English on Macs set to any other language). To change it for this app alone, use **System Settings > General > Language & Region > Applications**.

![The stage with Korean lyrics stacked beside orange album art](images/stage-lantern.jpg)

<div align="center"><sub>The songs and album art in the pictures are made-up demo tracks that come with the app.</sub></div>

## Getting started

### What you need

- A Mac with macOS 15 or later. The app is built for Apple Silicon and Intel, but it has only actually been run on macOS 27.3 on Apple Silicon.
- On macOS 26 it may fail to read songs that aren't in your library ([Apple Developer Forums](https://developer.apple.com/forums/thread/798267)). This has not been verified here.
- The Music app (Apple Music) on your Mac
- An internet connection to get lyrics

### Install

1. Download `MatchaMusic-<version>.dmg` from the [releases page](https://github.com/TeamOpenOrbit/MatchaMusic/releases/latest).
2. Open the DMG and drag MatchaMusic to the Applications folder. Move it there first rather than opening it from inside the DMG.
3. Open MatchaMusic from the Applications folder.

<!-- The v0.1.0 release notes link to #처음-열기. Keep this anchor. -->
<a id="처음-열기"></a>

### Opening it the first time

The app isn't notarized by Apple, so macOS blocks it the first time. Here's how to get past that.

1. In the warning, click **Done**. Don't click **Move to Trash**.
2. Open **System Settings > Privacy & Security** and scroll down to **Security**.
3. Click **Open Anyway** next to MatchaMusic. If the button isn't there, try opening the app once more. It only shows for about an hour after you try to open the app.
4. In the window that appears again, choose to open it, and if you're asked for a password, enter your Mac login password.

Apple explains this in [Open a Mac app from an unknown developer](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac).

When the app opens, a welcome window appears. Click **Connect Music**, and click **Allow** when macOS asks. Now play a song and the stage opens.

## Using it

The stage opens by itself when you play a song. The buttons disappear after 3 seconds without mouse or keyboard input, and come back when you move the mouse.

| Key | What it does |
|---|---|
| `Space` | Play or pause |
| `F` | Full screen |
| `C` | Turn the clock scene on or off |
| `Esc` | Leave the stage. It opens again with the next song. In the clock scene, go back to the stage |
| `←`, `→` | Adjust this song's lyric timing by 0.1 seconds. Hold `Shift` to adjust for the current output device |
| `Tab`, `Shift`+`Tab` | Move between buttons |
| `⌘W` | Close the window |

From the note icon in the menu bar you can:

- Open the stage
- Turn the edge light on or off
- Choose the light frame rate: 60 fps is smoother, and 30 fps (the default) uses about half as much CPU.
- Show the welcome guide again

### Making it yours

The gear button on the stage, or **Settings…** in the menu, opens the settings panel. Changes show on screen right away, and the **Auto** button on each row goes back to the value matched to the album.

| Tab | What you can change |
|---|---|
| Light | On or off, thickness, glow, brightness, color, motion, frame rate |
| Lyrics | Style, font, size, text color, box shape and color, icons, timing |
| Displays | Which displays show the light and lyrics |
| General | Keep Awake (the display stays on), Open at Login, automatic update checks |

### Troubleshooting

| Problem | Fix |
|---|---|
| No song shows up, and it says permission is needed | In **System Settings > Privacy & Security > Automation > MatchaMusic**, turn on **Music**. |
| The light turns at a steady pace instead of following the beat | Click **Start Listening** in the **Light** tab of Settings. If you turned permission off, go to **System Settings > Privacy & Security > Screen & System Audio Recording** and turn on MatchaMusic under **System Audio Recording Only**. |
| Only the album art shows, with no lyrics | [LRCLIB](https://lrclib.net) has no time-synced lyrics for the song. If your internet connection is down, the app tries again every 15 seconds. |
| Words are slightly out of step with the song | When the lyrics only have line times, word times are estimated from syllable counts. Adjust with `←` and `→` on the stage, and the app remembers it next time. |

### Updates

When a new version is out, **Get Version 1.2.0…** (with the new version's number) appears in the menu. The app doesn't download or install anything by itself.

1. Choose **Quit MatchaMusic** from the menu.
2. Download the new DMG and replace the app in the Applications folder.
3. The new version is also blocked the first time, so follow [Opening it the first time](#opening-it-the-first-time) again.

<details>
<summary><b>Uninstall</b></summary>

<br>

Quit the app from the menu and move MatchaMusic from the Applications folder to the Trash. To remove what's left, including your settings, run the commands below in Terminal. This can't be undone.

| What's left | Command to remove it |
|---|---|
| Settings | `defaults delete io.github.teamopenorbit.matchamusic` |
| Graphics cache | `rm -rf "$(getconf DARWIN_USER_CACHE_DIR)io.github.teamopenorbit.matchamusic"` |
| Music app permission record | `tccutil reset AppleEvents io.github.teamopenorbit.matchamusic` |
| Audio permission record | `tccutil reset AudioCapture io.github.teamopenorbit.matchamusic` |

</details>

## Permissions and privacy

macOS asks for two permissions.

| Permission | When it asks | What it's for |
|---|---|---|
| Automation > Music | When you connect the Music app | Reading the current song's information, playback position, album art, and your playlists. The app controls music only when you press a button, a shortcut key, or a playlist. |
| System Audio Recording | After you click **Start Listening** in the **Light** tab of Settings | Matching the edge light to the beat. If you decline, the light still turns at a steady pace. |

The only sound the app listens to is the Music app's. It doesn't listen to the microphone or to other apps. It listens only while a song is playing and the light is set to move to the music, and it throws the sound away as soon as it has found the beat. Nothing is saved or sent.

The app sends two things over the internet. As with any web request, the receiving end can see your IP address.

| Sent to | When | What is sent |
|---|---|---|
| [LRCLIB](https://lrclib.net) (lyrics) | When the song changes while the stage is open | Song title, artist, app name and version |
| GitHub (update check) | Up to once a day, and when you click **Check Now** in Settings | App name |

The app collects no usage data, and it doesn't save lyrics, album art, or audio to disk.

## Roadmap

- [x] Edge light that circles in the album's colors
- [x] Stage with album art and word-by-word lyrics
- [x] Welcome guide and new version notice
- [x] Customizing: light, colors, font, and lyric box shape
- [x] First release
- [x] Bent stack, curved as if seen through a convex lens
- [x] Constellation lyrics, joined by stars and lines
- [x] Light that moves to the beat of the music
- [x] Clock scene

## Development

### Build it yourself

You need Xcode 26 or later. No third-party libraries are used.

```sh
git clone https://github.com/TeamOpenOrbit/MatchaMusic.git
cd MatchaMusic
scripts/build-app.sh          # builds build/MatchaMusic.app
open build/MatchaMusic.app    # opens the app
```

You can also try it first with made-up songs, without the Music app or any permissions. If the app is already running, quit it first.

```sh
open build/MatchaMusic.app --args --demo
```

An app you build yourself is ad hoc signed, so macOS may ask for the permissions again after you rebuild.

### Layout

| Folder | Contents |
|---|---|
| `Sources/MatchaCore` | Lyric parsing, word timing, colors, and layout math. It knows nothing about the screen or the network |
| `Sources/MatchaMusic` | The Music app connection, lyric downloads, windows, and drawing with Metal |
| `Tests` | Tests for both targets. Run them with `swift test` |
| `scripts` | Builds the app and makes the signing certificate and DMG. `scripts/fixtures.mjs` generates the expected values for the tests |

Where the lyrics are is calculated from the song time alone. Nothing is remembered from the previous frame, so seeking or pausing never builds up drift.

### Add a language

The Korean sentences in the code are the translation keys.

1. Copy `Resources/en.lproj` to a folder for your language, for example `Resources/ja.lproj`.
2. Translate the values in `Localizable.strings`, `Localizable.stringsdict` (plurals), and `InfoPlist.strings`.
3. Run `scripts/build-app.sh`. If anything is missing, it stops and lists it.
4. Run `scripts/pictures.sh ja build/pictures-ja` and look through the pictures for text that doesn't fit.

To see it in the app without changing your Mac's language:

```sh
open build/MatchaMusic.app --args --demo -AppleLanguages '(ja)'
```

Korean has no `Localizable.strings` to translate, because its text is in the code.

<details>
<summary><b>Make a release file</b> (for maintainers)</summary>

<br>

1. The first time only, make a signing certificate with `scripts/make-certificate.sh`. It adds `MatchaMusic Release` to your login keychain.
2. In Keychain Access, export the certificate and private key as a `.p12` and keep it somewhere safe. Don't add it to the repository. macOS ties the permissions it remembers to this certificate, so if the key is lost, every user has to allow the permissions again.
3. Run `scripts/release.sh 1.2.3` to make `build/MatchaMusic-1.2.3.dmg`. It doesn't upload it.
4. Tag the GitHub release in the form `v1.2.3`. The app recognizes new versions by this tag.

</details>

### Contributing and contact

Please post bugs, questions, and suggestions in [Issues](https://github.com/TeamOpenOrbit/MatchaMusic/issues). For a bug, it helps to include your macOS version and Mac model.

If you change the code, check that `swift test` passes and send a pull request. Don't add lyrics, album art, or audio from real songs to the repository. Tests use sentences written for them.

Made and maintained by [TeamOpenOrbit](https://github.com/TeamOpenOrbit).

## License and thanks

Released under the [MIT license](LICENSE). Lyrics come from [LRCLIB](https://lrclib.net), which is open for anyone to use.
