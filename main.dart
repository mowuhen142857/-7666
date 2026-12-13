import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'db/database_helper.dart';
import 'models/vocab_item.dart';
import 'services/pdf_generator.dart';
import 'services/weight_sampler.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const GaokaoVocabApp());
}

class GaokaoVocabApp extends StatelessWidget {
  const GaokaoVocabApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '高考英语冲刺词库',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF1D4ED8), useMaterial3: true),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<VocabItem> _allVocab = [];
  List<VocabItem> _drawnWords = [];
  final Set<int> _wrongNumbers = {};
  String _filter = 'all';
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    _reloadVocab();
  }

  Future<void> _reloadVocab() async {
    final list = await DatabaseHelper.instance.getAllVocab();
    setState(() => _allVocab = list);
  }

  Future<void> _importJsonFile() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['json']);
    if (result == null || result.files.single.path == null) return;
    final file = File(result.files.single.path!);
    final raw = await file.readAsString();
    final List<dynamic> decoded = jsonDecode(raw);
    final incoming = decoded.map((e) => VocabItem.fromJson(e as Map<String, dynamic>)).toList();
    final res = await DatabaseHelper.instance.importJsonList(incoming);
    await _reloadVocab();
    if (!mounted) return;
    if (res.conflicts.isNotEmpty) {
      await _showConflictsDialog(res.conflicts);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('成功导入 ${res.autoAdded.length} 个新词！')));
    }
  }

  Future<void> _showConflictsDialog(List<CrossFormConflict> conflicts) async {
    for (final c in conflicts) {
      if (!mounted) return;
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Text('词形挂载冲突：${c.incoming.word}'),
          content: Text(
            c.isExactSameWord
                ? '库中已存在同名主词「${c.existingParent.num}. ${c.existingParent.word}」，如何处理？'
                : '「${c.incoming.word}」已挂载在主词「${c.existingParent.num}. ${c.existingParent.word}」的派生/搭配中，如何处理？',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('跳过')),
            TextButton(
              onPressed: () async {
                await DatabaseHelper.instance.insertVocab(c.incoming);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('作为独立主词导入'),
            ),
            FilledButton(
              onPressed: () async {
                await DatabaseHelper.instance.mergeIntoParent(c.existingParent, c.incoming);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('合并进原词条(保状态)'),
            ),
          ],
        ),
      );
    }
    await _reloadVocab();
  }

  Future<void> _exportBackup() async {
    final jsonStr = await DatabaseHelper.instance.exportFullBackupJson();
    final dir = await getTemporaryDirectory();
    final dateStr = DateTime.now().toIso8601String().substring(0, 10);
    final file = File('${dir.path}/gaokao_vocab_backup_$dateStr.json');
    await file.writeAsString(jsonStr);
    await Share.shareXFiles([XFile(file.path)], text: '高考英语冲刺词库进度备份');
  }

  void _drawSheet() {
    if (_allVocab.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('词库为空，请先导入定权后的 JSON 词包')));
      return;
    }
    final picked = WeightSampler.drawAndShuffle(_allVocab, targetCount: 52);
    setState(() {
      _drawnWords = picked;
      _wrongNumbers.clear();
      _tabIndex = 1;
    });
  }

  Future<void> _exportThreeInOnePdf() async {
    if (_drawnWords.isEmpty) return;
    final bytes = await ThreeInOnePdfGenerator.buildPdf(_drawnWords);
    await Printing.sharePdf(bytes: bytes, filename: '三表合一_A4十六格_${_drawnWords.length}词.pdf');
  }

  Future<void> _submitQuizResult() async {
    if (_drawnWords.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (int i = 0; i < _drawnWords.length; i++) {
      final no = i + 1;
      final item = _drawnWords[i];
      if (_wrongNumbers.contains(no)) {
        item.wrongCount += 1;
      } else {
        item.correctCount += 1;
      }
      item.lastSeenAt = now;
      await DatabaseHelper.instance.updateVocab(item);
    }
    final wrongCnt = _wrongNumbers.length;
    setState(() => _wrongNumbers.clear());
    await _reloadVocab();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('自测已结算：标错 $wrongCnt 题已自动拉升实时权重！')));
  }

  Future<void> _editManualWeightDialog(VocabItem item) async {
    final controller = TextEditingController(text: item.manualMult.toStringAsFixed(2));
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('手动调整权重倍率：${item.word}'),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: '手动倍率 (0.2 ~ 5.0，默认 1.0)', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () async {
              final val = double.tryParse(controller.text) ?? 1.0;
              item.manualMult = val.clamp(0.2, 5.0);
              await DatabaseHelper.instance.updateVocab(item);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    await _reloadVocab();
  }

  List<VocabItem> get _filteredVocab {
    return _allVocab.where((w) {
      if (_filter == 'high') return w.calcRealtimeWeight() >= 1.4 || w.baseWeight >= 1.3;
      if (_filter == 'wrong') return w.wrongCount > 0;
      if (_filter == 'stale') return w.daysSinceSeen >= 4.0;
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('高考冲刺词库 · 60天提分版', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(icon: const Icon(Icons.file_upload_outlined), tooltip: '导入JSON词包', onPressed: _importJsonFile),
          IconButton(icon: const Icon(Icons.save_alt_outlined), tooltip: '导出进度备份JSON', onPressed: _exportBackup),
        ],
      ),
      body: _tabIndex == 0 ? _buildVocabTab() : _buildSheetTab(),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _drawSheet,
        icon: const Icon(Icons.shuffle),
        label: const Text('抽签生成16格三表'),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.list_alt), label: '词库与权重'),
          NavigationDestination(icon: Icon(Icons.grid_view), label: '16格三表与导出'),
        ],
      ),
    );
  }

  Widget _buildVocabTab() {
    final list = _filteredVocab;
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              _filterChip('all', '全部 (${_allVocab.length})'),
              const SizedBox(width: 6),
              _filterChip('high', '高权重/重点'),
              const SizedBox(width: 6),
              _filterChip('wrong', '近期错词'),
              const SizedBox(width: 6),
              _filterChip('stale', '久未复习'),
            ],
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? const Center(child: Text('暂无匹配词条，请点击右上角导入定权 JSON 文件'))
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 84, left: 10, right: 10),
                  itemCount: list.length,
                  itemBuilder: (ctx, i) {
                    final item = list[i];
                    final rtWeight = item.calcRealtimeWeight();
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(child: Text('${item.num}. ${item.word}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
                                Chip(label: Text('实时权重 $rtWeight', style: const TextStyle(fontSize: 11)), visualDensity: VisualDensity.compact),
                              ],
                            ),
                            Text(item.posMeaning, style: const TextStyle(fontSize: 13)),
                            if (item.derivations.isNotEmpty) Text('【派生】${item.derivations}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                            if (item.collocations.isNotEmpty) Text('【搭配】${item.collocations}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                            const Divider(height: 12),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '基础:${item.baseWeight} · 对${item.correctCount}/错${item.wrongCount} · ${item.daysSinceSeen.toStringAsFixed(1)}天未见',
                                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                                ),
                                Row(
                                  children: [
                                    TextButton(onPressed: () => _editManualWeightDialog(item), child: Text('倍率×${item.manualMult.toStringAsFixed(1)}')),
                                    IconButton(
                                      icon: const Icon(Icons.check_circle_outline, color: Colors.green, size: 20),
                                      onPressed: () async {
                                        item.correctCount += 1;
                                        item.lastSeenAt = DateTime.now().millisecondsSinceEpoch;
                                        await DatabaseHelper.instance.updateVocab(item);
                                        await _reloadVocab();
                                      },
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.cancel_outlined, color: Colors.red, size: 20),
                                      onPressed: () async {
                                        item.wrongCount += 1;
                                        item.lastSeenAt = DateTime.now().millisecondsSinceEpoch;
                                        await DatabaseHelper.instance.updateVocab(item);
                                        await _reloadVocab();
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _filterChip(String key, String label) {
    return ChoiceChip(label: Text(label), selected: _filter == key, onSelected: (_) => setState(() => _filter = key));
  }

  Widget _buildSheetTab() {
    if (_drawnWords.isEmpty) {
      return const Center(child: Text('点击右下角「抽签生成16格三表」开始本轮默写'));
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _exportThreeInOnePdf,
                  icon: const Icon(Icons.picture_as_pdf),
                  label: Text('导出A4十六格三表PDF (${_drawnWords.length}词)'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _submitQuizResult,
                icon: const Icon(Icons.done_all),
                label: Text('结算自测(错${_wrongNumbers.length})'),
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: Text('点击下方题号可标记“默写出错”（其余默认做对），结算后自动更新实时权重：', style: TextStyle(fontSize: 12, color: Colors.black54)),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 84),
            itemCount: _drawnWords.length,
            itemBuilder: (ctx, idx) {
              final no = idx + 1;
              final item = _drawnWords[idx];
              final isWrong = _wrongNumbers.contains(no);
              return ListTile(
                dense: true,
                tileColor: isWrong ? Colors.red.shade50 : null,
                leading: CircleAvatar(
                  radius: 14,
                  backgroundColor: isWrong ? Colors.red : Colors.blueGrey.shade100,
                  child: Text('$no', style: TextStyle(fontSize: 12, color: isWrong ? Colors.white : Colors.black87, fontWeight: FontWeight.bold)),
                ),
                title: Text('${item.word}   ${item.posMeaning}', style: const TextStyle(fontSize: 13)),
                subtitle: item.collocations.isNotEmpty
                    ? Text(item.collocations, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11))
                    : null,
                trailing: Icon(isWrong ? Icons.close : Icons.check, color: isWrong ? Colors.red : Colors.green, size: 18),
                onTap: () {
                  setState(() {
                    if (isWrong) {
                      _wrongNumbers.remove(no);
                    } else {
                      _wrongNumbers.add(no);
                    }
                  });
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
