import OpenCaptionsKit
import SwiftUI

/// Asks before a preset from a link joins the user's own: opening a link is not yet wanting it.
struct SharedPresetConfirmation: ViewModifier {
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content
            .alert(
                "Add the preset “\(app.pendingPreset?.name ?? "")”?",
                isPresented: Binding(get: { app.pendingPreset != nil }, set: { if !$0 { app.pendingPreset = nil } }),
                presenting: app.pendingPreset
            ) { preset in
                Button("Cancel", role: .cancel) {}
                Button("Add") { app.keep(preset) }
            } message: { _ in
                Text("It is kept with your own presets, to use on any video.")
            }
            .alert(
                "Could not add the preset.",
                isPresented: Binding(get: { app.presetProblem != nil }, set: { if !$0 { app.presetProblem = nil } })
            ) {
                Button("OK") {}
            } message: {
                Text(app.presetProblem ?? "")
            }
    }
}

extension SavedPresets {
    /// Why a preset was not saved, in words.
    static func explain(_ error: Error) -> String {
        switch error {
        case Failure.emptyName: String(localized: "A preset needs a name.")
        case Failure.full:
            String(localized: "You have saved as many presets as there is room for. Delete one to save another.")
        default: error.localizedDescription
        }
    }
}
