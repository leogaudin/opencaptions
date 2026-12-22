//! A preset as a link: its name and the whole style, in the part of an address after the `#`, which
//! a browser never sends. Nothing is stored anywhere, so a link needs no account and cannot expire.
//!
//! The code is the unpadded URL-safe base64 of a JSON list: the format's number, the name, then the
//! style's values in the order of `style_fields.json`, which is the API's schema (its test holds the
//! two equal). Fields are only ever added at its end, so an older link is a shorter list and what it
//! lacks takes its default, and a newer link's extra values are left out.
//!
//! A link can come from anyone: every value is held to the schema's limits before it is a style.

use std::sync::LazyLock;

use serde::{Deserialize, Serialize};
use serde_json::{Map, Value, json};

use crate::model::Style;

const FORMAT: u64 = 1;
/// Where a shared preset opens: the page draws it, and offers to open it in the app.
const PAGE: &str = "https://opencaptions.app/preset/#";
const NAME_LENGTH: usize = 60;
const FONT_LENGTH: usize = 100;
/// Several times what the longest preset takes.
const CODE_LENGTH: usize = 8192;

#[derive(Clone, Debug, PartialEq, Deserialize, Serialize)]
pub struct SharedPreset {
    pub name: String,
    pub config: Map<String, Value>,
}

/// One value of a style, as the JSON schema describes it.
#[derive(Deserialize)]
struct Field {
    key: String,
    #[serde(flatten)]
    rule: Rule,
    default: Value,
}

#[derive(Deserialize)]
struct Rule {
    r#type: String,
    minimum: Option<f64>,
    maximum: Option<f64>,
    pattern: Option<String>,
    #[serde(rename = "minItems", default)]
    min_items: usize,
    #[serde(rename = "maxItems", default)]
    max_items: usize,
    items: Option<Box<Rule>>,
    r#enum: Option<Vec<String>>,
}

static FIELDS: LazyLock<Vec<Field>> = LazyLock::new(|| {
    serde_json::from_str(include_str!("style_fields.json")).expect("style_fields.json is valid")
});

impl Rule {
    fn allows(&self, value: &Value) -> bool {
        match self.r#type.as_str() {
            "boolean" => value.is_boolean(),
            "integer" => value.is_i64() && self.in_range(value),
            "number" => self.in_range(value),
            "array" => value.as_array().is_some_and(|list| {
                (self.min_items..=self.max_items).contains(&list.len())
                    && self
                        .items
                        .as_ref()
                        .is_some_and(|rule| list.iter().all(|v| rule.allows(v)))
            }),
            _ => value
                .as_str()
                .is_some_and(|text| match (&self.r#enum, &self.pattern) {
                    (Some(names), _) => names.iter().any(|n| n == text),
                    // The schema's two patterns are both colours, with or without their opacity.
                    (_, Some(pattern)) => is_color(text, pattern.ends_with("?$")),
                    _ => is_line(text, FONT_LENGTH),
                }),
        }
    }

    fn in_range(&self, value: &Value) -> bool {
        value.as_f64().is_some_and(|n| {
            n >= self.minimum.unwrap_or(f64::MIN) && n <= self.maximum.unwrap_or(f64::MAX)
        })
    }
}

fn is_color(text: &str, opacity: bool) -> bool {
    text.strip_prefix('#').is_some_and(|hex| {
        (hex.len() == 6 || (opacity && hex.len() == 8))
            && hex.bytes().all(|b| b.is_ascii_hexdigit())
    })
}

/// Something to show on one line: not empty, not endless, nothing invisible that breaks it.
fn is_line(text: &str, longest: usize) -> bool {
    !text.trim().is_empty() && text.chars().count() <= longest && !text.contains(char::is_control)
}

/// `preset` with only the style's own fields, each checked.
fn checked(preset: &SharedPreset) -> Result<SharedPreset, String> {
    let name = preset.name.trim();
    if !is_line(name, NAME_LENGTH) {
        return Err("the preset's name is empty, too long or not one line".to_owned());
    }
    let mut config = Map::new();
    for field in FIELDS.iter() {
        let value = preset.config.get(&field.key).unwrap_or(&field.default);
        if !field.rule.allows(value) {
            return Err(format!("{} cannot be {value}", field.key));
        }
        config.insert(field.key.clone(), value.clone());
    }
    // The schema may know a look this build cannot draw.
    Style::deserialize(Value::Object(config.clone())).map_err(|e| e.to_string())?;
    Ok(SharedPreset {
        name: name.to_owned(),
        config,
    })
}

/// The link that gives `preset` to someone else.
pub fn link(preset: &SharedPreset) -> Result<String, String> {
    let preset = checked(preset)?;
    let mut values = vec![json!(FORMAT), json!(preset.name)];
    values.extend(FIELDS.iter().map(|f| short(&preset.config[&f.key])));
    let text = serde_json::to_string(&values).map_err(|e| e.to_string())?;
    Ok(format!("{PAGE}{}", encode(text.as_bytes())))
}

/// The preset a link holds: the page's address, the app's own, or the code alone.
pub fn open(link: &str) -> Result<SharedPreset, String> {
    let code = link.trim().rsplit('#').next().unwrap_or_default();
    if code.len() > CODE_LENGTH {
        return Err("the link is too long to be a preset".to_owned());
    }
    let bytes = decode(code).ok_or("the link is not a preset, or part of it is missing")?;
    let values: Vec<Value> = serde_json::from_slice(&bytes).map_err(|e| e.to_string())?;
    let [format, Value::String(name), style @ ..] = values.as_slice() else {
        return Err("the link is not a preset".to_owned());
    };
    if format.as_u64() != Some(FORMAT) {
        return Err("the link was made by a newer version".to_owned());
    }
    let config = FIELDS
        .iter()
        .map(|f| f.key.clone())
        .zip(style.iter().cloned())
        .collect();
    checked(&SharedPreset {
        name: name.clone(),
        config,
    })
}

/// A number to the thousandth, which no eye can tell from the whole of it: 0.8, not 0.800000011920929.
fn short(value: &Value) -> Value {
    match value.as_f64() {
        Some(n) if !value.is_i64() => {
            let rounded = (n * 1000.0).round() / 1000.0;
            if rounded.fract() == 0.0 {
                json!(rounded as i64)
            } else {
                json!(rounded)
            }
        }
        _ => value.clone(),
    }
}

const ALPHABET: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";

fn encode(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let n = chunk.iter().fold(0u32, |n, b| n << 8 | u32::from(*b)) << (8 * (3 - chunk.len()));
        for i in 0..=chunk.len() {
            out.push(char::from(ALPHABET[(n >> (18 - 6 * i) & 63) as usize]));
        }
    }
    out
}

fn decode(text: &str) -> Option<Vec<u8>> {
    let mut out = Vec::with_capacity(text.len() * 3 / 4);
    for chunk in text.trim_end_matches('=').as_bytes().chunks(4) {
        if chunk.len() == 1 {
            return None;
        }
        let mut n = 0u32;
        for b in chunk {
            n = n << 6 | ALPHABET.iter().position(|a| a == b)? as u32;
        }
        n <<= 6 * (4 - chunk.len());
        out.extend_from_slice(&n.to_be_bytes()[1..chunk.len()]);
    }
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn preset(name: &str, changes: Value) -> SharedPreset {
        let mut config: Map<String, Value> = FIELDS
            .iter()
            .map(|f| (f.key.clone(), f.default.clone()))
            .collect();
        config.extend(changes.as_object().unwrap().clone());
        SharedPreset {
            name: name.to_owned(),
            config,
        }
    }

    /// Equal as the numbers they are: a whole one comes back without its ".0".
    fn assert_same(opened: &SharedPreset, made: &SharedPreset) {
        assert_eq!(opened.name, made.name);
        for (key, value) in &made.config {
            let same = match (value.as_f64(), opened.config[key].as_f64()) {
                (Some(a), Some(b)) => (a - b).abs() < 0.001,
                _ => *value == opened.config[key],
            };
            assert!(same, "{key} {value} became {}", opened.config[key]);
        }
    }

    fn code(values: &Value) -> String {
        encode(values.to_string().as_bytes())
    }

    #[test]
    fn a_link_gives_back_the_preset_it_was_made_from() {
        let made = preset(
            "Été 🎧 подкаст",
            json!({"font": "Bebas Neue", "font_size": 90, "animation": "ripple", "position_y": 0.8,
                   "highlight_colors": ["#4FD1FF", "#FF0000"], "italic": true, "letter_spacing": -0.05}),
        );
        let link = link(&made).unwrap();
        assert!(
            link.starts_with(PAGE) && link.len() < 700,
            "{} {link}",
            link.len()
        );
        assert_same(&open(&link).unwrap(), &made);
        let code = link.rsplit('#').next().unwrap();
        assert_same(&open(code).unwrap(), &made);
        assert_same(
            &open(&format!(" opencaptions://preset#{code}\n")).unwrap(),
            &made,
        );
    }

    #[test]
    fn every_length_survives_the_code() {
        for n in 0..9u8 {
            let bytes: Vec<u8> = (0..n).map(|i| 250 - i * 31).collect();
            assert_eq!(decode(&encode(&bytes)).unwrap(), bytes);
        }
        assert_eq!(encode(&[0xfb, 0xff]), "-_8");
    }

    /// Phones hand over 0.8 as 0.800000011920929, which would double the link.
    #[test]
    fn numbers_are_cut_to_the_thousandth() {
        let made = preset(
            "a",
            json!({"position_y": 0.800000011920929, "stretch": 1.0000001}),
        );
        let opened = open(&link(&made).unwrap()).unwrap();
        assert_eq!(opened.config["position_y"], json!(0.8));
        assert_eq!(opened.config["stretch"], json!(1));
    }

    #[test]
    fn a_link_from_another_version_is_read_as_far_as_it_is_known() {
        let older = open(&code(&json!([1, "Old", "Inter", 80]))).unwrap();
        assert_eq!(
            older.config,
            preset("", json!({"font": "Inter", "font_size": 80})).config
        );

        let made = preset("New", json!({}));
        let text = decode(link(&made).unwrap().rsplit('#').next().unwrap()).unwrap();
        let mut values: Vec<Value> = serde_json::from_slice(&text).unwrap();
        values.push(json!("something not invented yet"));
        assert_eq!(open(&code(&json!(values))).unwrap().name, "New");
        values[0] = json!(2);
        assert!(open(&code(&json!(values))).unwrap_err().contains("newer"));
    }

    #[test]
    fn what_a_link_may_not_hold_is_refused() {
        for bad in [
            json!([1, "a", "Inter", 1e9]),
            json!([1, "a", "Inter", 64, "red"]),
            json!([1, "a", "Inter", 64, "#FFFFFF00"]),
            json!([1, "a", "Inter", 64, "#FFFFFF", []]),
            json!([1, "a", "Inter\nInter"]),
            json!([1, "a", "", 64]),
            json!([1, "  "]),
            json!([1, "a".repeat(61)]),
            json!([1]),
            json!({"name": "a"}),
        ] {
            assert!(open(&code(&bad)).is_err(), "{bad}");
        }
        for text in [
            "",
            "#",
            "https://opencaptions.app/preset/",
            "a",
            "é",
            &"A".repeat(9000),
        ] {
            assert!(open(text).is_err(), "{text}");
        }
        assert!(link(&preset("a", json!({"animation": "not a look"}))).is_err());
    }

    #[test]
    fn every_built_in_preset_can_be_shared() {
        let presets: Vec<SharedPreset> =
            serde_json::from_str(include_str!("../../web/src/lib/presets.json")).unwrap();
        for p in presets {
            let opened = open(&link(&p).unwrap()).unwrap();
            assert_same(&opened, &p);
        }
    }
}
