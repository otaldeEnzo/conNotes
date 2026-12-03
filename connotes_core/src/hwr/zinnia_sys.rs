use std::sync::{Mutex, OnceLock};

/// Buffer com alinhamento garantido de 8 bytes (`u64`) que mantém uma cópia própria
/// dos bytes do modelo Zinnia viva durante todo o tempo de vida do `Recognizer`.
pub struct AlignedModelBuffer {
    _storage: Box<[u64]>,
    byte_len: usize,
}

impl AlignedModelBuffer {
    /// Copia os bytes brutos para um bloco alinhado em 8 bytes na heap do Rust.
    pub fn from_bytes(bytes: &[u8]) -> Self {
        let word_len = bytes.len().div_ceil(8).max(1);
        let mut words = vec![0u64; word_len].into_boxed_slice();
        if !bytes.is_empty() {
            unsafe {
                std::ptr::copy_nonoverlapping(
                    bytes.as_ptr(),
                    words.as_mut_ptr() as *mut u8,
                    bytes.len(),
                );
            }
        }
        Self {
            _storage: words,
            byte_len: bytes.len(),
        }
    }

    pub fn as_ptr(&self) -> *const u8 {
        self._storage.as_ptr() as *const u8
    }

    pub fn len(&self) -> usize {
        self.byte_len
    }

    pub fn is_empty(&self) -> bool {
        self.byte_len == 0
    }
}

#[cfg(has_zinnia_c_src)]
mod ffi_zinnia {
    use std::ffi::{c_char, c_float, c_int, c_void};

    #[repr(C)]
    pub struct zinnia_recognizer_t {
        _private: [u8; 0],
    }

    #[repr(C)]
    pub struct zinnia_character_t {
        _private: [u8; 0],
    }

    #[repr(C)]
    pub struct zinnia_result_t {
        _private: [u8; 0],
    }

    extern "C" {
        pub fn zinnia_recognizer_new() -> *mut zinnia_recognizer_t;
        pub fn zinnia_recognizer_destroy(recognizer: *mut zinnia_recognizer_t);
        pub fn zinnia_recognizer_open_from_ptr(
            recognizer: *mut zinnia_recognizer_t,
            ptr: *const c_char,
            size: usize,
        ) -> c_int;
        pub fn zinnia_recognizer_classify(
            recognizer: *mut zinnia_recognizer_t,
            character: *const zinnia_character_t,
            nbest: usize,
        ) -> *mut zinnia_result_t;

        pub fn zinnia_character_new() -> *mut zinnia_character_t;
        pub fn zinnia_character_destroy(character: *mut zinnia_character_t);
        pub fn zinnia_character_clear(character: *mut zinnia_character_t);
        pub fn zinnia_character_set_width(character: *mut zinnia_character_t, width: usize);
        pub fn zinnia_character_set_height(character: *mut zinnia_character_t, height: usize);
        pub fn zinnia_character_add(
            character: *mut zinnia_character_t,
            id: usize,
            x: c_int,
            y: c_int,
        ) -> c_int;

        pub fn zinnia_result_size(result: *mut zinnia_result_t) -> usize;
        pub fn zinnia_result_value(result: *mut zinnia_result_t, i: usize) -> *const c_char;
        pub fn zinnia_result_score(result: *mut zinnia_result_t, i: usize) -> c_float;
        pub fn zinnia_result_destroy(result: *mut zinnia_result_t);
        pub fn zinnia_do(argc: c_int, argv: *mut *mut c_void) -> c_int;
    }
}

pub struct ZinniaModelHandle {
    #[cfg(has_zinnia_c_src)]
    recognizer: *mut ffi_zinnia::zinnia_recognizer_t,
    // Mantido obrigatoriamente na struct e liberado APÓS `Drop::drop` destruir o recognizer!
    buffer: AlignedModelBuffer,
}

unsafe impl Send for ZinniaModelHandle {}
unsafe impl Sync for ZinniaModelHandle {}

impl Drop for ZinniaModelHandle {
    fn drop(&mut self) {
        #[cfg(has_zinnia_c_src)]
        unsafe {
            if !self.recognizer.is_null() {
                ffi_zinnia::zinnia_recognizer_destroy(self.recognizer);
                self.recognizer = std::ptr::null_mut();
            }
        }
    }
}

impl ZinniaModelHandle {
    pub fn from_bytes(bytes: &[u8]) -> Option<Self> {
        if bytes.is_empty() {
            return None;
        }
        let buffer = AlignedModelBuffer::from_bytes(bytes);
        #[cfg(has_zinnia_c_src)]
        unsafe {
            let rec = ffi_zinnia::zinnia_recognizer_new();
            if rec.is_null() {
                return None;
            }
            let ok = ffi_zinnia::zinnia_recognizer_open_from_ptr(
                rec,
                buffer.as_ptr() as *const std::ffi::c_char,
                buffer.len(),
            );
            if ok == 0 {
                ffi_zinnia::zinnia_recognizer_destroy(rec);
                return None;
            }
            return Some(Self {
                recognizer: rec,
                buffer,
            });
        }
        #[cfg(not(has_zinnia_c_src))]
        {
            Some(Self { buffer })
        }
    }

    pub fn is_inference_ready(&self) -> bool {
        #[cfg(has_zinnia_c_src)]
        {
            !self.recognizer.is_null() && !self.buffer.is_empty()
        }
        #[cfg(not(has_zinnia_c_src))]
        {
            let _ = &self.buffer;
            false
        }
    }

    pub fn classify(
        &self,
        strokes: &[Vec<[f32; 2]>],
        width: usize,
        height: usize,
        top_k: usize,
    ) -> Option<Vec<(String, f32)>> {
        #[cfg(has_zinnia_c_src)]
        unsafe {
            if self.recognizer.is_null() || strokes.is_empty() || top_k == 0 {
                return None;
            }
            let ch = ffi_zinnia::zinnia_character_new();
            if ch.is_null() {
                return None;
            }
            ffi_zinnia::zinnia_character_clear(ch);
            ffi_zinnia::zinnia_character_set_width(ch, width.max(32));
            ffi_zinnia::zinnia_character_set_height(ch, height.max(32));

            for (stroke_idx, stroke) in strokes.iter().enumerate() {
                for pt in stroke {
                    ffi_zinnia::zinnia_character_add(
                        ch,
                        stroke_idx,
                        pt[0].round() as std::ffi::c_int,
                        pt[1].round() as std::ffi::c_int,
                    );
                }
            }

            let res = ffi_zinnia::zinnia_recognizer_classify(self.recognizer, ch, top_k);
            ffi_zinnia::zinnia_character_destroy(ch);
            if res.is_null() {
                return None;
            }

            let count = ffi_zinnia::zinnia_result_size(res);
            let mut out = Vec::with_capacity(count);
            for i in 0..count {
                let val_ptr = ffi_zinnia::zinnia_result_value(res, i);
                let score = ffi_zinnia::zinnia_result_score(res, i);
                if !val_ptr.is_null() {
                    if let Ok(label) = std::ffi::CStr::from_ptr(val_ptr).to_str() {
                        out.push((label.to_string(), score));
                    }
                }
            }
            ffi_zinnia::zinnia_result_destroy(res);
            if out.is_empty() { None } else { Some(out) }
        }
        #[cfg(not(has_zinnia_c_src))]
        {
            let _ = (strokes, width, height, top_k);
            None
        }
    }
}

static GLOBAL_ZINNIA_MODEL: OnceLock<Mutex<Option<ZinniaModelHandle>>> = OnceLock::new();

fn model_slot() -> &'static Mutex<Option<ZinniaModelHandle>> {
    GLOBAL_ZINNIA_MODEL.get_or_init(|| Mutex::new(None))
}

pub fn init_model_from_bytes(bytes: &[u8]) -> bool {
    let Some(handle) = ZinniaModelHandle::from_bytes(bytes) else {
        return false;
    };
    if let Ok(mut guard) = model_slot().lock() {
        *guard = Some(handle);
        return true;
    }
    false
}

pub fn classify_with_loaded_model(
    strokes: &[Vec<[f32; 2]>],
    width: usize,
    height: usize,
    top_k: usize,
) -> Option<Vec<(String, f32)>> {
    let guard = model_slot().lock().ok()?;
    let handle = guard.as_ref()?;
    if !handle.is_inference_ready() {
        return None;
    }
    handle.classify(strokes, width, height, top_k)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_aligned_model_buffer_8_byte_alignment() {
        let sample = vec![1u8, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];
        let aligned = AlignedModelBuffer::from_bytes(&sample);
        assert_eq!(aligned.len(), 11);
        assert_eq!((aligned.as_ptr() as usize) % 8, 0);
        let copied = unsafe { std::slice::from_raw_parts(aligned.as_ptr(), aligned.len()) };
        assert_eq!(copied, sample.as_slice());
    }
}
