use serde::{Deserialize, Serialize};
use std::cmp::Ordering;
use std::fmt;

/// Relógio Lógico Híbrido (HLC) de 128 bits determinístico.
///
/// Combina tempo físico (wall clock em milissegundos) com contador lógico monotônico
/// e ID único de nó para desempate determinístico, garantindo que relações causais
/// (causa -> efeito) sejam sempre preservadas em um enxame descentralizado de dispositivos.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct HlcTimestamp {
    /// Milissegundos físicos desde a época UNIX (UTC)
    pub physical_ms: u64,
    /// Contador lógico monotônico para desempate no mesmo milissegundo ou recuo de relógio
    pub logical_counter: u32,
    /// Identificador numérico do nó (ex: primeiros 64 bits do DeviceId) para desempate global
    pub node_id: u64,
}

impl HlcTimestamp {
    pub const fn new(physical_ms: u64, logical_counter: u32, node_id: u64) -> Self {
        Self {
            physical_ms,
            logical_counter,
            node_id,
        }
    }

    /// Cria um carimbo inicial mínimo
    pub const fn zero(node_id: u64) -> Self {
        Self {
            physical_ms: 0,
            logical_counter: 0,
            node_id,
        }
    }

    /// Gera um novo carimbo para um evento local, garantindo monotonicidade estrita
    /// mesmo se o relógio físico do sistema operacional recuar ou se houver múltiplos
    /// eventos no mesmo milissegundo.
    pub fn send(&mut self, current_physical_ms: u64) -> Self {
        if current_physical_ms > self.physical_ms {
            self.physical_ms = current_physical_ms;
            self.logical_counter = 0;
        } else {
            // Relógio físico recuou ou ainda está no mesmo milissegundo
            self.logical_counter = self.logical_counter.saturating_add(1);
        }
        *self
    }

    /// Atualiza o relógio local ao receber um carimbo remoto, garantindo que
    /// o próximo evento local aconteça causalmente após o evento recebido,
    /// com limite de drift futuro (5 min) para evitar envenenamento por relógio desregulado.
    pub fn recv(&mut self, remote: &HlcTimestamp, current_physical_ms: u64) -> Self {
        const MAX_DRIFT_MS: u64 = 5 * 60 * 1000;
        let bounded_remote_phys = remote
            .physical_ms
            .min(current_physical_ms.saturating_add(MAX_DRIFT_MS));

        let max_physical = self
            .physical_ms
            .max(bounded_remote_phys)
            .max(current_physical_ms);

        if max_physical == self.physical_ms && max_physical == bounded_remote_phys {
            self.logical_counter = self.logical_counter.max(remote.logical_counter).saturating_add(1);
        } else if max_physical == self.physical_ms {
            self.logical_counter = self.logical_counter.saturating_add(1);
        } else if max_physical == bounded_remote_phys {
            self.logical_counter = remote.logical_counter.saturating_add(1);
        } else {
            self.logical_counter = 0;
        }

        self.physical_ms = max_physical;
        *self
    }

    /// Retorna uma representação canônica em string formatada para ordenação lexicográfica
    pub fn to_canonical_string(&self) -> String {
        format!(
            "{:016x}:{:08x}:{:016x}",
            self.physical_ms, self.logical_counter, self.node_id
        )
    }
}

impl PartialOrd for HlcTimestamp {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl Ord for HlcTimestamp {
    fn cmp(&self, other: &Self) -> Ordering {
        match self.physical_ms.cmp(&other.physical_ms) {
            Ordering::Equal => match self.logical_counter.cmp(&other.logical_counter) {
                Ordering::Equal => self.node_id.cmp(&other.node_id),
                ord => ord,
            },
            ord => ord,
        }
    }
}

impl fmt::Display for HlcTimestamp {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(
            f,
            "HLC({}ms, c={}, node={})",
            self.physical_ms, self.logical_counter, self.node_id
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_hlc_monotonicity_same_physical_time() {
        let mut clock = HlcTimestamp::zero(1);
        let t1 = clock.send(1000);
        let t2 = clock.send(1000);
        let t3 = clock.send(1000);

        assert_eq!(t1.physical_ms, 1000);
        assert_eq!(t1.logical_counter, 0);

        assert_eq!(t2.physical_ms, 1000);
        assert_eq!(t2.logical_counter, 1);

        assert_eq!(t3.physical_ms, 1000);
        assert_eq!(t3.logical_counter, 2);

        assert!(t1 < t2);
        assert!(t2 < t3);
    }

    #[test]
    fn test_hlc_clock_regression() {
        let mut clock = HlcTimestamp::zero(1);
        let t1 = clock.send(2000);
        // Relógio físico do SO recuou para 1500
        let t2 = clock.send(1500);

        assert_eq!(t2.physical_ms, 2000);
        assert_eq!(t2.logical_counter, 1);
        assert!(t1 < t2);
    }

    #[test]
    fn test_hlc_causal_receive_forward() {
        let mut local = HlcTimestamp::zero(1);
        let mut remote = HlcTimestamp::zero(2);

        let remote_t = remote.send(5000);
        // Local está no tempo físico 3000 e recebe evento do tempo 5000
        let updated = local.recv(&remote_t, 3000);

        assert_eq!(updated.physical_ms, 5000);
        assert_eq!(updated.logical_counter, 1);
        assert!(remote_t < updated);
    }

    #[test]
    fn test_hlc_tie_break_by_node_id() {
        let t1 = HlcTimestamp::new(1000, 0, 10);
        let t2 = HlcTimestamp::new(1000, 0, 20);

        assert!(t1 < t2);
    }

    #[test]
    fn test_canonical_string_ordering() {
        let t1 = HlcTimestamp::new(100, 5, 1);
        let t2 = HlcTimestamp::new(100, 6, 1);
        let t3 = HlcTimestamp::new(200, 0, 1);

        assert!(t1.to_canonical_string() < t2.to_canonical_string());
        assert!(t2.to_canonical_string() < t3.to_canonical_string());
    }

    #[test]
    fn test_hlc_recv_clamps_excessive_future_drift() {
        let mut local = HlcTimestamp::zero(1);
        let future_remote = HlcTimestamp::new(9_999_999_999_999, 5, 2);
        let now_ms = 1_700_000_000_000;

        let updated = local.recv(&future_remote, now_ms);
        assert_eq!(updated.physical_ms, now_ms + 5 * 60 * 1000);
    }
}
