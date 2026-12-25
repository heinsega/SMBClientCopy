// File: src/main.swift
// SMBClientCopy - SMB same-share client-side copy tool for macOS
// Copyright (C) 2026 heinsega
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
