//! Catálogo de packs de idioma de TinyASR (modelos INT4 Zipformer, ~30–38 MiB
//! comprimidos cada uno). Datos tomados de
//! https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models.json

pub const BASE_URL: &str = "https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models/";

pub const VAD_FILE: &str = "silero_vad.onnx.gz";
pub const VAD_URL_NAME: &str = "silero_vad.onnx.gz";
pub const VAD_SIZE: u64 = 1_936_861;

#[derive(Clone, Copy, Debug)]
pub struct Pack {
    pub id: &'static str,
    pub file: &'static str,
    pub languages: &'static [&'static str],
    pub size: u64,
}

pub const PACKS: &[Pack] = &[
    Pack { id: "en-ru-uk", file: "en-ru-uk.tzf.gz", languages: &["en", "ru", "uk"], size: 33400935 },
    Pack { id: "en-es-it-pt", file: "en-es-it-pt.tzf.gz", languages: &["es", "it", "pt"], size: 32201841 },
    Pack { id: "fr-de", file: "fr-de.tzf.gz", languages: &["fr", "de"], size: 32274593 },
    Pack { id: "pl-cs-sk", file: "pl-cs-sk.tzf.gz", languages: &["pl", "cs", "sk"], size: 31813763 },
    Pack { id: "nl-sv-no-da-is-af", file: "nl-sv-no-da-is-af.tzf.gz", languages: &["nl", "sv", "no-Bokmål", "no-Nynorsk", "da", "is", "af"], size: 38278216 },
    Pack { id: "ro-sq", file: "ro-sq.tzf.gz", languages: &["ro", "sq"], size: 36809390 },
    Pack { id: "hu-fi-et", file: "hu-fi-et.tzf.gz", languages: &["hu", "fi", "et"], size: 37774766 },
    Pack { id: "el", file: "el.tzf.gz", languages: &["el"], size: 35845004 },
    Pack { id: "bg-sr-hr-bs-sl-mk", file: "bg-sr-hr-bs-sl-mk.tzf.gz", languages: &["bg", "sr", "sr-Latn", "hr", "bs", "sl", "mk"], size: 36792910 },
    Pack { id: "be", file: "be.tzf.gz", languages: &["be"], size: 36771925 },
    Pack { id: "lt-lv", file: "lt-lv.tzf.gz", languages: &["lt", "lv"], size: 36807639 },
    Pack { id: "hi-mr-ur", file: "hi-mr-ur.tzf.gz", languages: &["hi", "hi-Deva", "mr", "mr-Deva", "ur"], size: 31845582 },
    Pack { id: "bn", file: "bn.tzf.gz", languages: &["bn"], size: 35834382 },
    Pack { id: "gu-bn-pa-si-or-as", file: "gu-bn-pa-si-or-as.tzf.gz", languages: &["gu", "pa", "si", "or", "as"], size: 38290793 },
    Pack { id: "ta-te-kn-ml", file: "ta-te-kn-ml.tzf.gz", languages: &["ta", "te", "kn", "ml"], size: 38749394 },
    Pack { id: "zh", file: "zh.tzf.gz", languages: &["zh-Hans", "zh-Hant"], size: 37248428 },
    Pack { id: "ja", file: "ja.tzf.gz", languages: &["ja", "ja-Hira", "ja-Kana"], size: 38764152 },
    Pack { id: "yue", file: "yue.tzf.gz", languages: &["yue"], size: 39728127 },
    Pack { id: "ko", file: "ko.tzf.gz", languages: &["ko"], size: 37771646 },
    Pack { id: "ar", file: "ar.tzf.gz", languages: &["ar", "ar-EG", "ar-Levantine", "ar-Gulf", "ar-IQ", "ar-MA", "ar-DZ", "ar-TN", "ar-LY", "ar-SD", "ar-YE", "ar-MR"], size: 31288180 },
    Pack { id: "fa", file: "fa.tzf.gz", languages: &["fa"], size: 35815690 },
    Pack { id: "am", file: "am.tzf.gz", languages: &["am"], size: 36730123 },
    Pack { id: "ku", file: "ku.tzf.gz", languages: &["ku-Kurmanji", "ku-Sorani"], size: 36787158 },
    Pack { id: "he", file: "he.tzf.gz", languages: &["he"], size: 37799563 },
    Pack { id: "id-ms", file: "id-ms.tzf.gz", languages: &["id", "ms"], size: 31307736 },
    Pack { id: "vi", file: "vi.tzf.gz", languages: &["vi"], size: 36794068 },
    Pack { id: "th-lo", file: "th-lo.tzf.gz", languages: &["th", "lo"], size: 36804870 },
    Pack { id: "my", file: "my.tzf.gz", languages: &["my"], size: 35838550 },
    Pack { id: "en-km", file: "en-km.tzf.gz", languages: &["km"], size: 30127841 },
    Pack { id: "tr-az", file: "tr-az.tzf.gz", languages: &["tr", "az"], size: 31313496 },
    Pack { id: "uz", file: "uz.tzf.gz", languages: &["uz-Latn", "uz-Latin-Russian", "uz-Cyrl"], size: 34192838 },
    Pack { id: "kk-ky", file: "kk-ky.tzf.gz", languages: &["kk", "ky"], size: 37766858 },
    Pack { id: "tg", file: "tg.tzf.gz", languages: &["tg"], size: 36742394 },
    Pack { id: "tk", file: "tk.tzf.gz", languages: &["tk"], size: 36778359 },
    Pack { id: "mn", file: "mn.tzf.gz", languages: &["mn"], size: 36715471 },
    Pack { id: "tt-ba", file: "tt-ba.tzf.gz", languages: &["tt", "ba"], size: 37754681 },
    Pack { id: "ka-hy", file: "ka-hy.tzf.gz", languages: &["ka", "hy"], size: 36813389 },
];

pub fn normalize_lang(s: &str) -> String {
    s.trim().to_ascii_lowercase().replace('_', "-")
}

/// Busca el pack que ofrece un código de idioma. Acepta el código exacto
/// ("es", "uz-Cyrl") o la lengua base ("uz" → primer pack que la tenga).
pub fn pack_for_language(lang: &str) -> Option<&'static Pack> {
    let want = normalize_lang(lang);
    let base = want.split('-').next().unwrap_or(&want);
    for p in PACKS {
        if p.languages.iter().any(|l| normalize_lang(l) == want) {
            return Some(p);
        }
    }
    for p in PACKS {
        if p.languages.iter().any(|l| normalize_lang(l).split('-').next() == Some(base)) {
            return Some(p);
        }
    }
    None
}

pub fn pack_by_id(id: &str) -> Option<&'static Pack> {
    let want = normalize_lang(id);
    PACKS.iter().find(|p| normalize_lang(p.id) == want || p.file.trim_end_matches(".gz") == want)
}

/// El pack que contiene el idioma
pub fn pack_has_language(p: &Pack, lang: &str) -> bool {
    let want = normalize_lang(lang);
    let base = want.split('-').next().unwrap_or(&want);
    p.languages.iter().any(|l| {
        let l = normalize_lang(l);
        l == want || l.split('-').next() == Some(base)
    })
}

/// Nombre lindo para mostrar de un código de idioma base.
pub fn lang_name(code: &str) -> String {
    let base = normalize_lang(code);
    let base = base.split('-').next().unwrap_or(&base);
    let name = match base {
        "es" => "Español",
        "en" => "English",
        "it" => "Italiano",
        "pt" => "Português",
        "ru" => "Русский",
        "uk" => "Українська",
        "fr" => "Français",
        "de" => "Deutsch",
        "pl" => "Polski",
        "cs" => "Čeština",
        "sk" => "Slovenčina",
        "nl" => "Nederlands",
        "sv" => "Svenska",
        "no-bokmål" | "no-nynorsk" | "no" => "Norsk",
        "da" => "Dansk",
        "is" => "Íslenska",
        "af" => "Afrikaans",
        "ro" => "Română",
        "sq" => "Shqip",
        "hu" => "Magyar",
        "fi" => "Suomi",
        "et" => "Eesti",
        "el" => "Ελληνικά",
        "bg" => "Български",
        "sr" => "Српски",
        "sr-latn" => "Srpski (latinica)",
        "hr" => "Hrvatski",
        "bs" => "Bosanski",
        "sl" => "Slovenščina",
        "mk" => "Македонски",
        "be" => "Беларуская",
        "lt" => "Lietuvių",
        "lv" => "Latviešu",
        "hi" => "हिन्दी",
        "mr" => "मराठी",
        "ur" => "اردو",
        "bn" => "বাংলা",
        "gu" => "ગુજરાતી",
        "pa" => "ਪੰਜਾਬੀ",
        "si" => "සිංහල",
        "or" => "ଓଡ଼ିଆ",
        "as" => "অসমীয়া",
        "ta" => "தமிழ்",
        "te" => "తెలుగు",
        "kn" => "ಕನ್ನಡ",
        "ml" => "മലയാളം",
        "zh-hans" => "中文（简体）",
        "zh-hant" => "中文（繁體）",
        "zh" => "中文",
        "ja" => "日本語",
        "yue" => "粵語",
        "ko" => "한국어",
        "ar" => "العربية",
        "fa" => "فارسی",
        "am" => "አማርኛ",
        "ku" => "Kurdî",
        "he" => "עברית",
        "id" => "Bahasa Indonesia",
        "ms" => "Bahasa Melayu",
        "vi" => "Tiếng Việt",
        "th" => "ไทย",
        "lo" => "ລາວ",
        "my" => "မြန်မာ",
        "km" => "ខ្មែរ",
        "tr" => "Türkçe",
        "az" => "Azərbaycan",
        "uz" => "Oʻzbek",
        "uz-latn" => "Oʻzbek (lotin)",
        "uz-cyrl" => "Ўзбек (кирилл)",
        "kk" => "Қазақ",
        "ky" => "Кыргызча",
        "tg" => "Тоҷикӣ",
        "tk" => "Türkmen",
        "mn" => "Монгол",
        "tt" => "Татарча",
        "ba" => "Башҡорт",
        "ka" => "ქართული",
        "hy" => "Հայերեն",
        _ => return base.to_string(),
    };
    name.to_string()
}
