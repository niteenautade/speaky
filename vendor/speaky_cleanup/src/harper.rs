use harper_core::linting::{LintGroup, LintKind, Linter, Suggestion};
use harper_core::spell::{Dictionary, FstDictionary, MergedDictionary, MutableDictionary};
use harper_core::{Dialect, Document, WordMetadata};
use std::sync::{Arc, OnceLock};

fn curated_dict() -> &'static Arc<FstDictionary> {
    static DICT: OnceLock<Arc<FstDictionary>> = OnceLock::new();
    DICT.get_or_init(FstDictionary::curated)
}

pub fn is_english_word(word: &str) -> bool {
    let trimmed = word.trim();
    if trimmed.is_empty() {
        return false;
    }
    let dict = curated_dict();
    dict.contains_word_str(trimmed) || dict.contains_word_str(&trimmed.to_lowercase())
}

fn build_dictionary(vocab_terms: &[String]) -> Arc<MergedDictionary> {
    let mut merged = MergedDictionary::new();
    let curated: Arc<dyn Dictionary> = Arc::clone(curated_dict()) as Arc<dyn Dictionary>;
    merged.add_dictionary(curated);
    if !vocab_terms.is_empty() {
        let mut personal = MutableDictionary::new();
        for term in vocab_terms {
            for part in term.split(|c: char| !c.is_alphanumeric() && c != '\'' && c != '-') {
                if !part.is_empty() {
                    personal.append_word_str(part, WordMetadata::default());
                }
            }
        }
        let personal_dyn: Arc<dyn Dictionary> = Arc::new(personal);
        merged.add_dictionary(personal_dyn);
    }
    Arc::new(merged)
}

fn run_single_pass(text: &str, dict: &Arc<MergedDictionary>) -> String {
    let mut chars: Vec<char> = text.chars().collect();
    let doc = Document::new_plain_english(text, dict.as_ref());
    let mut linter = LintGroup::new_curated(Arc::clone(dict), Dialect::American);
    let mut lints = linter.lint(&doc);
    if lints.is_empty() {
        return text.to_string();
    }

    // Sort by span start, preferring substantive spelling/grammar fixes over pure
    // capitalization if two lints cover the exact same span (e.g. "teh" -> "the").
    lints.sort_by(|a, b| {
        a.span.start.cmp(&b.span.start).then_with(|| {
            let ap = matches!(a.lint_kind, LintKind::Capitalization);
            let bp = matches!(b.lint_kind, LintKind::Capitalization);
            ap.cmp(&bp)
        })
    });

    let mut chosen = Vec::new();
    let mut last_end = 0usize;
    for lint in lints {
        if lint.span.start < last_end {
            continue;
        }
        if let Some(suggestion) = lint.suggestions.first() {
            last_end = lint.span.end;
            chosen.push((lint.span, suggestion.clone()));
        }
    }

    for (span, suggestion) in chosen.into_iter().rev() {
        match suggestion {
            Suggestion::ReplaceWith(rep) => {
                chars.splice(span.start..span.end, rep);
            }
            Suggestion::InsertAfter(ins) => {
                chars.splice(span.end..span.end, ins);
            }
            Suggestion::Remove => {
                chars.splice(span.start..span.end, std::iter::empty::<char>());
            }
        }
    }
    chars.into_iter().collect()
}

pub fn cleanup_with_vocab(text: &str, vocab_raw: &str) -> String {
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return String::new();
    }
    let vocab_terms: Vec<String> = vocab_raw
        .split(|c| c == '\n' || c == ',')
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .collect();
    let dict = build_dictionary(&vocab_terms);
    // Two quick passes let pass 1 fix typos like "teh" -> "the" and pass 2 capitalize "the" -> "The".
    let pass1 = run_single_pass(trimmed, &dict);
    let pass2 = run_single_pass(&pass1, &dict);
    pass2.trim().to_string()
}

pub fn cleanup(text: &str) -> String {
    cleanup_with_vocab(text, "")
}
