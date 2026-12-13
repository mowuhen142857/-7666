import 'dart:math';
import '../models/vocab_item.dart';

class WeightSampler {
  static List<VocabItem> drawAndShuffle(List<VocabItem> allVocab, {int targetCount = 52}) {
    if (allVocab.isEmpty) return [];
    final int actualCount = min(targetCount, allVocab.length);
    final rng = Random();
    final pool = allVocab.map((item) => (item: item, weight: item.calcRealtimeWeight())).toList();
    final List<VocabItem> picked = [];

    for (int i = 0; i < actualCount && pool.isNotEmpty; i++) {
      final double totalWeight = pool.fold(0.0, (sum, e) => sum + e.weight);
      double r = rng.nextDouble() * totalWeight;
      int chosenIndex = 0;
      for (int j = 0; j < pool.length; j++) {
        r -= pool[j].weight;
        if (r <= 0) {
          chosenIndex = j;
          break;
        }
      }
      picked.add(pool[chosenIndex].item);
      pool.removeAt(chosenIndex);
    }

    for (int i = picked.length - 1; i > 0; i--) {
      final j = rng.nextInt(i + 1);
      final temp = picked[i];
      picked[i] = picked[j];
      picked[j] = temp;
    }
    return picked;
  }
}
