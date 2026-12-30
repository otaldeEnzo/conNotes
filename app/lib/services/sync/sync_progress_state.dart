/// Estado imutável de progresso e diagnóstico da sincronização multi-dispositivo.
class SyncProgressState {
  final bool isSyncing;
  final int sentNotes;
  final int totalNotes;
  final int sentNotebooks;
  final int totalNotebooks;
  final int pendingOutboxCount;
  final String? lastError;

  const SyncProgressState({
    this.isSyncing = false,
    this.sentNotes = 0,
    this.totalNotes = 0,
    this.sentNotebooks = 0,
    this.totalNotebooks = 0,
    this.pendingOutboxCount = 0,
    this.lastError,
  });

  double get fraction {
    final total = totalNotes + totalNotebooks;
    if (total <= 0) return isSyncing ? 0.0 : 1.0;
    final done = sentNotes + sentNotebooks;
    return (done / total).clamp(0.0, 1.0);
  }

  String get summaryLabel {
    if (isSyncing) {
      if (totalNotes == 0 && totalNotebooks == 0) {
        return 'Sincronizando...';
      }
      return 'Sincronizando $sentNotes/$totalNotes notas • $sentNotebooks/$totalNotebooks cadernos';
    }
    if (lastError != null && lastError!.isNotEmpty) {
      return lastError!;
    }
    if (pendingOutboxCount > 0) {
      return '$pendingOutboxCount operação(ões) aguardando rede';
    }
    return 'Sincronizado';
  }

  SyncProgressState copyWith({
    bool? isSyncing,
    int? sentNotes,
    int? totalNotes,
    int? sentNotebooks,
    int? totalNotebooks,
    int? pendingOutboxCount,
    String? lastError,
    bool clearError = false,
  }) {
    return SyncProgressState(
      isSyncing: isSyncing ?? this.isSyncing,
      sentNotes: sentNotes ?? this.sentNotes,
      totalNotes: totalNotes ?? this.totalNotes,
      sentNotebooks: sentNotebooks ?? this.sentNotebooks,
      totalNotebooks: totalNotebooks ?? this.totalNotebooks,
      pendingOutboxCount: pendingOutboxCount ?? this.pendingOutboxCount,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}
