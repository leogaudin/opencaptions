import Foundation

/// What a transcription is asked for, chosen as the web chooses it, by the same code (the engine's
/// `choice::choose`): the spoken language first, from every language a model covers; then only the models
/// that cover it, one recommended. The sheet shows what this returns and keeps what was picked.
public struct TranscriptionChoice: Decodable, Equatable, Sendable {
    public struct Language: Decodable, Equatable, Sendable, Identifiable {
        public let code: String
        public let flag: String
        public var id: String { code }
    }

    /// The languages some model covers, in the order asked, each with its flag.
    public let languages: [Language]
    public let language: String
    /// The models that cover it, in the order asked.
    public let models: [String]
    public let recommended: String?
    /// The one to use: chosen now, else last used for this language, else the recommended one.
    public let model: String?

    /// A model as the choice sees it: the languages it covers (nil: any) and the ones it is recommended for
    /// (nil: any it covers that no other model is named for; empty: never).
    public struct Model: Encodable, Equatable, Sendable {
        public let id: String
        public let languages: [String]?
        public let recommendedFor: [String]?

        public init(id: String, languages: [String]?, recommendedFor: [String]?) {
            self.id = id
            self.languages = languages
            self.recommendedFor = recommendedFor
        }

        enum CodingKeys: String, CodingKey {
            case id, languages
            case recommendedFor = "recommended_for"
        }

        // A nil list is sent as null (any, or the model to fall back on), not left out.
        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encode(languages, forKey: .languages)
            try container.encode(recommendedFor, forKey: .recommendedFor)
        }
    }

    public struct Request: Encodable, Equatable, Sendable {
        public var models: [Model]
        /// Every language this device can name, in the order it lists them.
        public var languages: [String]
        public var language: String?
        /// Where to start when no language is chosen: the device's languages, best first.
        public var preferred: [String]
        public var model: String?
        /// The model last used for each language.
        public var remembered: [String: String]

        public init(
            models: [Model], languages: [String], language: String?, preferred: [String] = Locale.preferredLanguages,
            model: String? = nil, remembered: [String: String] = [:]
        ) {
            self.models = models
            self.languages = languages
            self.language = language
            self.preferred = preferred
            self.model = model
            self.remembered = remembered
        }
    }
}

extension SpeechModel {
    public var choice: TranscriptionChoice.Model {
        .init(id: id, languages: languages.map { $0.sorted() }, recommendedFor: recommendedFor.map { $0.sorted() })
    }
}

extension ServerCapabilities.Model {
    public var choice: TranscriptionChoice.Model {
        .init(id: id, languages: languages, recommendedFor: recommendedFor)
    }
}
