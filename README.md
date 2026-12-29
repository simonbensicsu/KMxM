# KMxM

An iPhone app for runners that plays the song you picked at the exact kilometer you picked it for.

Choose a race, choose a base playlist, and assign songs to kilometers ("this one at 7, that one at 20.5"). While you run, the app measures your distance and switches songs on its own, then goes back to the playlist.

<p>
  <img src="docs/plan.png" width="250" alt="Plan screen: race, base playlist and a song for each kilometer">
  <img src="docs/race.png" width="250" alt="Run screen: large distance counter and the song playing now">
  <img src="docs/finder.png" width="250" alt="Race finder: races near New York in March 2027">
  <img src="docs/chorus.png" width="250" alt="Chorus screen: the song starts at 0:45">
  <img src="docs/message.png" width="250" alt="Voice message screen: choose the kilometer and who it is from">
</p>

*Screenshots use sample songs and a simulated run.*

## Why I built it

KMxM comes from my passion for running, and from needing that extra push when a run gets hard. The right song at the right moment can give me that push, so I wanted to choose in advance exactly where it would come.

## What it does

- **Songs by distance.** Each song plays once when you reach its kilometer. Decimals work (7.5 km).
- **Start at the chorus.** Pick the exact second where a song begins.
- **Voice messages.** Record a message from family or friends for any kilometer, or send an audio file to KMxM from another app's share menu. The music gets quieter while it plays.
- **Works offline during the run.** It uses GPS and songs downloaded in Apple Music.
- **Built to keep running with the screen locked.**
- **Recovers from failures.** If a song doesn't start, it retries and then falls back to the playlist. If the app closes mid-run, it picks up where it was without repeating songs.
- **Race finder.** Search by city and month and set up your plan from the result.
- **Simulation mode.** Test your whole plan at home at any speed.
- **Run log.** Shows when each song played and the time at each kilometer.
- **English and Spanish.**

## How it works

| Part | Role |
|---|---|
| [`Core/Motor.swift`](Core/Motor.swift) | Decides which song plays, and handles retries and recovery. It knows nothing about GPS or Apple Music. |
| [`Core/Medidor.swift`](Core/Medidor.swift) | Turns raw GPS points into distance, discarding imprecise points, jumps and jitter. |
| [`Core/Carreras.swift`](Core/Carreras.swift) | Reads three race calendars and merges duplicates. |
| [`App/Fuentes.swift`](App/Fuentes.swift) | Distance sources behind one protocol: GPS and simulation today, a Garmin watch later. |
| [`App/Voz.swift`](App/Voz.swift) | Plays voice messages over the music and records new ones. |
| [`Compartir/`](Compartir) | Share extension that receives audio from other apps. |
| [`App/MusicaApple.swift`](App/MusicaApple.swift) | Controls the Music app through Apple's MediaPlayer framework. |

Two decisions worth explaining:

- **A song is marked as played before the music starts.** If the app is killed at that instant, it won't play the same song twice after recovery.
- **The playlist is queued behind each song.** The return to the playlist doesn't depend on the app being awake at that moment.

Built with Swift and SwiftUI, with no third-party libraries. Names and comments in the code are in Spanish.

## Status

This is a personal project, not an App Store release.

- 44 automated tests cover the song engine, voice messages, GPS filter, race parsers and saved data.
- On an iPhone 16 Pro Max, in a simulated run with real music, both programmed songs started within about a second, and the run recovered after the app was force-closed. A song set to start at 0:45 began there, and voice messages played with the app in the background. Audio sent from another app's share menu was received and saved to the plan.
- Real-world GPS accuracy and battery use on a long run still need to be measured outdoors.

**Next:** read distance from a Garmin watch over Bluetooth.

## Run it

You need a Mac with a recent version of Xcode. It was built with Xcode 27.3 and targets iOS 17 or later.

1. Open `KmMusica.xcodeproj`.
2. Under *Signing & Capabilities*, choose your own team for both targets. Then replace `com.example.kmxm` with your own identifier in the bundle identifiers and in the `GRUPO_APP` build setting.
3. Run it on an iPhone. The simulator has no Apple Music library, so real playback needs a phone.

Run the tests with:

```bash
swift test
```

## How it was built

I defined how the app should behave, made the design choices and tried it on my own iPhone. The code was written with [Claude Code](https://claude.com/claude-code), Anthropic's AI coding tool.

## Race data

Listings come from [RunSignup](https://runsignup.com), [AIMS](https://aims-worldrunning.org) and [RunDida](https://rundida.com) (CC BY 4.0). Not affiliated with them, or with Apple or Garmin.
