import 'package:atba/l10n.dart';
import 'package:atba/models/library_items/downloadable_item.dart';
import 'package:atba/models/library_items/torrent.dart';
import 'package:atba/models/library_items/usenet.dart';
import 'package:atba/models/library_items/webdownload.dart';
import 'package:atba/models/torbox_api_response.dart';
import 'package:atba/models/widgets/downloads_prompt.dart';
import 'package:atba/screens/jobs_status_page.dart';
import 'package:atba/services/torbox_service.dart';
import 'package:atba/services/video_playback_service.dart';
import 'package:atba/theme/app_theme.dart';
import 'package:atba/utils.dart';
import 'package:atba/widgets/motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsx_plus/iconsx_plus.dart';
import 'package:provider/provider.dart';

/// Natural ("human") comparison: `ep 2` sorts before `ep 10`.
int naturalCompare(String a, String b) {
  final re = RegExp(r'(\d+)|(\D+)');
  final pa = re.allMatches(a.toLowerCase()).map((m) => m[0]!).toList();
  final pb = re.allMatches(b.toLowerCase()).map((m) => m[0]!).toList();
  for (var i = 0; i < pa.length && i < pb.length; i++) {
    final x = pa[i], y = pb[i];
    final nx = int.tryParse(x), ny = int.tryParse(y);
    final c = (nx != null && ny != null)
        ? (nx != ny ? nx.compareTo(ny) : x.length.compareTo(y.length))
        : x.compareTo(y);
    if (c != 0) return c;
  }
  return pa.length.compareTo(pb.length);
}

class DownloadableItemDetailScreen extends StatefulWidget {
  final DownloadableItem item;
  const DownloadableItemDetailScreen({super.key, required this.item});

  @override
  State<DownloadableItemDetailScreen> createState() =>
      _DownloadableItemDetailScreenState();
}

class _DownloadableItemDetailScreenState
    extends State<DownloadableItemDetailScreen> {
  late final List<DownloadableFile> _files;
  final Set<int> _selected = {};
  bool _selecting = false;
  bool _copying = false;
  int _copyDone = 0;
  int _copyTotal = 0;

  DownloadableItem get item => widget.item;

  @override
  void initState() {
    super.initState();
    _files = [...item.files]..sort((a, b) => naturalCompare(a.name, b.name));
  }

  IntegrationFileType? get _integrationType {
    if (item is Torrent) return IntegrationFileType.torrent;
    if (item is Usenet) return IntegrationFileType.usenet;
    if (item is WebDownload) return IntegrationFileType.webdownload;
    return null;
  }

  String _baseName(String name) {
    final i = name.lastIndexOf('/');
    return i >= 0 ? name.substring(i + 1) : name;
  }

  Future<TorboxAPIResponse> _getDownloadUrl(
    TorboxAPI api,
    DownloadableFile file,
  ) {
    if (item is Torrent) {
      return api.getTorrentDownloadUrl(item.id, fileId: file.id);
    } else if (item is WebDownload) {
      return api.getWebDownloadUrl(item.id, fileId: file.id);
    } else if (item is Usenet) {
      return api.getUsenetDownloadUrl(item.id, fileId: file.id);
    }
    throw UnsupportedError('Tipo de elemento desconocido');
  }

  void _toggleSelecting() {
    HapticFeedback.selectionClick();
    setState(() {
      _selecting = !_selecting;
      _selected.clear();
    });
  }

  void _toggleFile(DownloadableFile f) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selected.remove(f.id)) _selected.add(f.id);
    });
  }

  /// Fetches the links of [files] (kept in list order, a few at a time) and
  /// copies them to the clipboard, one per line.
  Future<void> _copyLinks(List<DownloadableFile> files) async {
    if (files.isEmpty || _copying) return;
    final api = Provider.of<TorboxAPI>(context, listen: false);
    HapticFeedback.mediumImpact();
    setState(() {
      _copying = true;
      _copyDone = 0;
      _copyTotal = files.length;
    });
    final links = List<String?>.filled(files.length, null);
    var next = 0;
    Future<void> worker() async {
      while (next < files.length) {
        final i = next++;
        try {
          final r = await _getDownloadUrl(api, files[i]);
          if (r.success && r.data is String) links[i] = r.data as String;
        } catch (_) {}
        if (mounted) setState(() => _copyDone++);
      }
    }

    await Future.wait(List.generate(4, (_) => worker()));
    if (!mounted) return;
    final ok = links.whereType<String>().toList();
    if (ok.isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: ok.join('\n')));
    }
    if (!mounted) return;
    setState(() {
      _copying = false;
      _selecting = false;
      _selected.clear();
    });
    final failed = files.length - ok.length;
    showToast(
      context,
      ok.isEmpty
          ? 'No se pudo obtener ningún enlace'
          : failed == 0
          ? '${ok.length} enlace(s) copiados en orden'
          : '${ok.length} copiados, $failed fallaron',
      type: ok.isEmpty
          ? ToastType.error
          : failed == 0
          ? ToastType.success
          : ToastType.info,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final api = Provider.of<TorboxAPI>(context, listen: false);
    final hasDrive =
        api.googleToken != null &&
        api.googleToken!.isNotEmpty &&
        _integrationType != null;
    final allSelected = _files.isNotEmpty && _selected.length == _files.length;

    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) _toggleSelecting();
      },
      child: Scaffold(
        appBar: AppBar(
          title: AnimatedSwitcher(
            duration: AppMotion.fast,
            child: Text(
              _selecting ? '${_selected.length} seleccionados' : 'Detalles',
              key: ValueKey(_selecting ? _selected.length : -1),
            ),
          ),
          leading: _selecting
              ? IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: _toggleSelecting,
                )
              : null,
          actions: [
            if (_files.isNotEmpty && _selecting)
              IconButton(
                tooltip: allSelected ? 'Quitar selección' : 'Seleccionar todo',
                icon: Icon(
                  allSelected
                      ? Icons.deselect_rounded
                      : Icons.select_all_rounded,
                ),
                onPressed: () => setState(() {
                  if (allSelected) {
                    _selected.clear();
                  } else {
                    _selected.addAll(_files.map((f) => f.id));
                  }
                }),
              )
            else if (_files.length > 1)
              IconButton(
                tooltip: 'Seleccionar archivos',
                icon: const Icon(Icons.checklist_rounded),
                onPressed: _toggleSelecting,
              ),
          ],
        ),
        bottomNavigationBar: _files.length < 2 && !_selecting
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: _copying || (_selecting && _selected.isEmpty)
                        ? null
                        : () => _copyLinks(
                            _selecting
                                ? _files
                                      .where((f) => _selected.contains(f.id))
                                      .toList()
                                : _files,
                          ),
                    icon: _copying
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.copy_all_rounded),
                    label: Text(
                      _copying
                          ? 'Obteniendo enlaces $_copyDone/$_copyTotal…'
                          : _selecting
                          ? 'Copiar ${_selected.length} enlace(s)'
                          : 'Copiar todos los enlaces (${_files.length})',
                    ),
                  ),
                ),
              ),
        body: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: SelectableText(
                  item.name,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(child: _buildInfoCard(context, api, hasDrive)),
            SliverToBoxAdapter(
              child: SectionHeader(
                title: 'Archivos (${_files.length})',
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
              ),
            ),
            if (_files.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('No hay archivos.'),
                ),
              )
            else
              SliverList.builder(
                itemCount: _files.length,
                itemBuilder: (context, i) {
                  final f = _files[i];
                  final sel = _selected.contains(f.id);
                  return SurfaceCard(
                    margin: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 3,
                    ),
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    highlighted: sel,
                    onTap: _selecting ? () => _toggleFile(f) : null,
                    onLongPress: _selecting
                        ? null
                        : () {
                            setState(() => _selecting = true);
                            _toggleFile(f);
                          },
                    child: Row(
                      children: [
                        AnimatedSwitcher(
                          duration: AppMotion.fast,
                          child: _selecting
                              ? Icon(
                                  sel
                                      ? Icons.check_circle_rounded
                                      : Icons.circle_outlined,
                                  key: ValueKey(sel),
                                  color: sel
                                      ? scheme.primary
                                      : scheme.onSurfaceVariant,
                                )
                              : Icon(
                                  Icons.movie_outlined,
                                  key: const ValueKey('file'),
                                  color: scheme.onSurfaceVariant,
                                ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _baseName(f.name),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                getReadableSize(f.size),
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        if (!_selecting) ..._fileActions(context, api, f),
                      ],
                    ),
                  );
                },
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoCard(BuildContext context, TorboxAPI api, bool hasDrive) {
    final theme = Theme.of(context);
    Widget row(IconData icon, Widget child) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(child: child),
        ],
      ),
    );

    return SurfaceCard(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (item is Torrent)
            row(
              Icons.link_rounded,
              FutureBuilder(
                future: (item as Torrent).exportAsMagnet(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Text('Cargando magnet…');
                  }
                  final magnet = snapshot.data?.data as String?;
                  if (snapshot.hasError || magnet == null) {
                    return Text(
                      'Error al cargar el magnet: ${snapshot.data?.detailOrUnknown}',
                    );
                  }
                  return GestureDetector(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: magnet));
                      showToast(
                        context,
                        'Magnet copiado',
                        type: ToastType.success,
                      );
                    },
                    child: Text(
                      magnet,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  );
                },
              ),
            ),
          row(
            Icons.storage_rounded,
            Text('Tamaño: ${getReadableSize(item.size)}'),
          ),
          row(
            Icons.info_outline_rounded,
            Text(
              'Estado: ${tr(item.downloadState)}${item.progress < 1 ? " (${(item.progress * 100).toStringAsFixed(1)}%)" : ""}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (item.progress < 1) ...[
            if (item is Torrent)
              row(
                Icons.group_rounded,
                Text(
                  'Seeds: ${(item as Torrent).seeds} · Peers: ${(item as Torrent).peers}',
                ),
              ),
            const SizedBox(height: 6),
            AnimatedProgressBar(value: item.progress),
            const SizedBox(height: 6),
            Text(
              'Tiempo restante: ${readableTime(item.eta)}',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (hasDrive) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(FontAwesome.google_drive_brand, size: 18),
              label: const Text('Enviar a Google Drive'),
              onPressed: () => _queueDrive(context, api, null),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _fileActions(
    BuildContext context,
    TorboxAPI api,
    DownloadableFile file,
  ) {
    final hasDrive =
        api.googleToken != null &&
        api.googleToken!.isNotEmpty &&
        _integrationType != null;
    return [
      IconButton(
        tooltip: 'Ver',
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.play_arrow_rounded),
        onPressed: () async {
          showToast(context, 'Obteniendo enlace de streaming…');
          final r = await _getDownloadUrl(api, file);
          if (!context.mounted) return;
          if (r.success && r.data != null) {
            VideoPlaybackService.playURL(context, r.data as String);
          } else {
            showToast(
              context,
              'No se pudo obtener el stream: ${r.detailOrUnknown}',
              type: ToastType.error,
            );
          }
        },
      ),
      IconButton(
        tooltip: 'Copiar enlace',
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.copy_rounded, size: 20),
        onPressed: () async {
          final r = await _getDownloadUrl(api, file);
          if (!context.mounted) return;
          if (r.success && r.data != null) {
            await Clipboard.setData(ClipboardData(text: r.data as String));
            if (context.mounted) {
              showToast(context, 'Enlace copiado', type: ToastType.success);
            }
          } else {
            showToast(
              context,
              'No se pudo copiar el enlace: ${r.detailOrUnknown}',
              type: ToastType.error,
            );
          }
        },
      ),
      PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert_rounded, size: 20),
        onSelected: (v) async {
          if (v == 'download') {
            final granted = await showPermissionDialog(context);
            if (!context.mounted) return;
            if (!granted) {
              showToast(
                context,
                'Se necesita permiso de almacenamiento para descargar.',
                type: ToastType.error,
              );
              return;
            }
            final result = await item.downloadFile(file);
            if (!context.mounted) return;
            showToast(
              context,
              result.data != null
                  ? 'Descarga iniciada'
                  : 'No se pudo iniciar la descarga',
              type: result.data != null ? ToastType.success : ToastType.error,
            );
          } else if (v == 'drive') {
            _queueDrive(context, api, file.id);
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: 'download',
            child: ListTile(
              leading: Icon(Icons.download_rounded),
              title: Text('Descargar'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
          if (hasDrive)
            const PopupMenuItem(
              value: 'drive',
              child: ListTile(
                leading: Icon(FontAwesome.google_drive_brand),
                title: Text('Google Drive'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
        ],
      ),
    ];
  }

  Future<void> _queueDrive(
    BuildContext context,
    TorboxAPI api,
    int? fileId,
  ) async {
    final r = await api.queueIntegration(
      QueueableIntegration.google,
      item.id,
      fileId: fileId,
      zip: fileId == null,
      type: _integrationType!,
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          r.success
              ? 'Enviado a la cola de Google Drive'
              : 'No se pudo encolar: ${r.detailOrUnknown}',
        ),
        action: r.success
            ? SnackBarAction(
                label: 'Ver',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => JobsStatusPage()),
                ),
              )
            : null,
      ),
    );
  }
}
