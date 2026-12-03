import SwiftUI

/// What the screen in front offers the menu bar: the Mac's File menu acts on the window that has focus, so each
/// screen publishes the action it can do (nothing, where it cannot) and the menu item reads it.
extension FocusedValues {
    /// Choose a video file to import (the project list).
    @Entry var importVideo: MenuAction?
    /// Save the captioned video (an open project).
    @Entry var exportVideo: MenuAction?
    /// Play or pause the video (an open project).
    @Entry var togglePlayback: MenuAction?
    /// Replace a word everywhere in the captions (an open project with captions).
    @Entry var replaceWords: MenuAction?
}

/// An action a screen offers the menu bar. One is equal to any other: it reaches the screen's state
/// through references (its `@State`, its models), so a newer copy does what the older one did, and a
/// screen publishing it again on every update does not make the menu bar redraw. Whether there is
/// one at all (the item enabled or not) is what changes.
struct MenuAction: Equatable {
    let perform: @MainActor () -> Void

    static func == (_: MenuAction, _: MenuAction) -> Bool { true }

    @MainActor func callAsFunction() { perform() }
}

#if os(macOS)
    /// The Mac's menu bar: File gains Import Video and Export, Edit gains Replace Words (where Mac apps keep Find
    /// and Replace), and the playback has a menu item (the Space bar
    /// does the same, but only where no text field is taking the typing, which a menu shortcut cannot tell).
    struct AppCommands: Commands {
        @FocusedValue(\.importVideo) private var importVideo
        @FocusedValue(\.exportVideo) private var exportVideo
        @FocusedValue(\.togglePlayback) private var togglePlayback
        @FocusedValue(\.replaceWords) private var replaceWords

        var body: some Commands {
            CommandGroup(replacing: .newItem) {
                Button("Import Video…") { importVideo?() }
                    .keyboardShortcut("o")
                    .disabled(importVideo == nil)
            }
            CommandGroup(after: .newItem) {
                Button("Export…") { exportVideo?() }
                    .keyboardShortcut("e")
                    .disabled(exportVideo == nil)
            }
            CommandGroup(after: .textEditing) {
                Button("Replace Words…") { replaceWords?() }
                    .keyboardShortcut("f", modifiers: [.command, .option])
                    .disabled(replaceWords == nil)
            }
            CommandMenu("Playback") {
                Button("Play/Pause") { togglePlayback?() }
                    .disabled(togglePlayback == nil)
            }
        }
    }
#endif
