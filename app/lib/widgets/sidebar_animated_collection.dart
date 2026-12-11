import 'package:flutter/material.dart';

/// Renderiza uma lista de itens da sidebar com animação fluida de entrada
/// (crescimento) e saída (encolhimento) ao adicionar, remover ou filtrar itens.
class SidebarAnimatedCollection<T> extends StatefulWidget {
  final List<T> items;
  final String Function(T item) keyExtractor;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final Duration insertDuration;
  final Duration removeDuration;

  const SidebarAnimatedCollection({
    super.key,
    required this.items,
    required this.keyExtractor,
    required this.itemBuilder,
    this.insertDuration = const Duration(milliseconds: 240),
    this.removeDuration = const Duration(milliseconds: 200),
  });

  @override
  State<SidebarAnimatedCollection<T>> createState() => _SidebarAnimatedCollectionState<T>();
}

class _AnimatedEntry<T> {
  final String key;
  T item;
  final AnimationController controller;
  final Animation<double> sizeFactor;
  final Animation<double> opacity;
  bool isRemoving = false;

  _AnimatedEntry({
    required this.key,
    required this.item,
    required this.controller,
  })  : sizeFactor = CurvedAnimation(
          parent: controller,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ),
        opacity = CurvedAnimation(
          parent: controller,
          curve: Curves.easeOut,
          reverseCurve: Curves.easeIn,
        );
}

class _SidebarAnimatedCollectionState<T> extends State<SidebarAnimatedCollection<T>>
    with TickerProviderStateMixin {
  final List<_AnimatedEntry<T>> _entries = [];

  @override
  void initState() {
    super.initState();
    for (final item in widget.items) {
      final controller = AnimationController(
        vsync: this,
        duration: widget.insertDuration,
        reverseDuration: widget.removeDuration,
        value: 1.0,
      );
      _entries.add(
        _AnimatedEntry<T>(
          key: widget.keyExtractor(item),
          item: item,
          controller: controller,
        ),
      );
    }
  }

  @override
  void didUpdateWidget(SidebarAnimatedCollection<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncEntries();
  }

  void _syncEntries() {
    final nextKeys = <String>{};
    final nextByKey = <String, T>{};
    for (final item in widget.items) {
      final key = widget.keyExtractor(item);
      nextKeys.add(key);
      nextByKey[key] = item;
    }

    // 1. Marcar removidos para animar saída e atualizar itens existentes.
    final existingByKey = <String, _AnimatedEntry<T>>{};
    for (final entry in _entries) {
      existingByKey[entry.key] = entry;
      final updated = nextByKey[entry.key];
      if (updated != null) {
        entry.item = updated;
        if (entry.isRemoving) {
          entry.isRemoving = false;
          entry.controller.forward();
        }
      } else if (!entry.isRemoving) {
        entry.isRemoving = true;
        entry.controller.reverse().then((_) {
          if (!mounted) return;
          if (!entry.isRemoving) return;
          setState(() {
            _entries.remove(entry);
            entry.controller.dispose();
          });
        });
      }
    }

    // 2. Reordenar itens ativos conforme `widget.items`, preservando itens saindo na posição aproximada.
    final removingEntries = _entries.where((e) => e.isRemoving).toList();
    final List<_AnimatedEntry<T>> reordered = [];

    for (final item in widget.items) {
      final key = widget.keyExtractor(item);
      final existing = existingByKey[key];
      if (existing != null) {
        reordered.add(existing);
      } else {
        final controller = AnimationController(
          vsync: this,
          duration: widget.insertDuration,
          reverseDuration: widget.removeDuration,
          value: 0.0,
        );
        final created = _AnimatedEntry<T>(
          key: key,
          item: item,
          controller: controller,
        );
        reordered.add(created);
        controller.forward();
      }
    }

    // Inserir itens em remoção no fim ou na posição anterior relativa.
    for (final rem in removingEntries) {
      final oldIdx = _entries.indexOf(rem).clamp(0, reordered.length);
      reordered.insert(oldIdx, rem);
    }

    _entries
      ..clear()
      ..addAll(reordered);
  }

  @override
  void dispose() {
    for (final entry in _entries) {
      entry.controller.dispose();
    }
    _entries.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in _entries)
          KeyedSubtree(
            key: ValueKey('sidebar_anim_${entry.key}'),
            child: AnimatedBuilder(
              animation: entry.controller,
              child: widget.itemBuilder(context, entry.item),
              builder: (context, child) {
                if (entry.controller.value >= 0.999 && !entry.isRemoving) {
                  return child!;
                }
                return SizeTransition(
                  sizeFactor: entry.sizeFactor,
                  axisAlignment: -1.0,
                  child: FadeTransition(
                    opacity: entry.opacity,
                    child: IgnorePointer(
                      ignoring: entry.isRemoving,
                      child: child,
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
