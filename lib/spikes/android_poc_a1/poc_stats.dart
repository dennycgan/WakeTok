class PocVisitStats {
  int attempts = 0;
  int successes = 0;
  int errors = 0;
  int cancels = 0;
  int cancelsWaitedAtLeast500Ms = 0;
  final List<int> successFirstFrameMs = <int>[];

  int openAttempts = 0;

  int get inFlight => openAttempts;

  bool get equationHolds =>
      attempts == successes + errors + cancels + openAttempts;

  void recordAttempt() {
    attempts += 1;
    openAttempts += 1;
  }

  void recordSuccess(int firstFrameMs) {
    successes += 1;
    openAttempts -= 1;
    successFirstFrameMs.add(firstFrameMs);
  }

  void recordError() {
    errors += 1;
    openAttempts -= 1;
  }

  void recordCancel(int waitedMs) {
    cancels += 1;
    openAttempts -= 1;
    if (waitedMs >= 500) {
      cancelsWaitedAtLeast500Ms += 1;
    }
  }

  int? percentile(double p) {
    if (successFirstFrameMs.isEmpty) {
      return null;
    }
    final List<int> sorted = List<int>.from(successFirstFrameMs)..sort();
    final int rank = (p * sorted.length).ceil().clamp(1, sorted.length);
    return sorted[rank - 1];
  }

  int? get p50 => percentile(0.50);
  int? get p90 => percentile(0.90);
  int? get maxMs =>
      successFirstFrameMs.isEmpty
          ? null
          : successFirstFrameMs.reduce((int a, int b) => a > b ? a : b);
}

class PocStorageStats {
  final PocVisitStats first = PocVisitStats();
  final PocVisitStats repeat = PocVisitStats();

  PocVisitStats visit({required bool isFirst}) => isFirst ? first : repeat;
}

class PocStatsBook {
  final PocStorageStats internal = PocStorageStats();
  final PocStorageStats sd = PocStorageStats();

  PocStorageStats forStorage(String storage) =>
      storage == 'sd' ? sd : internal;
}
