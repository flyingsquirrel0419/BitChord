#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/../AppleApp/Sources/UI"
test "$(grep -c '^ *presentAccount()' AccountProfileSheet.swift)" = 2
grep -q 'appModel.accountPresented = true' AccountProfileSheet.swift
grep -q 'get: { appModel.accountPresented }' RootView.swift
grep -q 'AccountProfileSheet(scopedAccountId: auth.listeningAs?.id)' RootView.swift
grep -q 'Text("Settings")' AccountProfileSheet.swift
grep -q 'auth.stepProfile(forward: value.translation.height' AccountProfileSheet.swift
