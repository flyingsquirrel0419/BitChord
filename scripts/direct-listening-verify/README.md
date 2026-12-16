# Direct listening beta on iPhone and iPad

Use build 68 or later for public discovery. Open **Listen together** from Now Playing, choose **Private** (default) or **Public**, set the number of people including yourself, then **Start party**. Keep BitChord open. Join by invite or **Browse public parties**. Existing private invites still work.

Public hosts elect one temporary directory peer via PeerJS. It receives public names, full public invites, participant counts and limits. Browsers contact it only on request and can search results locally. Names are unverified. The list may be incomplete during host turnover, under restrictive NAT or if the directory peer is unreachable. Browsing exposes your network address to that peer. Private parties never register. Public parties start with host-only controls. Joining pauses your player and leaves its queue intact.

The room streams live Opus stereo audio from one BitChord native player. Try YouTube, a local track or an add-on. Separate playback paths such as the Apple Dolby player are outside the capture path. Audio may lag the player by several hundred milliseconds. Only share music you have permission to share.

From build 66, tap the people button in Now Playing to manage the room. Use the regular mini player or full player to pause, resume and skip. Scrub in Now Playing. Tap + to add a song and open Up Next to see the current song and up to seven upcoming songs. The sharing device must also run build 66 to support direct selection from the queue or search. From build 67, the listener looks up lyrics with their own enabled providers. Try a track change, a seek, pause, translation, a source change and a handoff. Check that locked guests can read lyrics without moving playback. Test normal and reduced motion while lyrics load. The sender’s embedded lyrics and video are not transmitted. For non-default playback speeds, update the sharing device to build 67 too.

Listeners can control playback, seek and add songs. The sharing device resolves add-on requests with its enabled sources using the title and artist. To play music stored only on your phone, choose **Share my player** and wait for the host to approve. Each player keeps its own queue. The host can take playback back or disable listener control.

## Connectivity and privacy

- No BitChord server is required. PeerJS Cloud handles signaling and Google STUN helps devices discover network addresses. Peers may learn one another's IP address. There is no TURN fallback. Some mobile, hotel or corporate networks may prevent a connection.
- Keep each private invite confidential. It contains a random room identifier and a 256-bit key in the fragment. BitChord passes only the identifier to PeerJS for routing. Anyone with the link can follow the room. End the room and create a new one to change the key.
- The WebRTC data channel carries encrypted audio, playback state, control requests and up to eight songs including the current song. Each channel uses a handshake and sequenced AES-GCM messages. No microphone audio, file paths, stream URLs or provider credentials are required. The host relays an approved guest’s stream to other guests.
- A host admits up to 98 guests (99 people total). Each listener consumes another outgoing audio stream. Test upload bandwidth and device load before hosting large parties. There is no host migration. Background suspension, interruptions and network changes can end a session. Rejoin with the same invite if the host is still connected.
- The bundled client is peerjs 1.5.5 from npm. The app runs the copy in DirectListening without downloading client scripts.

## Verification

Run the model checks from the repository root.

```sh
swiftc AppleApp/Sources/PlaybackSession/DirectRoom.swift scripts/direct-listening-verify/main.swift -o /tmp/check-direct
/tmp/check-direct
```

Run the browser checks with Chrome installed. Set CHROME to its executable path if necessary. The first test uses loopback signaling with no STUN. The optional second test contacts the production signaling and STUN services with a synthetic room.

```sh
deps=$(mktemp -d)
npm install --prefix "$deps" peer@1.0.2 puppeteer-core@26.1.0
export NODE_PATH="$deps/node_modules"
node scripts/direct-listening-verify/room.cjs
node scripts/direct-listening-verify/room.cjs --cloud
```

For device testing, use two iPhones on separate networks. Check a mid-song join, pause and resume, seeking in both directions, changing songs, switching to a local file, and leaving. Check add-on matching, host locking, handoff, leaving and rejoining. Confirm that the guest hears the local track without receiving a file path. Check the legacy server flow separately.

Build 70 shares a public YouTube Music artwork identifier for the current YouTube track. The listener fetches its own still cover. Older hosts fall back to a square crop of the video thumbnail. Compare the top edge and the fade below the cover on two phones with full-bleed artwork enabled. Skip rapidly and hand off playback. Verify that the last cover clears for a local song. Motion canvases, local images and add-on artwork are not shared.

### Direct audio jitter and diagnostics

From the repository root, run:

```sh
swiftc AppleApp/Sources/PlaybackSession/DirectAudioBuffer.swift scripts/direct-audio-verify/main.swift -o /tmp/direct-audio-check
/tmp/direct-audio-check
```

On two iPhones, join a direct party, play for a minute, pause, resume and switch sources.
Compare `Direct audio tx` (sender pump) and `Direct audio rx` (guest delivery)
over the same time range. The first packet and subsequent ten-second windows
report the largest inter-packet gap and count of gaps at least 120 ms long.
Guest counters accumulate per source. A drain is an empty render queue while
the last state expected playback. State updates can lag a pause. Relay drops
count skipped deliveries across connections, not lost network packets.
Test with Bluetooth and screen lock as well as speaker output.
