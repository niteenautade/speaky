use harper_core::linting::{LintGroup, LintKind, Linter, Suggestion};
use harper_core::spell::FstDictionary;
use harper_core::{Dialect, Document};
use std::sync::{Arc, OnceLock};

fn curated_dict() -> &'static Arc<FstDictionary> {
    static DICT: OnceLock<Arc<FstDictionary>> = OnceLock::new();
    DICT.get_or_init(FstDictionary::curated)
}

fn run_single_pass(text: &str) -> String {
    let mut chars: Vec<char> = text.chars().collect();
    let doc = Document::new_plain_english_curated(text);
    let dict = Arc::clone(curated_dict());
    let mut linter = LintGroup::new_curated(dict, Dialect::American);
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

pub fn cleanup(text: &str) -> String {
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return String::new();
    }
    // Two quick passes let pass 1 fix typos like "teh" -> "the" and pass 2 capitalize "the" -> "The".
    let pass1 = run_single_pass(trimmed);
    let pass2 = run_single_pass(&pass1);
    pass2.trim().to_string()
}
