import Foundation
import OpenCaptionsKit
import WhisperKit

public struct TranscriptionLanguage: Equatable, Sendable, Identifiable {
    public let code: String
    public let label: String
    public var id: String { code }
}

public enum TranscriptionLanguages {
    /// Every language the models accept, labelled in the device's language. The list is
    /// WhisperKit's own, so it cannot drift from what the models take.
    public static var all: [TranscriptionLanguage] {
        Constants.languageCodes.map { code in
            TranscriptionLanguage(
                code: code, label: Locale.current.localizedString(forLanguageCode: code) ?? code)
        }
        .sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }

    /// A model as the choice sees it (`TranscriptionChoice`): Apple's covers only the languages this iOS has
    /// it for.
    public static func choice(of model: SpeechModel) async -> TranscriptionChoice.Model {
        #if canImport(Speech) && compiler(>=6.2)
            if model.engine == .appleSpeech, #available(iOS 26.0, macOS 26.0, *) {
                let supported = await AppleSpeechTranscriber.supportedLanguageCodes()
                let codes = Constants.languageCodes.filter { supported.contains($0) }.sorted()
                return .init(id: model.id, languages: codes, recommendedFor: [])
            }
        #endif
        return model.choice
    }
}
