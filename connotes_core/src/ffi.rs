use std::collections::HashMap;
use std::ffi::{c_char, CStr, CString};
use std::sync::Mutex;
use uuid::Uuid;

use crate::document::{Document, InkStroke, StrokePoint};
use crate::undo::UndoManager;
use crate::sync::{
    compress_bytes, decompress_bytes, derive_daily_channel, derive_hourly_beacon, derive_pin_key,
    open_payload, seal_payload, DeviceIdentity, FamilyPassport,
};

/// Sessão completa de documento contendo estado e histórico de undo
pub struct DocumentSession {
    pub document: Document,
    pub undo_manager: UndoManager,
}

impl DocumentSession {
    pub fn new() -> Self {
        Self {
            document: Document::new(),
            undo_manager: UndoManager::new(50),
        }
    }
}

/// Gerenciador Global de Instâncias de Sessões para FFI Multi-Aba
pub struct EngineContext {
    pub sessions: HashMap<Uuid, DocumentSession>,
}

impl EngineContext {
    pub fn new() -> Self {
        Self {
            sessions: HashMap::new(),
        }
    }
}

// Singleton seguro protegido por Mutex para chamadas C-ABI
static ENGINE: std::sync::OnceLock<Mutex<EngineContext>> = std::sync::OnceLock::new();

fn get_engine() -> &'static Mutex<EngineContext> {
    ENGINE.get_or_init(|| Mutex::new(EngineContext::new()))
}

fn lock_engine() -> std::sync::MutexGuard<'static, EngineContext> {
    get_engine()
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

fn into_raw_cstring(s: String) -> *mut c_char {
    match CString::new(s) {
        Ok(cstr) => cstr.into_raw(),
        Err(_) => std::ptr::null_mut(),
    }
}

/// Cria um novo documento no motor nativo e retorna seu UUID como string C-ABI
#[no_mangle]
pub extern "C" fn connotes_create_document() -> *mut c_char {
    std::panic::catch_unwind(|| {
        let mut engine = lock_engine();
        let session = DocumentSession::new();
        let id = session.document.id;
        let id_str = id.to_string();

        engine.sessions.insert(id, session);
        into_raw_cstring(id_str)
    })
    .unwrap_or(std::ptr::null_mut())
}

/// Destrói um documento no motor nativo liberando todos os buffers da memória
#[no_mangle]
pub extern "C" fn connotes_destroy_document(doc_id_ptr: *const c_char) {
    if doc_id_ptr.is_null() {
        return;
    }
    let _ = std::panic::catch_unwind(|| {
        let c_str = unsafe { CStr::from_ptr(doc_id_ptr) };
        if let Ok(str_slice) = c_str.to_str() {
            if let Ok(id) = Uuid::parse_str(str_slice) {
                let mut engine = lock_engine();
                engine.sessions.remove(&id);
            }
        }
    });
}

/// Adiciona um traço com buffer de pontos contíguo transferido diretamente da memória do Dart (Zero-Copy)
#[no_mangle]
pub extern "C" fn connotes_add_stroke(
    doc_id_ptr: *const c_char,
    points_ptr: *const StrokePoint,
    points_count: usize,
    r: f32,
    g: f32,
    b: f32,
    a: f32,
    stroke_width: f32,
) -> *mut c_char {
    if doc_id_ptr.is_null()
        || points_ptr.is_null()
        || points_count == 0
        || points_count > (isize::MAX as usize) / std::mem::size_of::<StrokePoint>()
        || !points_ptr.is_aligned()
    {
        return std::ptr::null_mut();
    }

    std::panic::catch_unwind(|| {
        let c_str = unsafe { CStr::from_ptr(doc_id_ptr) };
        let str_slice = match c_str.to_str() {
            Ok(s) => s,
            Err(_) => return std::ptr::null_mut(),
        };
        let doc_id = match Uuid::parse_str(str_slice) {
            Ok(id) => id,
            Err(_) => return std::ptr::null_mut(),
        };

        let mut engine = lock_engine();
        let session = match engine.sessions.get_mut(&doc_id) {
            Some(s) => s,
            None => return std::ptr::null_mut(),
        };

        let points = unsafe { std::slice::from_raw_parts(points_ptr, points_count) }.to_vec();
        let stroke = InkStroke::new(points, [r, g, b, a], stroke_width);
        let stroke_id_str = stroke.id.to_string();

        // O histórico de Undo/Redo primário é gerenciado incrementalmente por deltas no Dart (AppUndoManager),
        // evitando clonagem O(N) do documento inteiro a cada traço desenhado.
        session.document.add_stroke(stroke);

        into_raw_cstring(stroke_id_str)
    })
    .unwrap_or(std::ptr::null_mut())
}

/// Duplicação paralela de traços no motor nativo via Rayon
#[no_mangle]
pub extern "C" fn connotes_duplicate_strokes(
    doc_id_ptr: *const c_char,
    ids_json_ptr: *const c_char,
    dx: f32,
    dy: f32,
) -> *mut c_char {
    if doc_id_ptr.is_null() || ids_json_ptr.is_null() {
        return std::ptr::null_mut();
    }

    std::panic::catch_unwind(|| {
        let c_str = unsafe { CStr::from_ptr(doc_id_ptr) };
        let doc_id = match Uuid::parse_str(c_str.to_str().unwrap_or("")) {
            Ok(id) => id,
            Err(_) => return std::ptr::null_mut(),
        };

        let ids_str = unsafe { CStr::from_ptr(ids_json_ptr) }.to_str().unwrap_or("[]");
        let ids: Vec<Uuid> = serde_json::from_str(ids_str).unwrap_or_default();

        let mut engine = lock_engine();
        if let Some(session) = engine.sessions.get_mut(&doc_id) {
            let new_ids = session.document.duplicate_strokes_parallel(&ids, dx, dy);
            let result_json = serde_json::to_string(&new_ids).unwrap_or_else(|_| "[]".to_string());
            return into_raw_cstring(result_json);
        }

        into_raw_cstring("[]".to_string())
    })
    .unwrap_or(std::ptr::null_mut())
}

/// Desfaz (Undo) no documento nativo
#[no_mangle]
pub extern "C" fn connotes_undo(doc_id_ptr: *const c_char) -> bool {
    if doc_id_ptr.is_null() {
        return false;
    }
    std::panic::catch_unwind(|| {
        let doc_id = match Uuid::parse_str(unsafe { CStr::from_ptr(doc_id_ptr) }.to_str().unwrap_or("")) {
            Ok(id) => id,
            Err(_) => return false,
        };

        let mut engine = lock_engine();
        if let Some(session) = engine.sessions.get_mut(&doc_id) {
            if let Some(restored) = session.undo_manager.undo(&session.document) {
                session.document = restored;
                return true;
            }
        }
        false
    })
    .unwrap_or(false)
}

/// Refaz (Redo) no documento nativo
#[no_mangle]
pub extern "C" fn connotes_redo(doc_id_ptr: *const c_char) -> bool {
    if doc_id_ptr.is_null() {
        return false;
    }
    std::panic::catch_unwind(|| {
        let doc_id = match Uuid::parse_str(unsafe { CStr::from_ptr(doc_id_ptr) }.to_str().unwrap_or("")) {
            Ok(id) => id,
            Err(_) => return false,
        };

        let mut engine = lock_engine();
        if let Some(session) = engine.sessions.get_mut(&doc_id) {
            if let Some(restored) = session.undo_manager.redo(&session.document) {
                session.document = restored;
                return true;
            }
        }
        false
    })
    .unwrap_or(false)
}

/// Libera uma string alocada pelo Rust
#[no_mangle]
pub extern "C" fn connotes_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        let _ = std::panic::catch_unwind(|| unsafe {
            let _ = CString::from_raw(ptr);
        });
    }
}

fn hex_encode(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut out = Vec::with_capacity(bytes.len() * 2);
    for &b in bytes {
        out.push(HEX[(b >> 4) as usize]);
        out.push(HEX[(b & 0x0f) as usize]);
    }
    // Safety: HEX contains only valid ASCII bytes.
    unsafe { String::from_utf8_unchecked(out) }
}

fn hex_nibble(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

fn hex_decode(s: &str) -> Option<Vec<u8>> {
    let bytes = s.as_bytes();
    if bytes.len() % 2 != 0 {
        return None;
    }
    let mut out = Vec::with_capacity(bytes.len() / 2);
    for pair in bytes.chunks_exact(2) {
        let hi = hex_nibble(pair[0])?;
        let lo = hex_nibble(pair[1])?;
        out.push((hi << 4) | lo);
    }
    Some(out)
}

// ----------------------------------------------------------------------------
// connotes_sync: C-ABI Exports para sincronização multi-device P2P
// ----------------------------------------------------------------------------

/// Inicializa ou gera a identidade de um dispositivo para o enxame de sync
#[no_mangle]
pub extern "C" fn connotes_sync_init_device(device_name_ptr: *const c_char) -> *mut c_char {
    if device_name_ptr.is_null() {
        return std::ptr::null_mut();
    }
    std::panic::catch_unwind(|| {
        let name_str = match unsafe { CStr::from_ptr(device_name_ptr) }.to_str() {
            Ok(s) => s,
            Err(_) => return std::ptr::null_mut(),
        };

        let identity = DeviceIdentity::generate(name_str.to_string());
        let ed_hex = hex_encode(&identity.verifying_key().to_bytes());
        let x_hex = hex_encode(identity.x25519_public().as_bytes());

        let json = serde_json::json!({
            "device_id": identity.device_id.to_string(),
            "device_name": identity.device_name,
            "signing_key_hex": hex_encode(&identity.signing_key_bytes),
            "x25519_secret_hex": hex_encode(&identity.x25519_secret_bytes),
            "ed25519_public_hex": ed_hex,
            "x25519_public_hex": x_hex,
        });

        into_raw_cstring(json.to_string())
    })
    .unwrap_or(std::ptr::null_mut())
}

/// Cria um novo FamilyPassport tendo este dispositivo como membro inicial
#[no_mangle]
pub extern "C" fn connotes_sync_create_family(device_name_ptr: *const c_char) -> *mut c_char {
    if device_name_ptr.is_null() {
        return std::ptr::null_mut();
    }
    std::panic::catch_unwind(|| {
        let name_str = match unsafe { CStr::from_ptr(device_name_ptr) }.to_str() {
            Ok(s) => s,
            Err(_) => return std::ptr::null_mut(),
        };

        let identity = DeviceIdentity::generate(name_str.to_string());
        let passport = FamilyPassport::create_new(&identity);
        let ed_hex = hex_encode(&identity.verifying_key().to_bytes());
        let x_hex = hex_encode(identity.x25519_public().as_bytes());

        let json = serde_json::json!({
            "family_id": passport.family_id.to_string(),
            "family_epoch": passport.family_epoch,
            "family_secret_key_hex": hex_encode(&passport.family_secret_key),
            "identity": {
                "device_id": identity.device_id.to_string(),
                "device_name": identity.device_name,
                "signing_key_hex": hex_encode(&identity.signing_key_bytes),
                "x25519_secret_hex": hex_encode(&identity.x25519_secret_bytes),
                "ed25519_public_hex": ed_hex,
                "x25519_public_hex": x_hex,
            },
            "members": passport.members.iter().map(|m| {
                serde_json::json!({
                    "device_id": m.device_id.to_string(),
                    "device_name": m.device_name,
                    "ed25519_public_hex": hex_encode(&m.ed25519_public),
                    "x25519_public_hex": x_hex,
                    "added_at_epoch": m.added_at_epoch,
                })
            }).collect::<Vec<_>>(),
        });

        into_raw_cstring(json.to_string())
    })
    .unwrap_or(std::ptr::null_mut())
}

/// Deriva uma chave de 256 bits a partir do PIN de 6 dígitos via Argon2id
#[no_mangle]
pub extern "C" fn connotes_sync_derive_pin_key(pin_ptr: *const c_char, salt_ptr: *const c_char) -> *mut c_char {
    if pin_ptr.is_null() || salt_ptr.is_null() {
        return std::ptr::null_mut();
    }
    std::panic::catch_unwind(|| {
        let pin = match unsafe { CStr::from_ptr(pin_ptr) }.to_str() {
            Ok(s) => s,
            Err(_) => return std::ptr::null_mut(),
        };
        let salt = match unsafe { CStr::from_ptr(salt_ptr) }.to_str() {
            Ok(s) => s.as_bytes(),
            Err(_) => return std::ptr::null_mut(),
        };

        match derive_pin_key(pin, salt) {
            Ok(key) => into_raw_cstring(hex_encode(&key)),
            Err(_) => std::ptr::null_mut(),
        }
    })
    .unwrap_or(std::ptr::null_mut())
}

/// Comprime com LZ4 e sela com ChaCha20-Poly1305. Retorna hex string.
#[no_mangle]
pub extern "C" fn connotes_sync_seal_packet(
    family_key_hex_ptr: *const c_char,
    plaintext_ptr: *const c_char,
) -> *mut c_char {
    if family_key_hex_ptr.is_null() || plaintext_ptr.is_null() {
        return std::ptr::null_mut();
    }
    std::panic::catch_unwind(|| {
        let key_hex = match unsafe { CStr::from_ptr(family_key_hex_ptr) }.to_str() {
            Ok(s) => s,
            Err(_) => return std::ptr::null_mut(),
        };
        let plaintext = match unsafe { CStr::from_ptr(plaintext_ptr) }.to_str() {
            Ok(s) => s.as_bytes(),
            Err(_) => return std::ptr::null_mut(),
        };

        let key_bytes = match hex_decode(key_hex) {
            Some(b) if b.len() == 32 => {
                let mut k = [0u8; 32];
                k.copy_from_slice(&b);
                k
            }
            _ => return std::ptr::null_mut(),
        };

        let compressed = compress_bytes(plaintext);
        match seal_payload(&key_bytes, &compressed) {
            Ok(sealed) => into_raw_cstring(hex_encode(&sealed)),
            Err(_) => std::ptr::null_mut(),
        }
    })
    .unwrap_or(std::ptr::null_mut())
}

/// Abre com ChaCha20-Poly1305 e descomprime com LZ4. Retorna UTF-8 string.
#[no_mangle]
pub extern "C" fn connotes_sync_open_packet(
    family_key_hex_ptr: *const c_char,
    sealed_hex_ptr: *const c_char,
) -> *mut c_char {
    if family_key_hex_ptr.is_null() || sealed_hex_ptr.is_null() {
        return std::ptr::null_mut();
    }
    std::panic::catch_unwind(|| {
        let key_hex = match unsafe { CStr::from_ptr(family_key_hex_ptr) }.to_str() {
            Ok(s) => s,
            Err(_) => return std::ptr::null_mut(),
        };
        let sealed_hex = match unsafe { CStr::from_ptr(sealed_hex_ptr) }.to_str() {
            Ok(s) => s,
            Err(_) => return std::ptr::null_mut(),
        };

        let key_bytes = match hex_decode(key_hex) {
            Some(b) if b.len() == 32 => {
                let mut k = [0u8; 32];
                k.copy_from_slice(&b);
                k
            }
            _ => return std::ptr::null_mut(),
        };

        let sealed_bytes = match hex_decode(sealed_hex) {
            Some(b) => b,
            None => return std::ptr::null_mut(),
        };

        let decrypted = match open_payload(&key_bytes, &sealed_bytes) {
            Ok(d) => d,
            Err(_) => return std::ptr::null_mut(),
        };

        let decompressed = match decompress_bytes(&decrypted) {
            Ok(d) => d,
            Err(_) => return std::ptr::null_mut(),
        };

        match String::from_utf8(decompressed) {
            Ok(s) => into_raw_cstring(s),
            Err(_) => std::ptr::null_mut(),
        }
    })
    .unwrap_or(std::ptr::null_mut())
}

/// Deriva o canal diário Nostr (HMAC-SHA256) em hex
#[no_mangle]
pub extern "C" fn connotes_sync_derive_channel(
    family_key_hex_ptr: *const c_char,
    date_utc_ptr: *const c_char,
) -> *mut c_char {
    if family_key_hex_ptr.is_null() || date_utc_ptr.is_null() {
        return std::ptr::null_mut();
    }
    std::panic::catch_unwind(|| {
        let key_hex = match unsafe { CStr::from_ptr(family_key_hex_ptr) }.to_str() {
            Ok(s) => s,
            Err(_) => return std::ptr::null_mut(),
        };
        let date_utc = match unsafe { CStr::from_ptr(date_utc_ptr) }.to_str() {
            Ok(s) => s,
            Err(_) => return std::ptr::null_mut(),
        };

        let key_bytes = match hex_decode(key_hex) {
            Some(b) if b.len() == 32 => {
                let mut k = [0u8; 32];
                k.copy_from_slice(&b);
                k
            }
            _ => return std::ptr::null_mut(),
        };

        let chan = derive_daily_channel(&key_bytes, date_utc);
        into_raw_cstring(hex_encode(&chan))
    })
    .unwrap_or(std::ptr::null_mut())
}

/// Deriva o beacon horário LAN UDP (HMAC-SHA256) em hex
#[no_mangle]
pub extern "C" fn connotes_sync_derive_beacon(
    family_key_hex_ptr: *const c_char,
    hour_timestamp: u64,
) -> *mut c_char {
    if family_key_hex_ptr.is_null() {
        return std::ptr::null_mut();
    }
    std::panic::catch_unwind(|| {
        let key_hex = match unsafe { CStr::from_ptr(family_key_hex_ptr) }.to_str() {
            Ok(s) => s,
            Err(_) => return std::ptr::null_mut(),
        };

        let key_bytes = match hex_decode(key_hex) {
            Some(b) if b.len() == 32 => {
                let mut k = [0u8; 32];
                k.copy_from_slice(&b);
                k
            }
            _ => return std::ptr::null_mut(),
        };

        let beacon = derive_hourly_beacon(&key_bytes, hour_timestamp);
        into_raw_cstring(hex_encode(&beacon))
    })
    .unwrap_or(std::ptr::null_mut())
}

/// Fatia um arquivo binário em chunks CAS de 64 KB e retorna os metadados em JSON sem copiar buffers
#[no_mangle]
pub extern "C" fn connotes_sync_slice_blob(file_bytes_ptr: *const u8, len: usize) -> *mut c_char {
    if file_bytes_ptr.is_null() || len > (isize::MAX as usize) {
        return std::ptr::null_mut();
    }
    std::panic::catch_unwind(|| {
        let slice = unsafe { std::slice::from_raw_parts(file_bytes_ptr, len) };
        let metadata = match crate::sync::cas::slice_metadata_only(slice) {
            Ok(m) => m,
            Err(_) => return std::ptr::null_mut(),
        };
        let chunk_size = crate::sync::cas::CHUNK_SIZE_BYTES;

        let json = serde_json::json!({
            "blob_hash": metadata.hash_hex(),
            "size_bytes": metadata.size_bytes,
            "chunk_count": metadata.chunk_count,
            "chunk_hashes": metadata.chunk_hashes.iter().map(|h| hex_encode(h)).collect::<Vec<_>>(),
            "chunks": metadata.chunk_hashes.iter().enumerate().map(|(idx, h)| {
                let start = idx * chunk_size;
                let size = len.saturating_sub(start).min(chunk_size);
                serde_json::json!({
                    "chunk_index": idx as u32,
                    "chunk_hash": hex_encode(h),
                    "size": size,
                })
            }).collect::<Vec<_>>(),
        });

        into_raw_cstring(json.to_string())
    })
    .unwrap_or(std::ptr::null_mut())
}

/// Assina um evento Nostr com BIP-340 Schnorr derivando o par de chaves a partir de uma semente (hex de 32 bytes)
#[no_mangle]
pub extern "C" fn connotes_sync_nostr_sign_event(
    seed_hex_ptr: *const c_char,
    event_id_hex_ptr: *const c_char,
) -> *mut c_char {
    if seed_hex_ptr.is_null() || event_id_hex_ptr.is_null() {
        return std::ptr::null_mut();
    }
    std::panic::catch_unwind(|| {
        let seed_str = unsafe { CStr::from_ptr(seed_hex_ptr) }.to_str().ok()?;
        let event_id_str = unsafe { CStr::from_ptr(event_id_hex_ptr) }.to_str().ok()?;

        let seed_vec = hex_decode(seed_str)?;
        let event_id_vec = hex_decode(event_id_str)?;

        if seed_vec.len() != 32 || event_id_vec.len() != 32 {
            return None;
        }

        let mut seed_32 = [0u8; 32];
        seed_32.copy_from_slice(&seed_vec);

        let mut event_id_32 = [0u8; 32];
        event_id_32.copy_from_slice(&event_id_vec);

        let (pubkey, sig) = crate::sync::crypto::nostr_sign_schnorr(&seed_32, &event_id_32).ok()?;

        let json = serde_json::json!({
            "pubkey": hex_encode(&pubkey),
            "sig": hex_encode(&sig),
        });

        Some(into_raw_cstring(json.to_string()))
    })
    .unwrap_or(None)
    .unwrap_or(std::ptr::null_mut())
}

/// Encapsula uma chave simétrica de 32 bytes para um peer via X25519 DH + BLAKE3 + ChaCha20-Poly1305.
#[no_mangle]
pub extern "C" fn connotes_sync_wrap_key_for_peer(
    sender_x25519_secret_hex_ptr: *const c_char,
    recipient_x25519_public_hex_ptr: *const c_char,
    key_to_wrap_hex_ptr: *const c_char,
) -> *mut c_char {
    if sender_x25519_secret_hex_ptr.is_null()
        || recipient_x25519_public_hex_ptr.is_null()
        || key_to_wrap_hex_ptr.is_null()
    {
        return std::ptr::null_mut();
    }
    std::panic::catch_unwind(|| {
        let sender_hex = unsafe { CStr::from_ptr(sender_x25519_secret_hex_ptr) }.to_str().ok()?;
        let recipient_hex = unsafe { CStr::from_ptr(recipient_x25519_public_hex_ptr) }.to_str().ok()?;
        let key_hex = unsafe { CStr::from_ptr(key_to_wrap_hex_ptr) }.to_str().ok()?;

        let sender_vec = hex_decode(sender_hex)?;
        let recipient_vec = hex_decode(recipient_hex)?;
        let key_vec = hex_decode(key_hex)?;
        if sender_vec.len() != 32 || recipient_vec.len() != 32 || key_vec.len() != 32 {
            return None;
        }

        let mut sender_secret = [0u8; 32];
        let mut recipient_public = [0u8; 32];
        let mut key_bytes = [0u8; 32];
        sender_secret.copy_from_slice(&sender_vec);
        recipient_public.copy_from_slice(&recipient_vec);
        key_bytes.copy_from_slice(&key_vec);

        let wrapped = crate::sync::crypto::wrap_key_for_peer(&sender_secret, &recipient_public, &key_bytes).ok()?;
        Some(into_raw_cstring(hex_encode(&wrapped)))
    })
    .unwrap_or(None)
    .unwrap_or(std::ptr::null_mut())
}

/// Desencapsula uma chave simétrica de 32 bytes recebida de um peer via X25519 DH + BLAKE3 + ChaCha20-Poly1305.
#[no_mangle]
pub extern "C" fn connotes_sync_unwrap_key_from_peer(
    recipient_x25519_secret_hex_ptr: *const c_char,
    sender_x25519_public_hex_ptr: *const c_char,
    wrapped_hex_ptr: *const c_char,
) -> *mut c_char {
    if recipient_x25519_secret_hex_ptr.is_null()
        || sender_x25519_public_hex_ptr.is_null()
        || wrapped_hex_ptr.is_null()
    {
        return std::ptr::null_mut();
    }
    std::panic::catch_unwind(|| {
        let recipient_hex = unsafe { CStr::from_ptr(recipient_x25519_secret_hex_ptr) }.to_str().ok()?;
        let sender_hex = unsafe { CStr::from_ptr(sender_x25519_public_hex_ptr) }.to_str().ok()?;
        let wrapped_hex = unsafe { CStr::from_ptr(wrapped_hex_ptr) }.to_str().ok()?;

        let recipient_vec = hex_decode(recipient_hex)?;
        let sender_vec = hex_decode(sender_hex)?;
        let wrapped_vec = hex_decode(wrapped_hex)?;
        if recipient_vec.len() != 32 || sender_vec.len() != 32 {
            return None;
        }

        let mut recipient_secret = [0u8; 32];
        let mut sender_public = [0u8; 32];
        recipient_secret.copy_from_slice(&recipient_vec);
        sender_public.copy_from_slice(&sender_vec);

        let unwrapped = crate::sync::crypto::unwrap_key_from_peer(&recipient_secret, &sender_public, &wrapped_vec).ok()?;
        Some(into_raw_cstring(hex_encode(&unwrapped)))
    })
    .unwrap_or(None)
    .unwrap_or(std::ptr::null_mut())
}

const MAX_CAS_JSON_BYTES: usize = 16 * 1024;
const MAX_PLOT_JSON_BYTES: usize = 1024 * 1024;
const MAX_HWR_JSON_BYTES: usize = 6 * 1024 * 1024;

/// Avalia expressao matematica simbolica/numerica usando o motor CAS local em Rust.
#[no_mangle]
pub extern "C" fn connotes_cas_solve(request_json_ptr: *const c_char) -> *mut c_char {
    std::panic::catch_unwind(|| -> Option<*mut c_char> {
        if request_json_ptr.is_null() {
            return None;
        }
        let cstr = unsafe { CStr::from_ptr(request_json_ptr) };
        if cstr.to_bytes().len() > MAX_CAS_JSON_BYTES {
            let err_json = serde_json::json!({
                "success": false,
                "parsed_latex": "",
                "result_latex": "",
                "result_plain": "",
                "numeric_value": null,
                "resolved_operation": "error",
                "detected_degrees": false,
                "used_numeric_fallback": false,
                "steps": [],
                "error": "Expressao excede o limite de tamanho (16 KB).",
            });
            return Some(into_raw_cstring(err_json.to_string()));
        }
        let req_str = cstr.to_str().ok()?;
        let req: crate::cas::CasRequest = match serde_json::from_str(req_str) {
            Ok(r) => r,
            Err(e) => {
                let err_json = serde_json::json!({
                    "success": false,
                    "parsed_latex": "",
                    "result_latex": "",
                    "result_plain": "",
                    "numeric_value": null,
                    "resolved_operation": "error",
                    "detected_degrees": false,
                    "used_numeric_fallback": false,
                    "steps": [],
                    "error": format!("JSON invalido para CAS: {e}"),
                });
                return Some(into_raw_cstring(err_json.to_string()));
            }
        };
        let resp = crate::cas::solve_cas_request(&req);
        serde_json::to_string(&resp).ok().map(into_raw_cstring)
    })
    .unwrap_or(None)
    .unwrap_or(std::ptr::null_mut())
}

/// Avalia expressoes matematicas em lote para o plotador 2D/3D (explicit, parametric, polar,
/// implicit, vector fields, surface 3D e regressao) retornando JSON liberavel por `connotes_free_string`.
#[no_mangle]
pub extern "C" fn connotes_cas_plot_json(req_json: *const c_char) -> *mut c_char {
    std::panic::catch_unwind(|| -> Option<*mut c_char> {
        if req_json.is_null() {
            return None;
        }
        let cstr = unsafe { CStr::from_ptr(req_json) };
        if cstr.to_bytes().len() > MAX_PLOT_JSON_BYTES {
            let err_json = serde_json::json!({
                "ok": false,
                "error": "Requisicao de plotagem excede o limite de tamanho (1 MB).",
            });
            return Some(into_raw_cstring(err_json.to_string()));
        }
        let req_str = cstr.to_str().ok()?;
        let resp_json = crate::cas::plot::plot_json(req_str);
        Some(into_raw_cstring(resp_json))
    })
    .unwrap_or(None)
    .unwrap_or(std::ptr::null_mut())
}

/// Reconhece tracos manuscritos matematicos em uma regiao do canvas para LaTeX estruturado.
#[no_mangle]
pub extern "C" fn connotes_hwr_recognize_strokes(request_json_ptr: *const c_char) -> *mut c_char {
    std::panic::catch_unwind(|| -> Option<*mut c_char> {
        if request_json_ptr.is_null() {
            return None;
        }
        let cstr = unsafe { CStr::from_ptr(request_json_ptr) };
        if cstr.to_bytes().len() > MAX_HWR_JSON_BYTES {
            return None;
        }
        let req_str = cstr.to_str().ok()?;
        let req: crate::hwr::HwrRequest = serde_json::from_str(req_str).ok()?;
        let resp = crate::hwr::recognize_region(&req);
        serde_json::to_string(&resp).ok().map(into_raw_cstring)
    })
    .unwrap_or(None)
    .unwrap_or(std::ptr::null_mut())
}

/// Verifica se o Windows possui pacote de reconhecimento de tinta nativo instalado (WinRT).
#[no_mangle]
pub extern "C" fn connotes_hwr_has_windows_ink() -> i32 {
    std::panic::catch_unwind(|| -> i32 {
        #[cfg(windows)]
        {
            if crate::hwr::windows_ink::has_windows_ink() {
                return 1;
            }
        }
        0
    })
    .unwrap_or(0)
}

/// Copia um modelo Zinnia `.model` para memória alinhada de 8 bytes no núcleo Rust e o inicializa.
#[no_mangle]
pub extern "C" fn connotes_hwr_init_zinnia_model(data: *const u8, len: usize) -> i32 {
    std::panic::catch_unwind(|| -> i32 {
        if data.is_null() || len == 0 || len > 128 * 1024 * 1024 {
            return 0;
        }
        let slice = unsafe { std::slice::from_raw_parts(data, len) };
        if crate::hwr::zinnia_sys::init_model_from_bytes(slice) {
            1
        } else {
            0
        }
    })
    .unwrap_or(0)
}

/// Reconhece traços manuscritos de uma célula de tabela (Windows Ink WinRT -> fallback Zinnia/geométrico).
#[no_mangle]
pub extern "C" fn connotes_hwr_recognize_table_cell(request_json_ptr: *const c_char) -> *mut c_char {
    std::panic::catch_unwind(|| -> Option<*mut c_char> {
        if request_json_ptr.is_null() {
            return None;
        }
        let cstr = unsafe { CStr::from_ptr(request_json_ptr) };
        if cstr.to_bytes().len() > MAX_HWR_JSON_BYTES {
            return None;
        }
        let req_str = cstr.to_str().ok()?;
        let req: crate::hwr::TableCellHwrRequest = serde_json::from_str(req_str).ok()?;
        let resp = crate::hwr::recognize_table_cell(&req);
        serde_json::to_string(&resp).ok().map(into_raw_cstring)
    })
    .unwrap_or(None)
    .unwrap_or(std::ptr::null_mut())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_ffi_sync_init_device_and_family() {
        let dev_name = CString::new("Tablet do Enzo").unwrap();
        let dev_ptr = connotes_sync_init_device(dev_name.as_ptr());
        assert!(!dev_ptr.is_null());

        let dev_str = unsafe { CStr::from_ptr(dev_ptr) }.to_str().unwrap();
        let dev_json: serde_json::Value = serde_json::from_str(dev_str).unwrap();
        assert_eq!(dev_json["device_name"], "Tablet do Enzo");
        assert!(dev_json["device_id"].is_string());
        connotes_free_string(dev_ptr);

        let fam_ptr = connotes_sync_create_family(dev_name.as_ptr());
        assert!(!fam_ptr.is_null());
        let fam_str = unsafe { CStr::from_ptr(fam_ptr) }.to_str().unwrap();
        let fam_json: serde_json::Value = serde_json::from_str(fam_str).unwrap();
        assert_eq!(fam_json["family_epoch"], 1);
        assert_eq!(fam_json["members"].as_array().unwrap().len(), 1);
        connotes_free_string(fam_ptr);
    }

    #[test]
    fn test_ffi_sync_seal_and_open_roundtrip() {
        let key_hex = CString::new("0102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f20").unwrap();
        let payload = CString::new("{\"action\": \"add_stroke\", \"points\": 42}").unwrap();

        let sealed_ptr = connotes_sync_seal_packet(key_hex.as_ptr(), payload.as_ptr());
        assert!(!sealed_ptr.is_null());
        let sealed_str = unsafe { CStr::from_ptr(sealed_ptr) }.to_str().unwrap();
        let sealed_cstr = CString::new(sealed_str).unwrap();

        let opened_ptr = connotes_sync_open_packet(key_hex.as_ptr(), sealed_cstr.as_ptr());
        assert!(!opened_ptr.is_null());
        let opened_str = unsafe { CStr::from_ptr(opened_ptr) }.to_str().unwrap();
        assert_eq!(opened_str, "{\"action\": \"add_stroke\", \"points\": 42}");

        connotes_free_string(sealed_ptr);
        connotes_free_string(opened_ptr);
    }

    #[test]
    fn test_ffi_sync_slice_blob() {
        let fake_pdf = vec![0xEEu8; 128 * 1024]; // 128 KB
        let meta_ptr = connotes_sync_slice_blob(fake_pdf.as_ptr(), fake_pdf.len());
        assert!(!meta_ptr.is_null());

        let meta_str = unsafe { CStr::from_ptr(meta_ptr) }.to_str().unwrap();
        let meta_json: serde_json::Value = serde_json::from_str(meta_str).unwrap();
        assert_eq!(meta_json["chunk_count"], 2);
        assert_eq!(meta_json["size_bytes"], 128 * 1024);

        connotes_free_string(meta_ptr);
    }

    #[test]
    fn test_ffi_sync_nostr_sign_event() {
        let seed = CString::new("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f").unwrap();
        let ev_id = CString::new("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa").unwrap();
        let res_ptr = connotes_sync_nostr_sign_event(seed.as_ptr(), ev_id.as_ptr());
        assert!(!res_ptr.is_null());

        let res_str = unsafe { CStr::from_ptr(res_ptr) }.to_str().unwrap();
        let res_json: serde_json::Value = serde_json::from_str(res_str).unwrap();
        assert!(res_json["pubkey"].is_string());
        assert!(res_json["sig"].is_string());
        assert_eq!(res_json["pubkey"].as_str().unwrap().len(), 64);
        assert_eq!(res_json["sig"].as_str().unwrap().len(), 128);

        connotes_free_string(res_ptr);
    }

    #[test]
    fn test_ffi_cas_solve_and_steps() {
        let req = CString::new(r#"{"expression":"x^2 - 9 = 0","operation":"auto","variable":"x","angle_mode":"rad"}"#).unwrap();
        let res_ptr = connotes_cas_solve(req.as_ptr());
        assert!(!res_ptr.is_null());
        let res_str = unsafe { CStr::from_ptr(res_ptr) }.to_str().unwrap();
        let json: serde_json::Value = serde_json::from_str(res_str).unwrap();
        assert_eq!(json["success"], true);
        assert!(json["steps"].as_array().unwrap().len() >= 2);
        connotes_free_string(res_ptr);
    }

    #[test]
    fn test_ffi_hwr_recognize_strokes() {
        let req = CString::new(r#"{"strokes":[[[10,20],[10,60]],[[30,40],[50,40]],[[40,28],[40,52]],[[70,20],[70,60]]]}"#).unwrap();
        let res_ptr = connotes_hwr_recognize_strokes(req.as_ptr());
        assert!(!res_ptr.is_null());
        let res_str = unsafe { CStr::from_ptr(res_ptr) }.to_str().unwrap();
        let json: serde_json::Value = serde_json::from_str(res_str).unwrap();
        assert!(json["latex"].as_str().unwrap().contains("1 + 1"));
        connotes_free_string(res_ptr);
    }

    #[test]
    fn test_ffi_hwr_table_cell_roundtrip() {
        let req = CString::new(
            r#"{"strokes":[[[12,8],[12,32]]],"column_hint":"numeric","cell_width":100,"cell_height":36}"#,
        )
        .unwrap();
        let res_ptr = connotes_hwr_recognize_table_cell(req.as_ptr());
        assert!(!res_ptr.is_null());
        let res_str = unsafe { CStr::from_ptr(res_ptr) }.to_str().unwrap();
        let json: serde_json::Value = serde_json::from_str(res_str).unwrap();
        assert!(json["engine"].is_string());
        connotes_free_string(res_ptr);
    }
}


