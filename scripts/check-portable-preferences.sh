#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
{ cat AppleApp/Sources/UI/Settings/PortablePreferences.swift; cat <<'SWIFT'
var backup: [String: Any] = ["app":"bitchord","version":1,"settings":[
 "autoplay":["type":"bool","value":"true"], "playback_speed":["type":"float","value":"1.25"],
 "unknown":["type":"string","value":"test"], "invalid":["type":"float","value":"nan"]]]
let allowed: Set<String> = ["autoplay","playback_speed","invalid"]
let result = PortablePreferences.android(backup, allowed: allowed)!
let values = try JSONDecoder().decode([String:String].self, from: Data(result.utf8))
precondition(values == ["autoplay":"true","playback_speed":"1.25"])
precondition(PortablePreferences.android(backup, allowed: []) == nil)
backup["version"] = 2
precondition(PortablePreferences.android(backup, allowed: allowed) == nil)
SWIFT
} | swift -
