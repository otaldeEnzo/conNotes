use serde::{Deserialize, Serialize};
use std::fmt;

pub const CHUNK_SIZE_BYTES: usize = 64 * 1024; // 64 KB
pub const MAX_BLOB_SIZE_BYTES: u64 = 512 * 1024 * 1024; // 512 MiB

#[derive(Debug)]
pub enum CasError {
    ChunkCorrupted { index: u32 },
    MissingChunks { expected: u32, received: u32 },
    ChunkCountMismatch { expected: u32, actual: usize, size_bytes: u64 },
    BlobHashMismatch,
}

impl fmt::Display for CasError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            CasError::ChunkCorrupted { index } => write!(f, "Chunk #{} corrompido (falha no hash BLAKE3)", index),
            CasError::MissingChunks { expected, received } => {
                write!(f, "Faltam chunks para reconstrução (esperado: {}, recebido: {})", expected, received)
            }
            CasError::ChunkCountMismatch { expected, actual, size_bytes } => {
                write!(f, "Metadados CAS inválidos (chunk_count={}, hashes={}, size_bytes={})", expected, actual, size_bytes)
            }
            CasError::BlobHashMismatch => write!(f, "O hash final do blob reconstruído não confere com o metadado"),
        }
    }
}

impl std::error::Error for CasError {}

/// Metadados de um anexo pesado (PDF de slides, foto de lousa, etc.)
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct BlobMetadata {
    pub hash: [u8; 32],
    pub size_bytes: u64,
    pub chunk_count: u32,
    pub chunk_hashes: Vec<[u8; 32]>,
}

impl BlobMetadata {
    pub fn hash_hex(&self) -> String {
        hex::encode(self.hash)
    }
}

/// Um bloco de 64 KB de um anexo
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct BlobChunk {
    pub blob_hash: [u8; 32],
    pub chunk_index: u32,
    pub chunk_hash: [u8; 32],
    pub data: Vec<u8>,
}

/// Helper para codificar hex sem dependência externa
mod hex {
    pub fn encode(bytes: [u8; 32]) -> String {
        let mut s = String::with_capacity(64);
        for b in bytes {
            s.push_str(&format!("{:02x}", b));
        }
        s
    }
}

/// Processa um buffer binário completo (ex: PDF ou imagem carregado), calcula o hash BLAKE3
/// e divide em chunks de 64 KB para transmissão sob demanda.
pub fn slice_into_chunks(data: &[u8]) -> (BlobMetadata, Vec<BlobChunk>) {
    let blob_hash: [u8; 32] = *blake3::hash(data).as_bytes();

    if data.is_empty() {
        let meta = BlobMetadata {
            hash: blob_hash,
            size_bytes: 0,
            chunk_count: 0,
            chunk_hashes: Vec::new(),
        };
        return (meta, Vec::new());
    }

    let chunks_raw: Vec<&[u8]> = data.chunks(CHUNK_SIZE_BYTES).collect();
    let chunk_count = chunks_raw.len() as u32;

    let mut chunk_hashes = Vec::with_capacity(chunks_raw.len());
    let mut blob_chunks = Vec::with_capacity(chunks_raw.len());

    for (i, slice) in chunks_raw.into_iter().enumerate() {
        let chunk_hash: [u8; 32] = *blake3::hash(slice).as_bytes();
        chunk_hashes.push(chunk_hash);

        blob_chunks.push(BlobChunk {
            blob_hash,
            chunk_index: i as u32,
            chunk_hash,
            data: slice.to_vec(),
        });
    }

    let metadata = BlobMetadata {
        hash: blob_hash,
        size_bytes: data.len() as u64,
        chunk_count,
        chunk_hashes,
    };

    (metadata, blob_chunks)
}

/// Calcula metadados e hashes BLAKE3 de chunks de 64 KB sem copiar os dados para Vec<BlobChunk>.
pub fn slice_metadata_only(data: &[u8]) -> Result<BlobMetadata, CasError> {
    if (data.len() as u64) > MAX_BLOB_SIZE_BYTES {
        return Err(CasError::ChunkCountMismatch {
            expected: 0,
            actual: 0,
            size_bytes: data.len() as u64,
        });
    }

    let blob_hash: [u8; 32] = *blake3::hash(data).as_bytes();
    if data.is_empty() {
        return Ok(BlobMetadata {
            hash: blob_hash,
            size_bytes: 0,
            chunk_count: 0,
            chunk_hashes: Vec::new(),
        });
    }

    let chunks_iter = data.chunks(CHUNK_SIZE_BYTES);
    let chunk_count = chunks_iter.len() as u32;
    let mut chunk_hashes = Vec::with_capacity(chunks_iter.len());
    for slice in chunks_iter {
        chunk_hashes.push(*blake3::hash(slice).as_bytes());
    }

    Ok(BlobMetadata {
        hash: blob_hash,
        size_bytes: data.len() as u64,
        chunk_count,
        chunk_hashes,
    })
}

/// Reconstroi o arquivo binário original a partir de uma lista de chunks, verificando a integridade
/// de cada bloco individual e o hash global do arquivo.
pub fn reassemble_blob(metadata: &BlobMetadata, mut chunks: Vec<BlobChunk>) -> Result<Vec<u8>, CasError> {
    if metadata.chunk_hashes.len() != metadata.chunk_count as usize
        || metadata.size_bytes > MAX_BLOB_SIZE_BYTES
        || metadata.size_bytes > (metadata.chunk_count as u64).saturating_mul(CHUNK_SIZE_BYTES as u64)
    {
        return Err(CasError::ChunkCountMismatch {
            expected: metadata.chunk_count,
            actual: metadata.chunk_hashes.len(),
            size_bytes: metadata.size_bytes,
        });
    }

    if chunks.len() as u32 != metadata.chunk_count {
        return Err(CasError::MissingChunks {
            expected: metadata.chunk_count,
            received: chunks.len() as u32,
        });
    }

    // Garante ordenação correta por índice
    chunks.sort_by_key(|c| c.chunk_index);

    let mut buffer = Vec::with_capacity(metadata.size_bytes as usize);

    for (i, chunk) in chunks.into_iter().enumerate() {
        if chunk.chunk_index != i as u32 || chunk.blob_hash != metadata.hash {
            return Err(CasError::ChunkCorrupted { index: i as u32 });
        }

        let computed_chunk_hash: [u8; 32] = *blake3::hash(&chunk.data).as_bytes();
        if computed_chunk_hash != chunk.chunk_hash || computed_chunk_hash != metadata.chunk_hashes[i] {
            return Err(CasError::ChunkCorrupted { index: i as u32 });
        }

        buffer.extend_from_slice(&chunk.data);
    }

    let reassembled_hash: [u8; 32] = *blake3::hash(&buffer).as_bytes();
    if reassembled_hash != metadata.hash {
        return Err(CasError::BlobHashMismatch);
    }

    Ok(buffer)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_cas_chunking_and_reassembly() {
        // Gera 150 KB de dados (deve criar 3 chunks: 64KB + 64KB + 22KB)
        let sample_data = vec![0xABu8; 150 * 1024];

        let (metadata, chunks) = slice_into_chunks(&sample_data);
        assert_eq!(metadata.chunk_count, 3);
        assert_eq!(chunks.len(), 3);
        assert_eq!(metadata.size_bytes, 150 * 1024);

        let reassembled = reassemble_blob(&metadata, chunks).expect("Reconstrução deve ter sucesso");
        assert_eq!(reassembled, sample_data);
    }

    #[test]
    fn test_cas_chunk_corruption_detected() {
        let sample_data = vec![0xCDu8; 100 * 1024];
        let (metadata, mut chunks) = slice_into_chunks(&sample_data);

        // Adulterar 1 byte no primeiro chunk
        chunks[0].data[0] ^= 0xFF;

        let result = reassemble_blob(&metadata, chunks);
        assert!(matches!(result, Err(CasError::ChunkCorrupted { index: 0 })));
    }

    #[test]
    fn test_cas_slice_metadata_only_matches_full_slice() {
        let sample_data = vec![0x7Au8; 150 * 1024];
        let (full_meta, _) = slice_into_chunks(&sample_data);
        let fast_meta = slice_metadata_only(&sample_data).expect("Metadata-only deve ter sucesso");
        assert_eq!(full_meta, fast_meta);
    }

    #[test]
    fn test_cas_reassemble_rejects_mismatched_metadata() {
        let sample_data = vec![0x11u8; 64 * 1024];
        let (mut meta, chunks) = slice_into_chunks(&sample_data);
        meta.chunk_hashes.clear();
        let res = reassemble_blob(&meta, chunks);
        assert!(matches!(res, Err(CasError::ChunkCountMismatch { .. })));
    }

    #[test]
    fn test_cas_reassemble_rejects_mismatched_blob_hash() {
        let sample_data = vec![0x22u8; 64 * 1024];
        let (meta, mut chunks) = slice_into_chunks(&sample_data);
        chunks[0].blob_hash[0] ^= 0xFF;
        let res = reassemble_blob(&meta, chunks);
        assert!(matches!(res, Err(CasError::ChunkCorrupted { index: 0 })));
    }
}
