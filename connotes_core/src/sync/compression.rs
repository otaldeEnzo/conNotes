use serde::de::DeserializeOwned;
use serde::Serialize;
use std::fmt;

#[derive(Debug)]
pub enum CompressionError {
    Serialization(bincode::Error),
    Deserialization(bincode::Error),
    Decompression(lz4_flex::block::DecompressError),
}

impl fmt::Display for CompressionError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            CompressionError::Serialization(e) => write!(f, "Erro de serialização bincode: {}", e),
            CompressionError::Deserialization(e) => write!(f, "Erro de deserialização bincode: {}", e),
            CompressionError::Decompression(e) => write!(f, "Erro de descompressão LZ4: {}", e),
        }
    }
}

impl std::error::Error for CompressionError {}

/// Comprime um buffer de bytes usando LZ4 puro em memória (> 4 GB/s)
pub fn compress_bytes(input: &[u8]) -> Vec<u8> {
    lz4_flex::compress_prepend_size(input)
}

/// Descomprime um buffer LZ4 previamente comprimido
pub fn decompress_bytes(compressed: &[u8]) -> Result<Vec<u8>, CompressionError> {
    lz4_flex::decompress_size_prepended(compressed).map_err(CompressionError::Decompression)
}

/// Serializa uma estrutura Rust em binário (`bincode`) e aplica compressão nativa LZ4
pub fn serialize_and_compress<T: Serialize>(value: &T) -> Result<Vec<u8>, CompressionError> {
    let raw_bytes = bincode::serialize(value).map_err(CompressionError::Serialization)?;
    Ok(compress_bytes(&raw_bytes))
}

/// Descomprime o payload LZ4 e deserializa de volta para a estrutura tipada
pub fn decompress_and_deserialize<T: DeserializeOwned>(compressed: &[u8]) -> Result<T, CompressionError> {
    let raw_bytes = decompress_bytes(compressed)?;
    bincode::deserialize(&raw_bytes).map_err(CompressionError::Deserialization)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::document::{InkStroke, StrokePoint};
    use crate::sync::crdt::SyncDeltaOp;
    use crate::sync::hlc::HlcTimestamp;
    use uuid::Uuid;

    #[test]
    fn test_lz4_compression_roundtrip() {
        let note_id = Uuid::new_v4();
        let stroke = InkStroke::new(
            (0..500)
                .map(|i| StrokePoint {
                    x: i as f32,
                    y: (i * 2) as f32,
                    pressure: 0.8,
                    timestamp: i as u64,
                })
                .collect(),
            [0.2, 0.5, 0.9, 1.0],
            3.0,
        );

        let op = SyncDeltaOp::StrokeAdded {
            note_id,
            stroke,
            hlc: HlcTimestamp::new(1700000000, 1, 42),
        };

        let compressed = serialize_and_compress(&op).expect("Compressão deve funcionar");
        let raw_size = bincode::serialize(&op).unwrap().len();

        // O traço com 500 pontos deve comprimir significativamente
        assert!(compressed.len() < raw_size);

        let restored: SyncDeltaOp = decompress_and_deserialize(&compressed)
            .expect("Descompressão e deserialização devem funcionar");
        assert_eq!(op, restored);
    }
}
