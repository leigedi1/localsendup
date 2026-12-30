import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/util/native/mtp.dart';
import 'package:localsend_isolates/util/file_size_helper.dart';
import 'package:path/path.dart' as p;
import 'package:refena_flutter/refena_flutter.dart';

class MtpPage extends StatefulWidget {
  final Future<List<MtpObject>> Function(String device, String parent) listObjects;

  final MtpObject? device;
  const MtpPage({this.device, this.listObjects = mtpList});

  @override
  State<MtpPage> createState() => _MtpPageState();
}

class _MtpPageState extends State<MtpPage> {
  final _path = <MtpObject>[];
  final _selected = <String>{};
  List<MtpObject> _items = [];
  Timer? _scan;
  bool _loading = false;
  String? _error;
  bool _drag = false;
  List<MtpJob> _retry = [];
  MtpBatch? _batch;
  String? _result;
  double? _progress;
  bool get _busy => _batch != null || _loading;
  bool get _canWrite => _path.length >= 2 && _error == null && !_busy;

  @override
  void initState() {
    super.initState();
    if (widget.device != null) _path.add(widget.device!);
    unawaited(_list());
    _scan = Timer.periodic(const Duration(seconds: 4), (_) {
      if (_path.isEmpty && _items.isEmpty && !_busy && ModalRoute.of(context)?.isCurrent == true) unawaited(_list());
    });
  }

  @override
  void dispose() {
    _scan?.cancel();
    _batch?.cancel();
    super.dispose();
  }

  Future<void> _list() async {
    if (_busy) return;
    setState(() {
      _loading = true;
      _selected.clear();
      _error = null;
      _items = [];
    });
    try {
      final items = await widget.listObjects(_path.firstOrNull?.id ?? '', _path.length > 1 ? _path.last.id : '');
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) setState(() => _error = '${t.up.mtpError}\n$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _go(int depth, [MtpObject? next]) {
    if (_busy) return;
    _path.length = depth;
    if (next != null) _path.add(next);
    _result = null;
    _retry = [];
    unawaited(_list());
  }

  Future<void> _send([List<String>? dropped]) async {
    if (!_canWrite) return;
    final selection = context.ref.read(selectedSendingFilesProvider);
    final paths = dropped ?? selection.map((file) => file.path).whereType<String>().toList();
    if (paths.isEmpty) paths.addAll((await openFiles()).map((file) => file.path));
    if (!mounted || paths.isEmpty || !_canWrite) return;
    final folder = _path.last;
    final device = _path.first;
    final used = _items.map((item) => item.name.toLowerCase()).toSet();
    final jobs = <MtpJob>[];
    for (final path in paths) {
      try {
        final size = await File(path).length();
        jobs.add((device: device.id, object: folder.id, path: path, name: uniqueMtpName(p.basename(path), used), upload: true, size: size));
      } on FileSystemException {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${t.up.failed} · ${p.basename(path)}')));
        return;
      }
    }
    if (!mounted || !_canWrite || _path.last != folder) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t.up.check),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${device.name}  /  ${folder.name}', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(t.up.mtpFiles),
              const Divider(height: 28),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: jobs.length,
                  itemBuilder: (_, i) => Text(jobs[i].name, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
              Text(t.sendTab.selection.files(files: jobs.length)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(t.general.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(t.up.toPhone)),
        ],
      ),
    );
    if (ok == true && mounted) await _run(jobs);
  }

  Future<void> _save() async {
    final selected = _items.where((e) => _selected.contains(e.id)).toList();
    final device = _path.first;
    final source = _path.last;
    final folder = await getDirectoryPath();
    if (!mounted || folder == null || _busy || _path.lastOrNull != source) return;
    final reserved = <String>{};
    final jobs = <MtpJob>[];
    try {
      for (final file in selected) {
        final dest = await downloadTarget(folder, file.name, reserved);
        jobs.add((device: device.id, object: file.id, path: dest, name: p.basename(dest), upload: false, size: file.size));
      }
    } on FileSystemException catch (e) {
      if (mounted) setState(() => _result = '${t.up.failed}\n$e');
      return;
    }
    if (mounted && _path.lastOrNull == source) await _run(jobs);
  }

  Future<void> _retryFiles() async {
    if (_busy || _retry.isEmpty) return;
    if (!_retry.first.upload) return _run(_retry);
    // The phone may have kept a partial object despite a failed commit.
    final used = _items.map((item) => item.name.toLowerCase()).toSet();
    await _run([
      for (final job in _retry)
        (device: job.device, object: job.object, path: job.path, name: uniqueMtpName(job.name, used), upload: true, size: job.size),
    ]);
  }

  Future<void> _run(List<MtpJob> jobs) async {
    if (_busy || jobs.isEmpty) return;
    final batch = MtpBatch();
    final watch = Stopwatch()..start();
    final total = jobs.fold<int>(0, (sum, j) => sum + j.size);
    int done = 0;
    String? failure;
    setState(() {
      _batch = batch;
      _retry = [];
      _result = null;
      _progress = null;
    });
    final offsets = <int>[];
    for (final job in jobs) {
      offsets.add(done);
      done += job.size;
    }
    try {
      await batch.copy(jobs, (i, current) {
        if (!mounted || _batch != batch) return;
        final bytes = offsets[i] + current;
        final rate = bytes * 1000 ~/ (watch.elapsedMilliseconds + 1);
        final eta = rate > 0 && total > bytes ? '   ·   ${t.up.remaining} ${(total - bytes) ~/ rate}s' : '';
        setState(() {
          _progress = total == 0 ? null : (bytes / total).clamp(0, 1);
          _result =
              '${i + 1}/${jobs.length}   ${jobs[i].name}\n${bytes.asReadableFileSize} / ${total.asReadableFileSize}   ·   ${rate.asReadableFileSize}/s$eta';
        });
      });
    } catch (e) {
      _retry = jobs.sublist(batch.completed);
      failure = '$e';
    }
    if (!mounted) return;
    setState(() {
      _result = batch.cancelled
          ? t.up.cancelled
          : failure == null
          ? '${t.up.done}  ·  ${done.asReadableFileSize}'
          : '${t.up.failed} · ${_retry.first.name}\n$failure';
      _batch = null;
    });
    await _list();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hasFiles = context.watch(selectedSendingFilesProvider.select((files) => files.any((e) => e.path != null)));
    return PopScope(
      canPop: _batch == null,
      child: Scaffold(
        appBar: AppBar(
          title: Text(t.up.mtp),
          actions: [IconButton(tooltip: t.usb.refresh, onPressed: _busy ? null : _list, icon: const Icon(Icons.refresh))],
        ),
        body: DropTarget(
          enable: _canWrite && ModalRoute.isCurrentOf(context) == true,
          onDragEntered: (_) => setState(() => _drag = true),
          onDragExited: (_) => setState(() => _drag = false),
          onDragDone: (event) async {
            setState(() => _drag = false);
            await _send(event.files.map((f) => f.path).toList());
          },
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_path.isEmpty)
                      Text(t.up.mtpHelp)
                    else
                      Row(
                        children: [
                          IconButton(
                            tooltip: t.up.back,
                            onPressed: _busy ? null : () => _go(_path.length - 1),
                            icon: const Icon(Icons.arrow_upward_rounded),
                          ),
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              reverse: true,
                              child: Row(
                                children: [
                                  for (int i = 0; i < _path.length; i++) ...[
                                    if (i != 0) const Icon(Icons.chevron_right, size: 16),
                                    TextButton(onPressed: _busy ? null : () => _go(i + 1), child: Text(_path[i].name)),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 12),
                    if (_loading) const LinearProgressIndicator(),
                    Expanded(
                      child: Material(
                        color: _drag ? colors.primaryContainer : colors.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(18),
                        clipBehavior: Clip.antiAlias,
                        child: _items.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(_loading ? '' : _error ?? (_path.length < 2 ? t.up.mtpError : t.up.empty), textAlign: TextAlign.center),
                                ),
                              )
                            : ListView.builder(
                                itemCount: _items.length,
                                itemBuilder: (_, i) {
                                  final item = _items[i];
                                  void toggle() {
                                    setState(() {
                                      if (!_selected.add(item.id)) _selected.remove(item.id);
                                    });
                                  }

                                  return ListTile(
                                    enabled: !_busy,
                                    leading: Icon(switch (item.kind) {
                                      3 => Icons.phone_android_rounded,
                                      2 => Icons.storage_rounded,
                                      1 => Icons.folder_rounded,
                                      _ => Icons.insert_drive_file_outlined,
                                    }, color: item.kind > 0 ? colors.primary : colors.onSurfaceVariant),
                                    title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                    subtitle: item.kind == 0
                                        ? Text(item.size.asReadableFileSize)
                                        : item.kind == 3
                                        ? Text(item.size == 0 ? t.usb.unknown : 'USB ${item.size >= 5000 ? '≥' : ''}${item.size} Mb/s')
                                        : null,
                                    trailing: item.kind == 0
                                        ? Checkbox(value: _selected.contains(item.id), onChanged: _busy ? null : (_) => toggle())
                                        : const Icon(Icons.chevron_right),
                                    onTap: item.kind == 0 ? toggle : () => _go(_path.length, item),
                                  );
                                },
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_result != null) Text(_result!, maxLines: 3, overflow: TextOverflow.ellipsis),
                    if (_batch != null) ...[
                      LinearProgressIndicator(value: _progress),
                      TextButton(onPressed: _batch!.cancel, child: Text(t.general.cancel)),
                    ] else
                      Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          if (_retry.isNotEmpty && _error == null) TextButton(onPressed: _busy ? null : _retryFiles, child: Text(t.up.retry)),
                          if (_selected.isNotEmpty)
                            FilledButton.icon(
                              onPressed: _busy ? null : _save,
                              icon: const Icon(Icons.download_rounded),
                              label: Text('${t.up.fromPhone} (${_selected.length})'),
                            ),
                          if (_path.length >= 2)
                            FilledButton.tonalIcon(
                              onPressed: _canWrite ? () => _send() : null,
                              icon: const Icon(Icons.upload_rounded),
                              label: Text(hasFiles ? t.up.toPhone : t.up.mtpPick),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
