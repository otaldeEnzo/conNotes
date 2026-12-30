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

fn lcs_match_indices<'a>(base: &[&'a str], target: &[&'a str]) -> Vec<Option<usize>> {
    let n = base.len();
    let m = target.len();
    let mut dp = vec![vec![0usize; m + 1]; n + 1];

    for i in (0..n).rev() {
        for j in (0..m).rev() {
            dp[i][j] = if base[i] == target[j] {
                dp[i + 1][j + 1] + 1
            } else {
                dp[i + 1][j].max(dp[i][j + 1])
            };
        }
    }

    let mut matches = vec![None; n];
    let (mut i, mut j) = (0, 0);
    while i < n && j < m {
        if base[i] == target[j] {
            matches[i] = Some(j);
            i += 1;
            j += 1;
        } else if dp[i + 1][j] >= dp[i][j + 1] {
            i += 1;
        } else {
            j += 1;
        }
    }
    matches
}

/// Algoritmo determinístico de 3-Way Line Merge baseado em LCS (consciente de deslocamentos).
/// Permite que inserções/edições em linhas diferentes (incluindo inserção no topo) se fundam sem duplicação.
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

    const MAX_LCS_CELLS: u64 = 4_000_000;
    let local_cells = (base_lines.len() as u64).saturating_mul(local_lines.len() as u64);
    let remote_cells = (base_lines.len() as u64).saturating_mul(remote_lines.len() as u64);
    if local_cells > MAX_LCS_CELLS || remote_cells > MAX_LCS_CELLS {
        let mut combined: Vec<&str> = Vec::with_capacity(local_lines.len() + remote_lines.len());
        if local_lines.as_slice() <= remote_lines.as_slice() {
            combined.extend_from_slice(&local_lines);
            for line in &remote_lines {
                if !combined.contains(line) {
                    combined.push(*line);
                }
            }
        } else {
            combined.extend_from_slice(&remote_lines);
            for line in &local_lines {
                if !combined.contains(line) {
                    combined.push(*line);
                }
            }
        }
        return combined.join("\n");
    }

    let local_matches = lcs_match_indices(&base_lines, &local_lines);
    let remote_matches = lcs_match_indices(&base_lines, &remote_lines);

    let mut anchors: Vec<(usize, usize, usize)> = Vec::new();
    for b_idx in 0..base_lines.len() {
        if let (Some(l_idx), Some(r_idx)) = (local_matches[b_idx], remote_matches[b_idx]) {
            anchors.push((b_idx, l_idx, r_idx));
        }
    }

    let mut result: Vec<&str> = Vec::new();
    let (mut prev_b, mut prev_l, mut prev_r) = (0, 0, 0);

    for (b_idx, l_idx, r_idx) in anchors
        .into_iter()
        .chain(std::iter::once((base_lines.len(), local_lines.len(), remote_lines.len())))
    {
        let b_gap = &base_lines[prev_b..b_idx];
        let l_gap = &local_lines[prev_l..l_idx];
        let r_gap = &remote_lines[prev_r..r_idx];

        if l_gap == r_gap {
            result.extend_from_slice(l_gap);
        } else if l_gap == b_gap {
            result.extend_from_slice(r_gap);
        } else if r_gap == b_gap {
            result.extend_from_slice(l_gap);
        } else if l_gap <= r_gap {
            result.extend_from_slice(l_gap);
            result.extend_from_slice(r_gap);
        } else {
            result.extend_from_slice(r_gap);
            result.extend_from_slice(l_gap);
        }

        if b_idx < base_lines.len() {
            result.push(base_lines[b_idx]);
        }

        prev_b = b_idx + 1;
        prev_l = l_idx + 1;
        prev_r = r_idx + 1;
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

    #[test]
    fn test_3_way_text_line_merge_top_insertion_no_duplication() {
        let base = "Linha A\nLinha B\nLinha C";
        let local = "Nova Linha 0\nLinha A\nLinha B\nLinha C";
        let remote = "Linha A\nLinha B\nLinha C (editada)";

        let merged = merge_text_lines(base, local, remote);
        assert_eq!(
            merged,
            "Nova Linha 0\nLinha A\nLinha B\nLinha C (editada)"
        );
    }

    #[test]
    fn test_3_way_text_line_merge_is_commutative() {
        let base = "Intro\nEq: x\nFim";
        let local = "Intro\nEq: x + y\nFim";
        let remote = "Intro\nEq: x + z\nFim";

        let lr = merge_text_lines(base, local, remote);
        let rl = merge_text_lines(base, remote, local);
        assert_eq!(lr, rl);
        assert!(lr.contains("Eq: x + y"));
        assert!(lr.contains("Eq: x + z"));
    }
}
