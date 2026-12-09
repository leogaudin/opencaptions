//! What a transcription is asked for, chosen the same way by the web, the iPhone and Mac app and the
//! agent: the spoken language first, from every language a model covers; then only the models that
//! cover it, one of them recommended. Which model is recommended is data each model carries
//! (`recommended_for`), written from the measurements in docs/project/speech-model-benchmarks.md, so a
//! surface only shows what this returns.

use std::collections::HashMap;
use std::sync::LazyLock;

use serde::{Deserialize, Serialize};

/// A model to choose from: the languages it covers (`None`: any) and the ones it is the one to use for.
#[derive(Clone, Debug, Deserialize)]
pub struct Model {
    pub id: String,
    #[serde(default)]
    pub languages: Option<Vec<String>>,
    /// The languages to recommend it for; `None` for any it covers that no other model is named for
    /// (the model to fall back on); missing or empty, never.
    #[serde(default = "never")]
    pub recommended_for: Option<Vec<String>>,
}

fn never() -> Option<Vec<String>> {
    Some(vec![])
}

impl Model {
    fn covers(&self, language: &str) -> bool {
        self.languages
            .as_ref()
            .is_none_or(|l| l.iter().any(|c| c == language))
    }
}

#[derive(Debug, Deserialize)]
pub struct Request {
    /// The models offered here, in the order they are shown.
    pub models: Vec<Model>,
    /// Every language this surface can name, in the order it lists them.
    pub languages: Vec<String>,
    /// The language chosen, if any.
    #[serde(default)]
    pub language: Option<String>,
    /// Languages to start from when none is chosen, best first: the one used last, then the device's
    /// or the browser's (a tag such as `pt-BR` counts as `pt`).
    #[serde(default)]
    pub preferred: Vec<String>,
    /// The model chosen now, if any.
    #[serde(default)]
    pub model: Option<String>,
    /// The model last used for a language, by language.
    #[serde(default)]
    pub remembered: HashMap<String, String>,
}

#[derive(Debug, PartialEq, Serialize)]
pub struct Language {
    pub code: String,
    pub flag: String,
}

#[derive(Debug, PartialEq, Serialize)]
pub struct Choice {
    /// The languages some model covers, in the request's order, each with its flag.
    pub languages: Vec<Language>,
    pub language: String,
    /// The models that cover it, in the request's order.
    pub models: Vec<String>,
    pub recommended: Option<String>,
    /// The model to use: the one chosen now, else the one last used for this language, else the
    /// recommended one (each only if it covers the language).
    pub model: Option<String>,
}

pub fn choose(request: &Request) -> Choice {
    let covered = |code: &str| request.models.iter().any(|m| m.covers(code));
    let languages: Vec<&String> = request.languages.iter().filter(|c| covered(c)).collect();
    let offered = |code: &str| languages.iter().any(|c| *c == code);
    let base = |tag: &str| tag.split(['-', '_']).next().unwrap_or(tag).to_lowercase();
    let language = request
        .language
        .iter()
        .chain(&request.preferred)
        .map(|tag| if offered(tag) { tag.clone() } else { base(tag) })
        .find(|code| offered(code))
        .or_else(|| languages.first().map(|c| (*c).clone()))
        .unwrap_or_default();

    let models: Vec<&Model> = request
        .models
        .iter()
        .filter(|m| m.covers(&language))
        .collect();
    let named = |m: &&&Model| {
        m.recommended_for
            .as_ref()
            .is_some_and(|l| l.contains(&language))
    };
    let fallback = |m: &&&Model| m.recommended_for.is_none();
    let recommended = models
        .iter()
        .find(named)
        .or_else(|| models.iter().find(fallback))
        .or(models.first());
    let recommended = recommended.map(|m| m.id.clone());
    let usable = |id: &&String| models.iter().any(|m| &m.id == *id);
    let model = request
        .model
        .as_ref()
        .filter(usable)
        .or(request.remembered.get(&language).filter(usable))
        .cloned()
        .or(recommended.clone());

    Choice {
        languages: languages
            .into_iter()
            .map(|c| Language {
                code: c.clone(),
                flag: flag(c),
            })
            .collect(),
        language,
        models: models.into_iter().map(|m| m.id.clone()).collect(),
        recommended,
        model,
    }
}

/// The flag of the country most associated with a language: a landmark in a list, not a claim. A
/// globe for a language with no country of its own.
pub fn flag(code: &str) -> String {
    if code == "cy" {
        return "\u{1F3F4}\u{E0067}\u{E0062}\u{E0077}\u{E006C}\u{E0073}\u{E007F}".into(); // Wales
    }
    match REGIONS.get(code) {
        Some(region) => region
            .chars()
            .map(|c| char::from_u32(0x1F1E6 + c as u32 - 'A' as u32).unwrap_or(c))
            .collect(),
        None => "\u{1F310}".into(),
    }
}

/// The country a language's flag stands for, where it has a natural one.
static REGIONS: LazyLock<HashMap<String, String>> = LazyLock::new(|| {
    serde_json::from_str(include_str!("language-regions.json")).unwrap_or_default()
});

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    /// The phone's list: Parakeet for its European languages, Cohere for the Asian ones Parakeet lacks,
    /// Whisper Large for everything else, and two models never recommended.
    fn request(extra: serde_json::Value) -> Request {
        let mut r = json!({
            "models": [
                {"id": "small", "languages": null},
                {"id": "cohere", "languages": ["en", "fr", "ja", "ko"], "recommended_for": ["ja", "ko"]},
                {"id": "large", "languages": null, "recommended_for": null},
                {"id": "parakeet", "languages": ["en", "fr", "uk"], "recommended_for": ["en", "fr", "uk"]},
            ],
            "languages": ["en", "fr", "ja", "ko", "uk", "tr"],
        });
        r.as_object_mut()
            .unwrap()
            .extend(extra.as_object().unwrap().clone());
        serde_json::from_value(r).unwrap()
    }

    #[test]
    fn each_language_gets_the_model_named_for_it_else_the_one_to_fall_back_on() {
        let for_ = |l: &str| choose(&request(json!({"language": l}))).recommended;
        assert_eq!(
            for_("fr").as_deref(),
            Some("parakeet"),
            "named, though listed after the others"
        );
        assert_eq!(for_("ja").as_deref(), Some("cohere"));
        assert_eq!(for_("tr").as_deref(), Some("large"), "named by none");
    }

    #[test]
    fn only_the_models_that_cover_the_language_are_offered() {
        let choice = choose(&request(json!({"language": "uk"})));
        assert_eq!(choice.models, ["small", "large", "parakeet"]);
        assert_eq!(choice.model.as_deref(), Some("parakeet"));
    }

    #[test]
    fn a_model_chosen_now_or_last_time_wins_over_the_recommendation_if_it_covers_the_language() {
        let remembered = json!({"en": "large", "ja": "parakeet"});
        let en = choose(&request(
            json!({"language": "en", "remembered": remembered}),
        ));
        assert_eq!(en.model.as_deref(), Some("large"));
        assert_eq!(en.recommended.as_deref(), Some("parakeet"), "still marked");
        let ja = choose(&request(
            json!({"language": "ja", "remembered": remembered}),
        ));
        assert_eq!(
            ja.model.as_deref(),
            Some("cohere"),
            "Parakeet has no Japanese"
        );
        let now = choose(&request(
            json!({"language": "en", "model": "small", "remembered": remembered}),
        ));
        assert_eq!(now.model.as_deref(), Some("small"));
    }

    #[test]
    fn the_language_starts_at_the_one_chosen_else_the_preferred_else_the_first() {
        let start = |extra| choose(&request(extra)).language;
        assert_eq!(start(json!({"language": "ko", "preferred": ["fr"]})), "ko");
        assert_eq!(
            start(json!({"language": "xx", "preferred": ["xx", "fr-CA", "en"]})),
            "fr"
        );
        assert_eq!(start(json!({})), "en");
    }

    #[test]
    fn a_language_no_model_covers_is_not_listed() {
        let only_parakeet = json!({"models": [{"id": "parakeet", "languages": ["en", "uk"]}]});
        let choice = choose(&request(only_parakeet));
        let codes: Vec<_> = choice.languages.iter().map(|l| l.code.as_str()).collect();
        assert_eq!(codes, ["en", "uk"]);
        assert_eq!(
            choice.recommended.as_deref(),
            Some("parakeet"),
            "the only one there is"
        );
    }

    #[test]
    fn flags_stand_for_a_country_or_a_globe() {
        assert_eq!(flag("ja"), "🇯🇵");
        assert_eq!(flag("pt"), "🇧🇷");
        assert_eq!(flag("eo"), "🌐");
        assert_eq!(REGIONS.len(), 98, "the whole list reads");
    }
}
