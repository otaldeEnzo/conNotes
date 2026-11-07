use std::collections::HashMap;
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::document::InkStroke;
use crate::sync::hlc::HlcTimestamp;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum NoteLifecycleAction {
    Create,
    Rename,
    MoveFolder,
    Trash,
    Restore,
    DeletePermanent,
}

/// Operações atômicas de sincronização (micro-diffs com carimbo causal HLC)
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub enum SyncDeltaOp {
    /// Novo traço adicionado à nota (emitido no onPointerUp da Stylus)
    StrokeAdded {
        note_id: Uuid,
        stroke: InkStroke,
        hlc: HlcTimestamp,
    },
    /// Traços apagados com a borracha
    StrokesRemoved {
        note_id: Uuid,
        stroke_ids: Vec<Uuid>,
        hlc: HlcTimestamp,
    },
    /// Traços transladados ou movidos no canvas
    StrokesTransformed {
        note_id: Uuid,
        stroke_ids: Vec<Uuid>,
        dx: f32,
        dy: f32,
        hlc: HlcTimestamp,
    },
    /// Card de Markdown, LaTeX ou Mídia criado ou editado
    CardUpserted {
        note_id: Uuid,
        card_id: Uuid,
        card_json: String,
        hlc: HlcTimestamp,
    },
    /// Card excluído do canvas
    CardRemoved {
        note_id: Uuid,
        card_id: Uuid,
        hlc: HlcTimestamp,
    },
    /// Ação no ciclo de vida da nota (criação, renomeação, lixeira, etc.)
    NoteLifecycle {
        note_id: Uuid,
        action: NoteLifecycleAction,
        title: String,
        folder_id: Option<Uuid>,
        hlc: HlcTimestamp,
    },
    /// Estado leve de "Continuar de onde parei" (Session Handoff)
    SessionHandoff {
        device_id: Uuid,
        device_name: String,
        note_id: Uuid,
        pan_x: f32,
        pan_y: f32,
        zoom: f32,
        active_pdf_page: Option<u32>,
        hlc: HlcTimestamp,
    },
}

impl SyncDeltaOp {
    pub fn hlc(&self) -> &HlcTimestamp {
        match self {
            SyncDeltaOp::StrokeAdded { hlc, .. } => hlc,
            SyncDeltaOp::StrokesRemoved { hlc, .. } => hlc,
            SyncDeltaOp::StrokesTransformed { hlc, .. } => hlc,
            SyncDeltaOp::CardUpserted { hlc, .. } => hlc,
            SyncDeltaOp::CardRemoved { hlc, .. } => hlc,
            SyncDeltaOp::NoteLifecycle { hlc, .. } => hlc,
            SyncDeltaOp::SessionHandoff { hlc, .. } => hlc,
        }
    }
}

/// Vetor de Estado (StateVector) para Anti-Entropy Gossip
/// Mapeia o ID do dispositivo (ou nó) para o último carimbo HLC que já processamos dele.
#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
pub struct StateVector {
    pub entries: HashMap<u64, HlcTimestamp>,
}

impl StateVector {
    pub fn new() -> Self {
        Self {
            entries: HashMap::new(),
        }
    }

    /// Atualiza o vetor com um carimbo observado de determinado nó
    pub fn observe(&mut self, hlc: &HlcTimestamp) {
        let entry = self.entries.entry(hlc.node_id).or_insert(*hlc);
        if *hlc > *entry {
            *entry = *hlc;
        }
    }

    /// Verifica se uma operação com o carimbo dado é nova para este vetor
    pub fn is_new(&self, hlc: &HlcTimestamp) -> bool {
        match self.entries.get(&hlc.node_id) {
            Some(known_hlc) => hlc > known_hlc,
            None => true,
        }
    }

    /// Retorna as operações do histórico local que o vetor remoto ainda não possui
    pub fn filter_missing_deltas<'a>(
        &self,
        local_history: &'a [SyncDeltaOp],
    ) -> Vec<&'a SyncDeltaOp> {
        local_history
            .iter()
            .filter(|op| self.is_new(op.hlc()))
            .collect()
    }
}

/// Algoritmo simples e determinístico de 3-Way Line Merge para blocos de texto/Markdown.
/// Permite que edições em linhas diferentes se fundam automaticamente sem conflitos.
pub fn merge_text_lines(base: &str, local: &str, remote: &str) -> String {
    if local == remote {
        return local.to_string();
    }
    if local == base {
        return remote.to_string();
    }
    if remote == base {
        return local.to_string();
    }

    let base_lines: Vec<&str> = base.lines().collect();
    let local_lines: Vec<&str> = local.lines().collect();
    let remote_lines: Vec<&str> = remote.lines().collect();

    let mut result = Vec::new();
    let max_lines = local_lines.len().max(remote_lines.len());

    for i in 0..max_lines {
        let b = base_lines.get(i).copied();
        let l = local_lines.get(i).copied();
        let r = remote_lines.get(i).copied();

        match (l, r) {
            (Some(l_str), Some(r_str)) => {
                if l_str == r_str {
                    result.push(l_str);
                } else if Some(l_str) == b {
                    result.push(r_str);
                } else if Some(r_str) == b {
                    result.push(l_str);
                } else {
                    // Ambas as partes alteraram a mesma linha: preserva ambas ordenadamente
                    result.push(l_str);
                    result.push(r_str);
                }
            }
            (Some(l_str), None) => {
                if Some(l_str) != b {
                    result.push(l_str);
                }
            }
            (None, Some(r_str)) => {
                if Some(r_str) != b {
                    result.push(r_str);
                }
            }
            (None, None) => break,
        }
    }

    result.join("\n")
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::document::StrokePoint;

    #[test]
    fn test_state_vector_tracking_and_filtering() {
        let mut vector = StateVector::new();

        let hlc_node1_t1 = HlcTimestamp::new(100, 0, 1);
        let hlc_node1_t2 = HlcTimestamp::new(200, 0, 1);
        let hlc_node2_t1 = HlcTimestamp::new(150, 0, 2);

        assert!(vector.is_new(&hlc_node1_t1));

        vector.observe(&hlc_node1_t1);
        assert!(!vector.is_new(&hlc_node1_t1));
        assert!(vector.is_new(&hlc_node1_t2));
        assert!(vector.is_new(&hlc_node2_t1));

        let note_id = Uuid::new_v4();
        let stroke = InkStroke::new(
            vec![StrokePoint {
                x: 0.0,
                y: 0.0,
                pressure: 1.0,
                timestamp: 0,
            }],
            [1.0, 0.0, 0.0, 1.0],
            2.0,
        );

        let ops = vec![
            SyncDeltaOp::StrokeAdded {
                note_id,
                stroke: stroke.clone(),
                hlc: hlc_node1_t1,
            },
            SyncDeltaOp::StrokeAdded {
                note_id,
                stroke: stroke.clone(),
                hlc: hlc_node1_t2,
            },
            SyncDeltaOp::StrokeAdded {
                note_id,
                stroke,
                hlc: hlc_node2_t1,
            },
        ];

        let missing = vector.filter_missing_deltas(&ops);
        assert_eq!(missing.len(), 2);
        assert_eq!(missing[0].hlc(), &hlc_node1_t2);
        assert_eq!(missing[1].hlc(), &hlc_node2_t1);
    }

    #[test]
    fn test_3_way_text_line_merge_non_conflicting() {
        let base = "Linha 1\nLinha 2\nLinha 3";
        let local = "Linha 1 (editada no tablet)\nLinha 2\nLinha 3";
        let remote = "Linha 1\nLinha 2\nLinha 3 (editada no pc)";

        let merged = merge_text_lines(base, local, remote);
        assert_eq!(
            merged,
            "Linha 1 (editada no tablet)\nLinha 2\nLinha 3 (editada no pc)"
        );
    }

    #[test]
    fn test_3_way_text_line_merge_same_line_concurrent() {
        let base = "Fórmula: x^2";
        let local = "Fórmula: x^2 + y^2";
        let remote = "Fórmula: x^2 + z^2";

        let merged = merge_text_lines(base, local, remote);
        // Preserva ambas as contribuições sem perder dados
        assert!(merged.contains("x^2 + y^2"));
        assert!(merged.contains("x^2 + z^2"));
    }
}
