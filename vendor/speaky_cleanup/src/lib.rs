mod harper;
mod moonshine;
mod onnx;
mod t5;

use std::ffi::{CStr, CString};
use std::os::raw::c_char;

pub use moonshine::SpeakyMoonshineModel;
pub use t5::SpeakyT5Model;

fn to_c_string(s: String) -> *mut c_char {
    let sanitized = s.replace('\0', "");
    CString::new(sanitized)
        .unwrap_or_else(|_| CString::new("").unwrap())
        .into_raw()
}

#[no_mangle]
pub extern "C" fn speaky_harper_cleanup(text: *const c_char) -> *mut c_char {
    if text.is_null() {
        return to_c_string(String::new());
    }
    let input = unsafe { CStr::from_ptr(text) }.to_string_lossy();
    to_c_string(harper::cleanup(&input))
}

#[no_mangle]
pub extern "C" fn speaky_harper_cleanup_with_vocab(
    text: *const c_char,
    vocab_terms: *const c_char,
) -> *mut c_char {
    if text.is_null() {
        return to_c_string(String::new());
    }
    let input = unsafe { CStr::from_ptr(text) }.to_string_lossy();
    let vocab = if vocab_terms.is_null() {
        std::borrow::Cow::Borrowed("")
    } else {
        unsafe { CStr::from_ptr(vocab_terms) }.to_string_lossy()
    };
    to_c_string(harper::cleanup_with_vocab(&input, &vocab))
}

#[no_mangle]
pub extern "C" fn speaky_is_english_word(word: *const c_char) -> bool {
    if word.is_null() {
        return false;
    }
    let w = unsafe { CStr::from_ptr(word) }.to_string_lossy();
    harper::is_english_word(&w)
}

#[no_mangle]
pub extern "C" fn speaky_t5_load(model_dir: *const c_char) -> *mut SpeakyT5Model {
    if model_dir.is_null() {
        return std::ptr::null_mut();
    }
    let dir = unsafe { CStr::from_ptr(model_dir) }.to_string_lossy();
    match t5::SpeakyT5Model::load(&dir) {
        Ok(model) => Box::into_raw(Box::new(model)),
        Err(_) => std::ptr::null_mut(),
    }
}

#[no_mangle]
pub extern "C" fn speaky_t5_cleanup(
    model: *const SpeakyT5Model,
    text: *const c_char,
) -> *mut c_char {
    if text.is_null() {
        return to_c_string(String::new());
    }
    let input = unsafe { CStr::from_ptr(text) }.to_string_lossy();
    if model.is_null() {
        return to_c_string(input.into_owned());
    }
    let m = unsafe { &*model };
    to_c_string(m.cleanup(&input))
}

#[no_mangle]
pub extern "C" fn speaky_t5_free(model: *mut SpeakyT5Model) {
    if !model.is_null() {
        unsafe {
            drop(Box::from_raw(model));
        }
    }
}

#[no_mangle]
pub extern "C" fn speaky_cleanup_free_str(s: *mut c_char) {
    if !s.is_null() {
        unsafe {
            drop(CString::from_raw(s));
        }
    }
}

#[no_mangle]
pub extern "C" fn speaky_moonshine_load(model_dir: *const c_char) -> *mut SpeakyMoonshineModel {
    if model_dir.is_null() {
        return std::ptr::null_mut();
    }
    let dir = unsafe { CStr::from_ptr(model_dir) }.to_string_lossy();
    match moonshine::SpeakyMoonshineModel::load(&dir) {
        Ok(model) => Box::into_raw(Box::new(model)),
        Err(_) => std::ptr::null_mut(),
    }
}

#[no_mangle]
pub extern "C" fn speaky_moonshine_transcribe(
    model: *const SpeakyMoonshineModel,
    samples: *const f32,
    n_samples: usize,
) -> *mut c_char {
    speaky_moonshine_transcribe_beam(model, samples, n_samples, 1)
}

/// beam == 1 keeps the original greedy decode; beam > 1 runs beam search.
#[no_mangle]
pub extern "C" fn speaky_moonshine_transcribe_beam(
    model: *const SpeakyMoonshineModel,
    samples: *const f32,
    n_samples: usize,
    beam: u32,
) -> *mut c_char {
    if model.is_null() || samples.is_null() || n_samples == 0 {
        return to_c_string(String::new());
    }
    let slice = unsafe { std::slice::from_raw_parts(samples, n_samples) };
    let m = unsafe { &*model };
    to_c_string(m.transcribe_with_beam(slice, beam.max(1) as usize))
}

#[no_mangle]
pub extern "C" fn speaky_moonshine_free(model: *mut SpeakyMoonshineModel) {
    if !model.is_null() {
        unsafe {
            drop(Box::from_raw(model));
        }
    }
}
