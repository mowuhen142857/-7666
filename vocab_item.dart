import 'dart:math';

class VocabItem {
  int? id;
  final String num;
  final String word;
  final String posMeaning;
  final String irregular;
  final String derivations;
  final String collocations;
  final double baseWeight;
  final double difficulty;
  final String tierNote;
  final String importBatch;
  int correctCount;
  int wrongCount;
  int? lastSeenAt;
  double manualMult;

  VocabItem({
    this.id,
    required this.num,
    required this.word,
    required this.posMeaning,
    this.irregular = '',
    this.derivations = '',
    this.collocations = '',
    required this.baseWeight,
    this.difficulty = 1.15,
    this.tierNote = '',
    this.importBatch = 'default',
    this.correctCount = 0,
    this.wrongCount = 0,
    this.lastSeenAt,
    this.manualMult = 1.0,
  });

  factory VocabItem.fromJson(Map<String, dynamic> json) {
    return VocabItem(
      id: json['id'] as int?,
      num: (json['num'] ?? '').toString(),
      word: (json['word'] ?? '').toString().trim(),
      posMeaning: (json['pos_meaning'] ?? json['posMeaning'] ?? '').toString(),
      irregular: (json['irregular'] ?? '').toString(),
      derivations: (json['derivations'] ?? '').toString(),
      collocations: (json['collocations'] ?? '').toString(),
      baseWeight: ((json['base_weight'] ?? json['baseWeight'] ?? 1.0) as num).toDouble(),
      difficulty: ((json['difficulty'] ?? 1.15) as num).toDouble(),
      tierNote: (json['tier_note'] ?? json['tierNote'] ?? '').toString(),
      importBatch: (json['import_batch'] ?? json['importBatch'] ?? 'default').toString(),
      correctCount: (json['correct_count'] ?? json['correctCount'] ?? 0) as int,
      wrongCount: (json['wrong_count'] ?? json['wrongCount'] ?? 0) as int,
      lastSeenAt: (json['last_seen_at'] ?? json['lastSeenAt']) as int?,
      manualMult: ((json['manual_mult'] ?? json['manualMult'] ?? 1.0) as num).toDouble(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'num': num,
      'word': word,
      'pos_meaning': posMeaning,
      'irregular': irregular,
      'derivations': derivations,
      'collocations': collocations,
      'base_weight': baseWeight,
      'difficulty': difficulty,
      'tier_note': tierNote,
      'import_batch': importBatch,
      'correct_count': correctCount,
      'wrong_count': wrongCount,
      'last_seen_at': lastSeenAt,
      'manual_mult': manualMult,
    };
  }

  double get daysSinceSeen {
    if (lastSeenAt == null) return 7.0;
    final diffMs = DateTime.now().millisecondsSinceEpoch - lastSeenAt!;
    return max(0.0, diffMs / 86400000.0);
  }

  double calcRealtimeWeight() {
    final double correctDecay = max(0.28, pow(0.84, correctCount).toDouble());
    final double wrongBoost = min(2.6, 1.0 + wrongCount * 0.38);
    final double forgetSensitivity = (baseWeight * difficulty) / (1.0 + correctCount * 0.55);
    final double forgetBoost = min(2.4, 1.0 + 0.14 * log(1.0 + daysSinceSeen) * forgetSensitivity);
    final double raw = baseWeight * sqrt(difficulty) * correctDecay * wrongBoost * forgetBoost * manualMult;
    return double.parse(min(15.0, max(0.18, raw)).toStringAsFixed(3));
  }
}

class CrossFormConflict {
  final VocabItem incoming;
  final VocabItem existingParent;
  final bool isExactSameWord;
  CrossFormConflict({required this.incoming, required this.existingParent, required this.isExactSameWord});
}
