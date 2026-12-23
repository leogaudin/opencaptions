#if canImport(Speech) && compiler(>=6.2)
    import Foundation
    import Testing
    @testable import OpenCaptionsTranscription

    /// Apple's speech model comes per region, in no useful order.
    @Suite struct AppleSpeechRegionTests {
        let supported = ["en_IN", "en_GB", "en_US", "pt_PT", "pt_BR", "es_CL", "es_ES", "zh_TW", "zh_CN"].map(Locale.init(identifier:))

        @available(iOS 26.0, macOS 26.0, *)
        func region(_ code: String, own: [String]) -> String? {
            AppleSpeechTranscriber.region(of: code, among: supported, preferring: own.map(Locale.init(identifier:)))?.identifier
        }

        @Test func theUsersOwnRegionElseTheLanguagesMainOne() {
            guard #available(iOS 26.0, macOS 26.0, *) else { return }
            #expect(region("en", own: ["en_GB"]) == "en_GB")
            #expect(region("en", own: ["fr_FR", "en-IN"]) == "en_IN", "a second language of theirs")
            #expect(region("en", own: ["fr_FR"]) == "en_US" && region("pt", own: ["fr_FR"]) == "pt_BR")
            #expect(region("es", own: ["es_AR"]) == "es_ES", "their region is not offered")
            #expect(region("zh", own: []) == "zh_CN")
            #expect(region("ko", own: ["ko_KR"]) == nil)
        }
    }
#endif
