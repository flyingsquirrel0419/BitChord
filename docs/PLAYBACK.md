# Playback modes

[Documentation](README.md) · [Troubleshooting](TROUBLESHOOTING.md)

![Illustration comparing gapless playback, fixed crossfade, and a beat-aware overlap](../artwork/readme/playback-modes.svg)

| Mode | How to try it | What to listen for |
| --- | --- | --- |
| Gapless | Turn **AutoMix** off and set **Crossfade** to **0s**. Play two consecutive tracks from a continuous album in order. | No added pause between tracks. Silence already in the source will still play. |
| Crossfade | Turn **AutoMix** off and set a nonzero **Crossfade** duration. | The outgoing and incoming tracks overlap for the selected duration when both are ready. |
| AutoMix | Queue at least two tracks and turn on **AutoMix** in **Now Playing**. Leave playback running through the transition. | The transition adapts to track analysis instead of using one fixed overlap for every pair. |
| Smart Sequencing | Enable **Smart Sequencing** with **AutoMix**. | BitChord can reorder upcoming tracks for transitions. It takes priority over shuffle and preserves the order of manually queued tracks. |

For a quick comparison, use the same track pair, source, and output route. Let the first track end naturally in each mode. To check whether an optional AutoMix model matters, compare the same pair with and without that model instead of changing tracks too.

## Sing along

Tap the microphone in **Lyrics** or open **Settings → Sound & Quality → Sound Processing → Karaoke**. Switch on Karaoke to reduce centered vocals immediately. Stereo reduction may also soften centered instruments. Move **Vocal reduction** to 0% to hear the original vocals. **Pitch** changes the key in semitones and **Speed** changes the tempo. Both settings persist independently of the Karaoke switch.

With the optional Open-Unmix vocal model installed, BitChord processes complete local, downloaded or cached recordings up to ten minutes long on the device. It fades in the AI mix automatically and keeps the vocal estimate in memory for the current recording. The original file and queue stay unchanged. If separation is unavailable, stereo reduction continues.

Karaoke works independently of the sound mode. Transparent USB playback, exclusive bit-perfect output and the Apple Dolby renderer bypass vocal reduction.

## Play a Spotify playlist

Open **Spotify Library** from **Library** or the iPad **Playlists** page. It uses the existing optional Spotify Canvas connection. Search for a playlist and open it to match its tracks on YouTube Music.

Tap a matched song, **Play**, or **Shuffle** to queue the matches available at that moment. Wait for the progress bar to finish to include every match. Missing and uncertain matches stay out of the queue. Playback does not import or modify the playlist.

## Check the source and output separately

**Audio Pipeline** shows what BitChord receives and how it reaches the audio route. For example, FLAC at 48 kHz and an output at 44.1 kHz can both be correct: the source was lossless, and the output needed sample-rate conversion. A lossless source does not by itself establish bit-perfect output.

An add-on can offer a higher-quality copy after playback has started. BitChord still needs to match and verify the recording before switching. A successful add-on connection test does not establish that a particular song can be matched or streamed.

## Bluetooth Autoplay

On iPhone and iPad, choose **Settings → Playback → Bluetooth Autoplay**.

- **Off** is the default. Connecting a device leaves playback paused.
- **Resume on Reconnect** resumes a track paused by losing headphones or car audio if a Bluetooth media output or car audio connects within five minutes. A manual pause cancels the request. This preserves the behavior of the previous **Resume on Bluetooth** setting.
- **Play on Connection** plays the loaded track on a new connection, even if you paused it yourself before connecting.

BitChord must still be running with an active audio session. Opening the app with headphones already connected or restoring a saved queue does not start playback. BitChord waits for a single supported output and skips automatic playback when other audio is playing. You can cancel a pending start by pressing Pause.

## Check system controls on the device

For a Lock Screen, Control Center, or headphone-button report, start a track, lock the device, and try pause and resume from the affected control. Note the output route and whether **Mix with Other Audio** was enabled, if that setting is available. Working in-app controls do not verify system controls.
