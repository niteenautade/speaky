mod harper;
mod t5;

use std::ffi::{CStr, CString};
use std::os::raw::c_char;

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
