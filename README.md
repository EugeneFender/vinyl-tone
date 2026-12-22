# Vinyl Tone

[Website](https://eugenefender.github.io/vinyl-tone/) · [Русский](README.ru.md)

[macOS 2.13.1 · DMG](https://github.com/EugeneFender/vinyl-tone/releases/download/v2.13.1/VinylTone-2.13.1.dmg) · [Android 0.12.1 · APK](https://github.com/EugeneFender/vinyl-tone/releases/download/android-v0.12.1/VinylTone-Android-0.12.1.apk) · [Linux 0.8.0 · DEB / RPM / AppImage](https://github.com/EugeneFender/vinyl-tone/releases/tag/linux-v0.8.0)

## Record collection

Open a discography folder to group tracks into albums. Vinyl Tone estimates single, EP or LP format, record size and speed from the available metadata and playing time. Long releases span several records. Choose a side without splitting any track. On macOS and iOS you can correct the edition or look it up in MusicBrainz. Search sends the artist, album title and track count only when requested.

Group by artist, year, decade or release type to browse virtual folders. Open a folder to see its albums, or choose None to return to the full list. Your files stay in place. Sort each group by album title, artist, year, release type, plays or wear. Vinyl Tone remembers your choices and places missing values last.

Your record stays on the turntable, paused when you return. Going from A to B flips the record. Going from B to C changes discs. Swipe up on the record on a phone or tablet, or press ⌘E on Mac or Ctrl+E on Linux to put it away.

The collection shows track plays and average wear. Each disc gains one percentage point of wear per full play. Cleaning preserves the listening history. Data stays on this device.

- On Mac, iPhone and iPad, add a folder from the collection. WebDAV and Jellyfin imports are also available.
- On Android, choose **Record shelf → Import album folder**. The app copies music to local storage.
- On Linux, open the folder and choose **Collection → Split queue into albums**. GTK and Qt share the same file references.

## Sound controls

On Mac, Android and the iOS test build, the highlighted segment shows the current setting. **On** applies the effects. **Off** restores the original sound without pausing playback. The EQ and amplifier have independent switches. To hear what the amplifier adds, leave processing on and switch only the amplifier off and on.

## Linux · x86-64 preview

[DEB](https://github.com/EugeneFender/vinyl-tone/releases/download/linux-v0.8.0/vinyl-tone_0.8.0_amd64.deb) · [RPM](https://github.com/EugeneFender/vinyl-tone/releases/download/linux-v0.8.0/vinyl-tone-0.8.0-1.x86_64.rpm) · [AppImage](https://github.com/EugeneFender/vinyl-tone/releases/download/linux-v0.8.0/VinylTone-0.8.0-x86_64.AppImage) · [SHA-256](https://github.com/EugeneFender/vinyl-tone/releases/download/linux-v0.8.0/SHA256SUMS) · [Linux README](https://github.com/EugeneFender/vinyl-tone/blob/linux-v0.8.0/linux/README.md)

Choose from five skins and 17 record finishes. In 3D, drag to rotate the camera and scroll to zoom in. When available, album art appears on the record label and sleeve. [Linux room preview, 10 seconds](https://eugenefender.github.io/vinyl-tone/#linux)

Under Source, choose System Audio or an app that’s playing music. Select your speakers or headphones and click On. Off restores the previous outputs for apps connected by Vinyl Tone. For local playback, use Open music to queue tracks, a folder with its subfolders, or an M3U, M3U8 or PLS playlist.

The app selects GTK or Qt automatically. Requires glibc 2.36+, PipeWire 0.3.65+, a session manager such as WirePlumber, pipewire-pulse, pactl and paplay. Graphics require Cairo and GdkPixbuf. HTTPS artwork uses curl.

## iPhone and iPad · iOS and iPadOS 17+

[Xcode project and setup guide in Russian](https://github.com/EugeneFender/vinyl-tone/tree/feature/ios-player/ios) · 0.8.1 · In development

Build both targets in Xcode on a Mac using the same signing team. Choose tracks, a folder or an M3U, M3U8 or PLS playlist and control playback from the Lock Screen. System Audio plays a separate layer of vinyl noise. Apple Music controls require permission. Track details and artwork appear only for local music. The bundled AUv3 plug-in processes a stereo track in a compatible host.

## Android 10+

**[Download APK 0.12.1](https://github.com/EugeneFender/vinyl-tone/releases/download/android-v0.12.1/VinylTone-Android-0.12.1.apk)** · [Source and checksums](https://github.com/EugeneFender/vinyl-tone/releases/tag/android-v0.12.1) · ARM64 / x86-64

Open individual tracks, folders with subfolders or M3U, M3U8 and PLS playlists. Local music supports all effects and artwork. Compatible external players retain system EQ and vinyl noise. Optional notification access lets the noise follow playback and pause.

Open the APK on your device and confirm installation. A debug build may block the update because it uses a different signing key. Uninstalling clears the local collection and history. In Edition, look up a pressing on MusicBrainz or set the sides, diameter and speed manually.

## macOS 14.2+

Vinyl Tone is a native macOS app that gives system audio or a single app the sound of a record. It applies the effect in real time through the current audio output.

- Three vinyl presets with adjustable coloration and record noise, plus a five-band parametric equalizer.
- A textured turntable with machined controls, a stylus that lands after spin-up and follows the grooves, and support for Reduce Motion.
- A Now Playing panel for the active macOS media session, independent of the selected audio source. Cover art appears in the panel, on the spinning record and on a sleeve behind the turntable in 3D when the player supplies it.
- A live language switcher for English, Russian, Spanish and Simplified Chinese, plus built-in help.
- Five optional tube amplifier voicings with saturation and an On/Off switch.
- Five interface skins with distinct controls, finishes and tonearms.

Drag the cartridge onto the record to start processing, or back to its rest to stop. Click the record to change its color. Right-click to choose from 17 finishes, including liquid vinyl, marble and a picture disc with the current cover art. Press ⌘3 for 3D view. Drag to change the camera angle. Point at a detail and zoom in with the scroll wheel or spread two fingers on the trackpad. Press Esc to return to the controls.

With processing and the tube stage enabled, the tubes respond to the output signal. The 6L6 Reserve needle follows the combined stereo RMS in both views. Its scale is illustrative. For calibrated dBFS readings use the stereo meter. Reduce Motion disables these animations.

## Install and use

Install from the [Vinyl Tone Homebrew tap](https://github.com/EugeneFender/homebrew-tap).

```sh
brew install --cask eugenefender/tap/vinyl-tone
```

To update a Homebrew installation, run

```sh
brew update
brew upgrade --cask eugenefender/tap/vinyl-tone
```

Alternatively, open the [macOS DMG](https://github.com/EugeneFender/vinyl-tone/releases/download/v2.13.1/VinylTone-2.13.1.dmg) and drag Vinyl Tone to **Applications**. Choose one installation method. The current build uses an ad hoc signature, so macOS may block the first launch.

1. Choose **System Audio** or a running app under **Source**.
2. Click **On** and allow macOS to record system audio. Start playback in the selected source.
3. Press **⌘P** or click **Off** to return to regular playback.

Use the palette to switch skins. Use the globe beside the power button to change the interface language. Click **?** or choose **Help → Vinyl Tone Help** for the getting-started guide and troubleshooting. **Audio Access** opens the recording permission settings.

Audio is processed in memory. Some protected content may be unavailable for capture.

Use the green macOS window button or the full-screen button in the header. In a wide window, the turntable has its own power, source, playback and vinyl controls, with the full equalizer and tube amplifier alongside it. In a smaller window, open the equalizer and amplifier from their compact controls.

Vinyl Tone checks GitHub Releases at launch and shows each newer release once. Use **Vinyl Tone → Check for Updates…** to check again. The download button opens the official DMG in your browser for manual installation.

## Signal levels

Input is measured before processing and output after all effects, before clipping. Each channel shows 300 ms RMS in solid color and peak in a lighter shade. The peak marker holds for 1.5 s. A red dot indicates levels above 0 dBFS. Levels below −60 dBFS display as −∞.

## Parametric equalizer

Open the equalizer by clicking its graph or the adjustment button. Each of the five bands has its own filter type, on/off switch, frequency (20 Hz–20 kHz), gain (±12 dB) and Q (0.25–8). Choose a bell, low shelf or high shelf. The plot shows the combined EQ response independently of the vinyl coloration. Drag the controls or enter exact values. Six presets cover Flat, Deep Bass, Vocal Clarity, Warm Tone, Air and Rock.

## Tube Amplifier

Click the tube amplifier strip below the record to open its controls. Select a model, adjust **Saturation**, and switch the amplifier off and on to compare the sound with and without the amplifier. The stage runs after Vinyl and EQ. If audio processing is off, the selected stage takes effect when processing is enabled again.

Each model has an original photo-realistic chassis with individually illuminated filaments and animated reflections. The tubes warm up and gently flicker while that stage is in the active chain, then fade as it cools. The glow is visual and follows the macOS Reduce Motion preference.

| Profile | Voicing |
| --- | --- |
| 300B SET | Asymmetric saturation, stronger even harmonics, and softer highs |
| KT88 Push-Pull | Balanced saturation, broad response, and light compression |
| EL84 Chime | Leaner bass, presence in the upper mids, and more compression at high input levels |
| 6L6 Reserve | Full bass with a slight treble lift. Light compression preserves drum attacks. |
| 6V6 Velvet | Forward mids and smooth highs. Fast compression rounds off peaks and asymmetric saturation adds even harmonics. |

These voicings are modeled after selected circuit characteristics. The DSP includes 2× oversampling of the nonlinear stage, DC removal, and short crossfades when changing models or turning the amplifier off.

## Interface skins

| Skin | Finish and controls |
| --- | --- |
| Studio | Dark finish, amber accents and horizontal sliders |
| Graphite | Dark graphite finish, vertical faders and square keys |
| Porcelain | Glossy light finish, thin sliders and a recessed switch |
| Chrome | Brushed silver finish, rectangular buttons and ribbed thumbwheels |
| Walnut | Walnut-colored wood grain, brass dials and a rocker switch |

## Build locally

The app supports macOS 14.2 or later on Apple silicon and compatible Intel Macs. Building requires Command Line Tools for Xcode with the macOS 14.4 SDK or later.

```sh
./build.sh            # .build/Vinyl Tone.dmg
./build.sh --app-only # .build/Vinyl Tone.app
```

Set `VINYL_BUILD_DIR` to change the build directory or `VINYL_DMG_PATH` to choose the disk image path. The default build is ad hoc signed. For distribution with Gatekeeper verification, set `VINYL_SIGN_IDENTITY` to a Developer ID Application certificate and notarize the release.

## Project layout

| Path | Contents |
| --- | --- |
| [Sources](Sources) | SwiftUI interface, Core Audio routing and C signal processing |
| [Assets/Localizations](Assets/Localizations) | Interface, help and permission strings for all four languages |
| [Vendor/MediaRemoteAdapter](Vendor/MediaRemoteAdapter) | Bundled system media adapter and its BSD 3-Clause license |
| [build.sh](build.sh) | Universal app and DMG build |

The media adapter reads the macOS Now Playing session and sends the same playback commands as the system media controls. It uses an internal macOS interface, so compatibility can change after system updates. The audio effect runs through Core Audio Process Tap independently of the media panel.

## License

Vinyl Tone is available under the [MIT License](LICENSE). The bundled MediaRemoteAdapter is distributed under its [BSD 3-Clause License](Vendor/MediaRemoteAdapter/LICENSE). Both licenses are included in the DMG and the app bundle.
