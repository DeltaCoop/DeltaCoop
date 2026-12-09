//! English / Russian strings (src/i18n/*.json). `t("key")` looks up the current language,
//! falls back to English, then to the key itself (visible, so a missing string is noticed).
use std::collections::HashMap;
use std::sync::{OnceLock, RwLock};

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Lang { En, Ru }

impl Lang {
    pub fn code(self) -> &'static str { match self { Lang::En => "en", Lang::Ru => "ru" } }
    pub fn from_code(c: &str) -> Lang { if c == "ru" { Lang::Ru } else { Lang::En } }
}

static LANG: RwLock<Lang> = RwLock::new(Lang::En);

fn dict(l: Lang) -> &'static HashMap<String, String> {
    static EN: OnceLock<HashMap<String, String>> = OnceLock::new();
    static RU: OnceLock<HashMap<String, String>> = OnceLock::new();
    match l {
        Lang::En => EN.get_or_init(|| serde_json::from_str(include_str!("i18n/en.json")).expect("en.json")),
        Lang::Ru => RU.get_or_init(|| serde_json::from_str(include_str!("i18n/ru.json")).expect("ru.json")),
    }
}

pub fn set(l: Lang) { *LANG.write().unwrap() = l; }
pub fn get() -> Lang { *LANG.read().unwrap() }

/// Windows UI language → initial launcher language.
pub fn system_default() -> Lang {
    extern "system" { fn GetUserDefaultUILanguage() -> u16; }
    let id = unsafe { GetUserDefaultUILanguage() };
    if id & 0x3ff == 0x19 { Lang::Ru } else { Lang::En }
}

pub fn t(key: &str) -> String {
    let l = get();
    dict(l).get(key).or_else(|| dict(Lang::En).get(key)).cloned().unwrap_or_else(|| key.to_string())
}

/// `t` with `{name}` placeholders.
pub fn tf(key: &str, vars: &[(&str, &str)]) -> String {
    let mut s = t(key);
    for (k, v) in vars { s = s.replace(&format!("{{{k}}}"), v); }
    s
}
