# Playback modes

[Documentation](README.md) · [Troubleshooting](TROUBLESHOOTING.md)

![Illustration comparing gapless playback, fixed crossfade, and a beat-aware overlap](../artwork/readme/playback-modes.svg)

| Mode | How to try it | What to listen for |
| --- | --- | --- |
| Gapless | Turn **AutoMix** off and set **Crossfade** to **0s**. Play two consecutive tracks from a continuous album in order. | No added pause between tracks. Silence already in the source will still play. |
| Crossfade | Turn **AutoMix** off and set a nonzero **Crossfade** duration. | The outgoing and incoming tracks overlap for the selected duration when both are ready. |
| AutoMix | Queue at least two tracks and turn on **AutoMix** in **Now Playing**. Leave playback running through the transition. | The transition adapts to track analysis instead of using one fixed overlap for every pair. |
| Song transition | In **Up Next**, press and hold anywhere on an upcoming song except the remove button. Drag to reorder within its section, or hold still to edit a transition. The menu shows the transition into that song. Choose **Let song finish** or expand **Crossfade** (4, 6 or 8 seconds) or **Silent gap** (1, 2 or 3 seconds). | Only this adjacent pair changes. **Use playback settings** restores the global behavior. |
| Smart Sequencing | Enable **Smart Sequencing** with **AutoMix**. | BitChord can reorder upcoming tracks for transitions. It takes priority over shuffle and preserves the order of manually queued tracks. |

For a quick comparison, use the same track pair, source, and output route. Let the first track end naturally in each mode. To check whether an optional AutoMix model matters, compare the same pair with and without that model instead of changing tracks too.

## Check the source and output separately

**Audio Pipeline** shows what BitChord receives and how it reaches the audio route. For example, FLAC at 48 kHz and an output at 44.1 kHz can both be correct: the source was lossless, and the output needed sample-rate conversion. A lossless source does not by itself establish bit-perfect output.

An add-on can offer a higher-quality copy after playback has started. BitChord still needs to match and verify the recording before switching. A successful add-on connection test does not establish that a particular song can be matched or streamed.

## Check system controls on the device

For a Lock Screen, Control Center, or headphone-button report, start a track, lock the device, and try pause and resume from the affected control. Note the output route and whether **Mix with Other Audio** was enabled, if that setting is available. Working in-app controls do not verify system controls.

Choose the transition before the handoff starts. Let song finish waits for the end of playable audio without adding silence. Existing trim and skip settings still apply. The queue remembers linked entries, even when the same song occurs twice. Moving the entries apart suspends the override. Repeat One and manual skips bypass it.

Custom transitions require the standard mixer and a prepared next song. Bit-perfect output and externally rendered tracks use their normal playback paths.
