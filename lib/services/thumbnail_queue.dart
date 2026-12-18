import 'dart:async';
import 'dart:typed_data';

typedef ThumbnailLoader = Future<Uint8List?> Function();

/// A small LIFO dispatcher for MediaStore thumbnail work. New viewport work
/// is inserted at the front so a fast fling does not wait behind stale rows.
class ThumbnailDecodeQueue {
  ThumbnailDecodeQueue({this.maxConcurrent = 10});

  final int maxConcurrent;
  final List<_ThumbnailTask> _pending = <_ThumbnailTask>[];
  final Map<String, Future<Uint8List?>> _active =
      <String, Future<Uint8List?>>{};
  int _running = 0;

  Future<Uint8List?> enqueue(String key, ThumbnailLoader loader) {
    final existing = _active[key];
    if (existing != null) return existing;
    final completer = Completer<Uint8List?>();
    _active[key] = completer.future;
    _pending.insert(0, _ThumbnailTask(key, loader, completer));
    _pump();
    return completer.future;
  }

  void cancel(String key) {
    final index = _pending.indexWhere((task) => task.key == key);
    if (index < 0) return;
    final task = _pending.removeAt(index);
    _active.remove(key);
    if (!task.completer.isCompleted) task.completer.complete(null);
  }

  void clear() {
    for (final task in _pending) {
      if (!task.completer.isCompleted) task.completer.complete(null);
    }
    _pending.clear();
    _active.clear();
  }

  void _pump() {
    while (_running < maxConcurrent && _pending.isNotEmpty) {
      final task = _pending.removeAt(0);
      _running++;
      unawaited(_run(task));
    }
  }

  Future<void> _run(_ThumbnailTask task) async {
    try {
      final bytes = await task.loader();
      if (!task.completer.isCompleted) task.completer.complete(bytes);
    } catch (_) {
      if (!task.completer.isCompleted) task.completer.complete(null);
    } finally {
      if (identical(_active[task.key], task.completer.future)) {
        _active.remove(task.key);
      }
      _running--;
      _pump();
    }
  }
}

class _ThumbnailTask {
  const _ThumbnailTask(this.key, this.loader, this.completer);

  final String key;
  final ThumbnailLoader loader;
  final Completer<Uint8List?> completer;
}
