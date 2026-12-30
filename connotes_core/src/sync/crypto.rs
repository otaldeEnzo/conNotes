use argon2::{Algorithm, Argon2, Params, Version};
use chacha20poly1305::{
    aead::{Aead, KeyInit},
    ChaCha20Poly1305, Nonce,
};
use ed25519_dalek::{Signature, Signer, SigningKey, VerifyingKey};
use hmac::{Hmac, Mac};
use rand::rngs::OsRng;
use rand::RngCore;
use serde::{Deserialize, Serialize};
use sha2::Sha256;
use std::fmt;
use uuid::Uuid;
use x25519_dalek::{PublicKey as X25519Public, StaticSecret as X25519Secret};

type HmacSha256 = Hmac<Sha256>;

pub const NONCE_LEN: usize = 12;
pub const TAG_LEN: usize = 16;
pub const KEY_LEN: usize = 32;

#[derive(Debug)]
pub enum CryptoError {
    EncryptionFailed,
    DecryptionFailed,
    PayloadTooShort,
    SignatureInvalid,
    InvalidKeyLength,
    KdfError(String),
}

impl fmt::Display for CryptoError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            CryptoError::EncryptionFailed => write!(f, "Falha na cifragem ChaCha20-Poly1305"),
            CryptoError::DecryptionFailed => write!(f, "Falha na decifragem ChaCha20-Poly1305 (chave ou tag incorreta)"),
            CryptoError::PayloadTooShort => write!(f, "Payload selado muito curto (menor que nonce + tag)"),
            CryptoError::SignatureInvalid => write!(f, "Assinatura digital Ed25519 inválida"),
            CryptoError::InvalidKeyLength => write!(f, "Comprimento de chave inválido"),
            CryptoError::KdfError(msg) => write!(f, "Erro na derivação de chave Argon2: {}", msg),
        }
    }
}

impl std::error::Error for CryptoError {}

/// Identidade criptográfica persistente do dispositivo
#[derive(Clone, Serialize, Deserialize)]
pub struct DeviceIdentity {
    pub device_id: Uuid,
    pub device_name: String,
    pub signing_key_bytes: [u8; 32],
    pub x25519_secret_bytes: [u8; 32],
}

impl DeviceIdentity {
    /// Gera uma nova identidade aleatória usando o gerador de entropia do SO (OsRng)
    pub fn generate(device_name: String) -> Self {
        let mut rng = OsRng;
        let mut signing_bytes = [0u8; 32];
        rng.fill_bytes(&mut signing_bytes);

        let mut x25519_bytes = [0u8; 32];
        rng.fill_bytes(&mut x25519_bytes);

        Self {
            device_id: Uuid::new_v4(),
            device_name,
            signing_key_bytes: signing_bytes,
            x25519_secret_bytes: x25519_bytes,
        }
    }

    /// Retorna a chave pública de verificação Ed25519
    pub fn verifying_key(&self) -> VerifyingKey {
        let signing_key = SigningKey::from_bytes(&self.signing_key_bytes);
        signing_key.verifying_key()
    }

    /// Assina um payload binário com Ed25519
    pub fn sign(&self, data: &[u8]) -> Signature {
        let signing_key = SigningKey::from_bytes(&self.signing_key_bytes);
        signing_key.sign(data)
    }

    /// Retorna a chave pública X25519 para Diffie-Hellman
    pub fn x25519_public(&self) -> X25519Public {
        let secret = X25519Secret::from(self.x25519_secret_bytes);
        X25519Public::from(&secret)
    }
}

/// Representa um membro reconhecido e confiável da Família de Dispositivos
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct FamilyMember {
    pub device_id: Uuid,
    pub device_name: String,
    pub ed25519_public: [u8; 32],
    pub added_at_epoch: u32,
}

/// O "Passaporte da Família": Certificado mestre compartilhado por todos os membros
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct FamilyPassport {
    pub family_id: Uuid,
    pub family_epoch: u32,
    pub family_secret_key: [u8; 32],
    pub members: Vec<FamilyMember>,
}

impl FamilyPassport {
    /// Cria uma nova família de dispositivos tendo o dispositivo local como primeiro membro
    pub fn create_new(local: &DeviceIdentity) -> Self {
        let mut rng = OsRng;
        let mut secret = [0u8; 32];
        rng.fill_bytes(&mut secret);

        let initial_member = FamilyMember {
            device_id: local.device_id,
            device_name: local.device_name.clone(),
            ed25519_public: local.verifying_key().to_bytes(),
            added_at_epoch: 1,
        };

        Self {
            family_id: Uuid::new_v4(),
            family_epoch: 1,
            family_secret_key: secret,
            members: vec![initial_member],
        }
    }

    /// Adiciona um novo membro legítimo à família
    pub fn add_member(&mut self, member: FamilyMember) {
        if !self.members.iter().any(|m| m.device_id == member.device_id) {
            self.members.push(member);
        }
    }

    /// Revoga um membro (aparelho perdido/roubado) rotacionando a época e a chave secreta
    pub fn revoke_member(&mut self, device_id: Uuid) -> bool {
        let initial_len = self.members.len();
        self.members.retain(|m| m.device_id != device_id);

        if self.members.len() < initial_len {
            // Rotaciona a chave da família
            self.family_epoch = self.family_epoch.saturating_add(1);
            let mut rng = OsRng;
            rng.fill_bytes(&mut self.family_secret_key);
            true
        } else {
            false
        }
    }
}

/// Cifra um payload usando ChaCha20-Poly1305 (AEAD 256 bits).
/// Retorna o buffer empacotado: [Nonce de 12 bytes || Ciphertext + Poly1305 Tag de 16 bytes].
pub fn seal_payload(key: &[u8; 32], plaintext: &[u8]) -> Result<Vec<u8>, CryptoError> {
    let cipher = ChaCha20Poly1305::new_from_slice(key)
        .map_err(|_| CryptoError::InvalidKeyLength)?;

    let mut nonce_bytes = [0u8; NONCE_LEN];
    OsRng.fill_bytes(&mut nonce_bytes);
    let nonce = Nonce::from_slice(&nonce_bytes);

    let ciphertext = cipher
        .encrypt(nonce, plaintext)
        .map_err(|_| CryptoError::EncryptionFailed)?;

    let mut sealed = Vec::with_capacity(NONCE_LEN + ciphertext.len());
    sealed.extend_from_slice(&nonce_bytes);
    sealed.extend_from_slice(&ciphertext);
    Ok(sealed)
}

/// Decifra um payload empacotado [Nonce de 12 bytes || Ciphertext + Tag].
pub fn open_payload(key: &[u8; 32], sealed: &[u8]) -> Result<Vec<u8>, CryptoError> {
    if sealed.len() < NONCE_LEN + TAG_LEN {
        return Err(CryptoError::PayloadTooShort);
    }

    let (nonce_bytes, ciphertext) = sealed.split_at(NONCE_LEN);
    let cipher = ChaCha20Poly1305::new_from_slice(key)
        .map_err(|_| CryptoError::InvalidKeyLength)?;
    let nonce = Nonce::from_slice(nonce_bytes);

    cipher
        .decrypt(nonce, ciphertext)
        .map_err(|_| CryptoError::DecryptionFailed)
}

/// Deriva uma chave de sessão efêmera de 256 bits a partir de um PIN de 6 dígitos
/// usando Argon2id para proteção contra ataques de força bruta offline.
pub fn derive_pin_key(pin: &str, salt: &[u8]) -> Result<[u8; 32], CryptoError> {
    let params = Params::new(16384, 2, 1, Some(32))
        .map_err(|e| CryptoError::KdfError(e.to_string()))?;
    let argon2 = Argon2::new(Algorithm::Argon2id, Version::V0x13, params);

    let mut output_key = [0u8; 32];
    argon2
        .hash_password_into(pin.as_bytes(), salt, &mut output_key)
        .map_err(|e| CryptoError::KdfError(e.to_string()))?;

    Ok(output_key)
}

/// Deriva um canal diário anônimo para escuta em relays Nostr via HMAC-SHA256.
/// Nenhum estranho consegue correlacionar o canal à sua identidade sem a chave da família.
pub fn derive_daily_channel(family_key: &[u8; 32], date_utc: &str) -> [u8; 32] {
    let mut mac = <HmacSha256 as Mac>::new_from_slice(family_key)
        .expect("HMAC pode aceitar chaves de qualquer tamanho");
    mac.update(b"connotes-nostr-v1:");
    mac.update(date_utc.as_bytes());
    mac.finalize().into_bytes().into()
}

/// Deriva o hash de beacon rotativo por hora para descoberta em rede local (LAN UDP)
pub fn derive_hourly_beacon(family_key: &[u8; 32], hour_timestamp: u64) -> [u8; 32] {
    let mut mac = <HmacSha256 as Mac>::new_from_slice(family_key)
        .expect("HMAC aceita chaves de 32 bytes");
    mac.update(b"connotes-lan-beacon-v1:");
    mac.update(&hour_timestamp.to_be_bytes());
    mac.finalize().into_bytes().into()
}

/// Deriva o par de chaves BIP-340 e assina um ID de evento Nostr usando Schnorr secp256k1
pub fn nostr_sign_schnorr(seed_32: &[u8; 32], event_id_32: &[u8; 32]) -> Result<([u8; 32], [u8; 64]), CryptoError> {
    let signing_key = k256::schnorr::SigningKey::from_bytes(seed_32)
        .map_err(|e| CryptoError::KdfError(e.to_string()))?;
    let verifying_key = signing_key.verifying_key();
    let pubkey_bytes: [u8; 32] = verifying_key.to_bytes().into();
    let mut aux_rand = [0u8; 32];
    OsRng.fill_bytes(&mut aux_rand);
    let sig = signing_key
        .sign_raw(event_id_32, &aux_rand)
        .map_err(|e| CryptoError::KdfError(e.to_string()))?;
    let sig_bytes: [u8; 64] = sig.to_bytes().into();
    Ok((pubkey_bytes, sig_bytes))
}

/// Encapsula uma chave simétrica de 32 bytes para um peer usando X25519 DH + BLAKE3 KDF + ChaCha20-Poly1305.
pub fn wrap_key_for_peer(
    sender_x25519_secret: &[u8; 32],
    recipient_x25519_public: &[u8; 32],
    plaintext_key: &[u8; 32],
) -> Result<Vec<u8>, CryptoError> {
    let secret = X25519Secret::from(*sender_x25519_secret);
    let public = X25519Public::from(*recipient_x25519_public);
    let shared = secret.diffie_hellman(&public);
    let wrap_key = blake3::derive_key("connotes-sync-keywrap-v1", shared.as_bytes());
    seal_payload(&wrap_key, plaintext_key)
}

/// Desencapsula uma chave simétrica de 32 bytes recebida de um peer via X25519 DH + BLAKE3 KDF + ChaCha20-Poly1305.
pub fn unwrap_key_from_peer(
    recipient_x25519_secret: &[u8; 32],
    sender_x25519_public: &[u8; 32],
    wrapped: &[u8],
) -> Result<[u8; 32], CryptoError> {
    let secret = X25519Secret::from(*recipient_x25519_secret);
    let public = X25519Public::from(*sender_x25519_public);
    let shared = secret.diffie_hellman(&public);
    let wrap_key = blake3::derive_key("connotes-sync-keywrap-v1", shared.as_bytes());
    let plain = open_payload(&wrap_key, wrapped)?;
    if plain.len() != KEY_LEN {
        return Err(CryptoError::InvalidKeyLength);
    }
    let mut out = [0u8; KEY_LEN];
    out.copy_from_slice(&plain);
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use ed25519_dalek::Verifier;

    #[test]
    fn test_device_identity_generation_and_signatures() {
        let dev = DeviceIdentity::generate("Tablet".to_string());
        let data = b"diff do traco de ink";
        let sig = dev.sign(data);

        let verifier = dev.verifying_key();
        assert!(verifier.verify(data, &sig).is_ok());

        // Assinatura deve falhar para dados alterados
        assert!(verifier.verify(b"dados adulterados", &sig).is_err());
    }

    #[test]
    fn test_seal_and_open_payload() {
        let key = [42u8; 32];
        let message = b"Payload confidencial com notas de calculo";

        let sealed = seal_payload(&key, message).expect("Cifragem deve ter sucesso");
        assert_ne!(sealed, message);

        let decrypted = open_payload(&key, &sealed).expect("Decifragem deve ter sucesso");
        assert_eq!(decrypted, message);
    }

    #[test]
    fn test_open_payload_with_wrong_key_fails() {
        let key1 = [1u8; 32];
        let key2 = [2u8; 32];
        let message = b"Mensagem secreta";

        let sealed = seal_payload(&key1, message).unwrap();
        let result = open_payload(&key2, &sealed);

        assert!(matches!(result, Err(CryptoError::DecryptionFailed)));
    }

    #[test]
    fn test_pin_key_derivation_deterministic() {
        let pin = "491823";
        let salt = b"connotes-salt-pair";

        let key1 = derive_pin_key(pin, salt).expect("Derivação deve funcionar");
        let key2 = derive_pin_key(pin, salt).expect("Derivação deve funcionar");
        assert_eq!(key1, key2);

        let key3 = derive_pin_key("999999", salt).unwrap();
        assert_ne!(key1, key3);
    }

    #[test]
    fn test_family_passport_lifecycle_and_revocation() {
        let dev1 = DeviceIdentity::generate("PC".to_string());
        let dev2 = DeviceIdentity::generate("Tablet".to_string());

        let mut passport = FamilyPassport::create_new(&dev1);
        assert_eq!(passport.family_epoch, 1);
        assert_eq!(passport.members.len(), 1);

        passport.add_member(FamilyMember {
            device_id: dev2.device_id,
            device_name: dev2.device_name.clone(),
            ed25519_public: dev2.verifying_key().to_bytes(),
            added_at_epoch: 1,
        });
        assert_eq!(passport.members.len(), 2);

        // Revoga o tablet
        let old_key = passport.family_secret_key;
        let revoked = passport.revoke_member(dev2.device_id);
        assert!(revoked);
        assert_eq!(passport.family_epoch, 2);
        assert_eq!(passport.members.len(), 1);
        assert_ne!(passport.family_secret_key, old_key);
    }

    #[test]
    fn test_derive_daily_channel_changes_with_date() {
        let key = [77u8; 32];
        let chan1 = derive_daily_channel(&key, "2026-11-06");
        let chan2 = derive_daily_channel(&key, "2026-11-07");

        assert_ne!(chan1, chan2);
    }

    #[test]
    fn test_nostr_sign_schnorr_roundtrip() {
        let seed = [42u8; 32];
        let event_id = [123u8; 32];
        let (pubkey, sig) = nostr_sign_schnorr(&seed, &event_id).expect("Schnorr signing should succeed");
        assert_eq!(pubkey.len(), 32);
        assert_eq!(sig.len(), 64);
        let verifying_key = k256::schnorr::VerifyingKey::from_bytes(&pubkey).unwrap();
        let signature = k256::schnorr::Signature::try_from(sig.as_slice()).unwrap();
        assert!(verifying_key.verify_raw(&event_id, &signature).is_ok());
    }

    #[test]
    fn test_x25519_key_wrap_and_unwrap_roundtrip() {
        let sender = DeviceIdentity::generate("Desktop".to_string());
        let recipient = DeviceIdentity::generate("Tablet".to_string());
        let intruder = DeviceIdentity::generate("Intruder".to_string());
        let new_family_key = [99u8; 32];

        let wrapped = wrap_key_for_peer(
            &sender.x25519_secret_bytes,
            recipient.x25519_public().as_bytes(),
            &new_family_key,
        )
        .expect("wrap deve ter sucesso");

        let unwrapped = unwrap_key_from_peer(
            &recipient.x25519_secret_bytes,
            sender.x25519_public().as_bytes(),
            &wrapped,
        )
        .expect("unwrap deve ter sucesso");
        assert_eq!(unwrapped, new_family_key);

        let bad = unwrap_key_from_peer(
            &intruder.x25519_secret_bytes,
            sender.x25519_public().as_bytes(),
            &wrapped,
        );
        assert!(matches!(bad, Err(CryptoError::DecryptionFailed)));
    }
}
