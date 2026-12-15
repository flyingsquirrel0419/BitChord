# Direct listening beta on iPhone and iPad

In **Listen together**, choose **Host a direct room**, play a YouTube track, and share the invite privately. The host can close the sheet and continue using BitChord. Keep the app open on both devices during testing.

Open the link on a second device or paste the whole link into **Paste a direct invite**. Choose **Join direct room** and confirm. A playing track replaces your current queue. To take back control, use **Leave direct room** or press play, pause, skip or seek yourself. Leaving stops synchronization and leaves the current audio under local control. Ending the room invalidates its link.

The host controls playback. The guest sees a preview of up to five upcoming YouTube songs. The guest loads each song independently when the host changes tracks. Source availability, buffering, audio output latency and different recordings can affect synchronization. This mode does not synchronize audio samples or AutoMix effects. The existing server mode remains available for collaborative queue editing.

## Connectivity and privacy

- No BitChord server is required. PeerJS Cloud handles signaling and Google STUN helps devices discover network addresses. Peers may learn one another's IP address. There is no TURN fallback. Some mobile, hotel or corporate networks may prevent a connection.
- Treat the full link as private. It contains a random room identifier and a 256-bit key in the fragment. BitChord passes only the identifier to PeerJS for routing. Anyone with the link can follow the room. End the room and create a new one to change the key.
- A WebRTC data channel carries AES-GCM encrypted requests and replies. Each guest requests a snapshot every 750 ms with a fresh challenge. The guest discards stale replies and estimates one-way delay using half the round trip time. The host sends YouTube IDs, titles, artist names, playback position and play/pause state. Audio files, stream URLs, cookies and local library tracks are excluded.
- A room supports up to nine guest connections. There is no host migration. Background suspension, interruptions and network changes can end a session. Rejoin with the same invite if the host is still connected.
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

For device testing, use two iPhones on separate networks. Check a mid-song join, pause and resume, seeking in both directions, changing songs, switching to a local file, and leaving. Confirm that private tracks do not appear on the guest. Check the legacy server flow separately.
