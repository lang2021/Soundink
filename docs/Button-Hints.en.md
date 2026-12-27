# Button hints · V0.17.1

[Chinese review draft](Button-Hints.md)

## Feature map

In the active Soundink window, hover over an enabled recording, local review, copy, history, document, formatting, sidebar or playback control. The first hint has a 150 ms delay. Moving to another supported control within 350 ms of dismissal skips that delay. Moving within an icon and its button keeps the same hint. Leaving, clicking, scrolling, pressing a key or losing window focus dismisses it. The hint ignores clicks and stays inside the workspace. Accessibility labels remain available without a hover.

## UI-03 · First occurrence on 2026-12-27

The top bar mixed SwiftUI help and HTML title attributes. Web labels were attached to nested spans. Some sidebar buttons only had accessible names. Consequently, hover timing and coverage were inconsistent. We did not establish a main thread stall. A first prototype inserted a subview directly into the SwiftUI host and triggered a view hierarchy warning. The window now owns a dedicated SwiftUI overlay. ButtonHint.swift receives passive native tracking events and buttonHints.ts forwards whole button bounds through LocalWebBridge. This avoids clipping in short web views without changing system preferences.

Use ReadingTests.testButtonHintsAcrossNativeAndWebControls in an isolated window. Verify a brief pass shows nothing, adjacent labels switch promptly, moving inside SVG content preserves the hint, exiting or losing focus cancels pending display, and the overlay cannot intercept clicks. ReadingTests covers all 19 formatting actions and document controls. SidebarTests covers the add and settings controls and divider dragging. Use window events instead of moving the desktop pointer.
