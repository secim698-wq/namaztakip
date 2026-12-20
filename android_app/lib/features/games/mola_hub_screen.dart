import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../data/database_helper.dart';
import '../../features/messaging/pairing_and_outbox_service.dart';
import '../../state/kaza_controller.dart';
import 'game_models.dart';

class MolaHubScreen extends StatefulWidget {
  const MolaHubScreen({super.key, required this.controller});

  final KazaController controller;

  @override
  State<MolaHubScreen> createState() => _MolaHubScreenState();
}

class _MolaHubScreenState extends State<MolaHubScreen> {
  Map<String, int> _highScores = {};

  @override
  void initState() {
    super.initState();
    _loadScores();
  }

  Future<void> _loadScores() async {
    try {
      final scores = await DatabaseHelper.instance.loadAllGameHighScores();
      if (!mounted) return;
      setState(() => _highScores = scores);
    } catch (_) {
      // Ignore if running in widget test without sqflite channel.
    }
  }

  Future<void> _recordScore(String gameId, int score, {int streak = 0}) async {
    final prev = _highScores[gameId] ?? 0;
    if (score > prev) {
      setState(() => _highScores[gameId] = score);
    }
    try {
      await DatabaseHelper.instance.upsertGameHighScore(
        gameId: gameId,
        score: score,
        streak: streak,
      );
    } catch (_) {
      // Non-fatal persistence fallback.
    }
  }

  Future<void> _sendGameInvite(String title, int score) async {
    final c = widget.controller;
    await c.ensureMessagingInitialized();
    final convs = c.contactsDirectory.activeConversations();
    if (convs.isEmpty || c.localMessagingIdentity == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Önce Mesajlar sekmesinden bir kişi ekleyin.')),
      );
      return;
    }
    final conv = convs.first;
    final peer = await c.getOrCreatePeerIdentity(conv);
    await c.messagingSession.enqueueMessage(
      pairId: conv.convId,
      localIdentity: c.localMessagingIdentity!,
      peerBundle: peer.publicBundle,
      type: EncryptedMessageType.gameInvite,
      text: 'Mola Daveti · $title (Skorum: $score). Hadi yarışalım!',
      isOnline: c.messagingOnline,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$title daveti @${conv.peerUsername} sohbetine şifreli gönderildi.'),
      ),
    );
  }

  void _open(Widget screen) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => screen),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final games = <({
      String id,
      String title,
      String subtitle,
      IconData icon,
      VoidCallback onTap,
    })>[
      (
        id: '2048',
        title: '2048',
        subtitle: 'Sayıları birleştir, en yüksek kareye ulaş',
        icon: Icons.grid_4x4,
        onTap: () => _open(
              _Game2048Screen(
                bestScore: _highScores['2048'] ?? 0,
                onScore: (s) => _recordScore('2048', s),
                onInvite: (s) => _sendGameInvite('2048', s),
              ),
            ),
      ),
      (
        id: 'xox',
        title: 'XOX Düellosu (AI)',
        subtitle: 'Akıllı yapay zekâya karşı klasik oyun',
        icon: Icons.close_rounded,
        onTap: () => _open(
              _TicTacToeScreen(
                bestScore: _highScores['xox'] ?? 0,
                onScore: (s) => _recordScore('xox', s),
                onInvite: (s) => _sendGameInvite('XOX Düellosu', s),
              ),
            ),
      ),
      (
        id: 'zikir',
        title: 'Dijital Zikirmatik & Nefes',
        subtitle: '33/99 sayaç, titreşim ve 4-7-8 nefes',
        icon: Icons.spa_outlined,
        onTap: () => _open(
              _ZikirAndBreathScreen(
                onScore: (s) => _recordScore('zikir', s),
              ),
            ),
      ),
      (
        id: 'quiz',
        title: 'Günlük Bilgi Yarışması',
        subtitle: 'Kısa sorular, seri ve puan',
        icon: Icons.quiz_outlined,
        onTap: () => _open(
              _QuizScreen(
                bestScore: _highScores['quiz'] ?? 0,
                onScore: (s, st) => _recordScore('quiz', s, streak: st),
                onInvite: (s) => _sendGameInvite('Bilgi Yarışması', s),
              ),
            ),
      ),
      (
        id: 'math',
        title: 'Hızlı Zihin Egzersizi',
        subtitle: 'Dört işlem ile odaklanma çalışması',
        icon: Icons.calculate_outlined,
        onTap: () => _open(
              _QuickMathScreen(
                bestScore: _highScores['math'] ?? 0,
                onScore: (s) => _recordScore('math', s),
              ),
            ),
      ),
      (
        id: 'word',
        title: 'Kelime Avı',
        subtitle: 'İpucuyla Türkçe kelime tahmin et',
        icon: Icons.spellcheck,
        onTap: () => _open(
              _WordGuessScreen(
                onScore: (s) => _recordScore('word', s),
              ),
            ),
      ),
      (
        id: 'memory',
        title: 'Hafıza Kartları',
        subtitle: 'Geometrik simge eşleştirme',
        icon: Icons.style_outlined,
        onTap: () => _open(
              _MemoryMatchScreen(
                onScore: (s) => _recordScore('memory', s),
              ),
            ),
      ),
      (
        id: 'reflex',
        title: 'Refleks & Stres Balonu',
        subtitle: 'Tepki süresi ölç veya rahatlatıcı dokunuş',
        icon: Icons.bolt_outlined,
        onTap: () => _open(
              _ReflexAndPopScreen(
                onScore: (s) => _recordScore('reflex', s),
              ),
            ),
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Mola & Keyif',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(Icons.offline_bolt_outlined, color: primary, size: 28),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Tamamı çevrimdışı çalışan hafif mola oyunları ve zikir/nefes araçları. Yüksek skorlar cihazda saklanır.',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 1.05,
            ),
            itemCount: games.length,
            itemBuilder: (_, idx) {
              final g = games[idx];
              final best = _highScores[g.id] ?? 0;
              return Card(
                margin: EdgeInsets.zero,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: g.onTap,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Icon(g.icon, color: primary, size: 26),
                            if (best > 0)
                              Text(
                                'Rekor: $best',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: primary,
                                ),
                              ),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              g.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              g.subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurface
                                    .withValues(alpha: 0.65),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Game2048Screen extends StatefulWidget {
  const _Game2048Screen({
    required this.bestScore,
    required this.onScore,
    required this.onInvite,
  });

  final int bestScore;
  final ValueChanged<int> onScore;
  final ValueChanged<int> onInvite;

  @override
  State<_Game2048Screen> createState() => _Game2048ScreenState();
}

class _Game2048ScreenState extends State<_Game2048Screen> {
  final Game2048Engine _engine = Game2048Engine();

  void _step(SwipeDir dir) {
    final moved = _engine.move(dir);
    if (moved) {
      HapticFeedback.selectionClick();
      widget.onScore(_engine.score);
      setState(() {});
    }
  }

  Color _tileColor(int val, ColorScheme scheme) {
    return switch (val) {
      0 => scheme.surfaceContainerHighest.withValues(alpha: 0.55),
      2 => scheme.primary.withValues(alpha: 0.14),
      4 => scheme.primary.withValues(alpha: 0.24),
      8 => const Color(0xFFF59E0B).withValues(alpha: 0.7),
      16 => const Color(0xFFEA580C).withValues(alpha: 0.78),
      32 => const Color(0xFFDC2626).withValues(alpha: 0.8),
      64 => const Color(0xFFB91C1C).withValues(alpha: 0.88),
      _ => scheme.primary,
    };
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final best = max(widget.bestScore, _engine.score);

    return Scaffold(
      appBar: AppBar(
        title: const Text('2048'),
        actions: [
          IconButton(
            tooltip: 'Sohbette paylaş',
            icon: const Icon(Icons.share_outlined),
            onPressed: () => widget.onInvite(_engine.score),
          ),
          IconButton(
            tooltip: 'Yeniden başlat',
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() => _engine.reset()),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                Text(
                  'Skor: ${_engine.score}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                ),
                Text(
                  'Rekor: $best',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: scheme.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            GestureDetector(
              onVerticalDragEnd: (d) {
                final v = d.primaryVelocity ?? 0;
                if (v < -100) _step(SwipeDir.up);
                if (v > 100) _step(SwipeDir.down);
              },
              onHorizontalDragEnd: (d) {
                final v = d.primaryVelocity ?? 0;
                if (v < -100) _step(SwipeDir.left);
                if (v > 100) _step(SwipeDir.right);
              },
              child: AspectRatio(
                aspectRatio: 1,
                child: GridView.builder(
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: 16,
                  itemBuilder: (_, idx) {
                    final val = _engine.board[idx];
                    return Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _tileColor(val, scheme),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        val == 0 ? '' : '$val',
                        style: TextStyle(
                          fontSize: val >= 1000 ? 18 : 22,
                          fontWeight: FontWeight.w900,
                          color: val >= 8 ? Colors.white : scheme.onSurface,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (_engine.gameOver)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  'Hamle kalmadı! Skor: ${_engine.score}',
                  style: TextStyle(
                    color: scheme.error,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton.filledTonal(
                  onPressed: () => _step(SwipeDir.left),
                  icon: const Icon(Icons.arrow_back),
                ),
                const SizedBox(width: 8),
                Column(
                  children: [
                    IconButton.filledTonal(
                      onPressed: () => _step(SwipeDir.up),
                      icon: const Icon(Icons.arrow_upward),
                    ),
                    const SizedBox(height: 6),
                    IconButton.filledTonal(
                      onPressed: () => _step(SwipeDir.down),
                      icon: const Icon(Icons.arrow_downward),
                    ),
                  ],
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  onPressed: () => _step(SwipeDir.right),
                  icon: const Icon(Icons.arrow_forward),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TicTacToeScreen extends StatefulWidget {
  const _TicTacToeScreen({
    required this.bestScore,
    required this.onScore,
    required this.onInvite,
  });

  final int bestScore;
  final ValueChanged<int> onScore;
  final ValueChanged<int> onInvite;

  @override
  State<_TicTacToeScreen> createState() => _TicTacToeScreenState();
}

class _TicTacToeScreenState extends State<_TicTacToeScreen> {
  final TicTacToeEngine _engine = TicTacToeEngine();
  int _points = 0;

  void _tap(int idx) {
    if (_engine.playPlayer(idx)) {
      HapticFeedback.lightImpact();
      if (_engine.winner == 'X') {
        _points += 3;
        widget.onScore(_points);
      } else if (_engine.isDraw) {
        _points += 1;
        widget.onScore(_points);
      }
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = _engine.winner != null
        ? (_engine.winner == 'X' ? 'Kazandınız!' : 'Yapay Zekâ kazandı')
        : (_engine.isDraw ? 'Berabere!' : 'Sıra sizde (X)');

    return Scaffold(
      appBar: AppBar(
        title: const Text('XOX Düellosu (AI)'),
        actions: [
          IconButton(
            tooltip: 'Sohbete davet gönder',
            icon: const Icon(Icons.share_outlined),
            onPressed: () => widget.onInvite(_points),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() => _engine.reset()),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Text(
              '$status · Puan: $_points',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 18),
            AspectRatio(
              aspectRatio: 1,
              child: GridView.builder(
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                itemCount: 9,
                itemBuilder: (_, idx) {
                  final v = _engine.cells[idx];
                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _tap(idx),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: scheme.primary.withValues(alpha: 0.35)),
                      ),
                      child: Text(
                        v,
                        style: TextStyle(
                          fontSize: 42,
                          fontWeight: FontWeight.w900,
                          color: v == 'X' ? scheme.primary : scheme.secondary,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => setState(() => _engine.reset()),
              icon: const Icon(Icons.replay),
              label: const Text('Yeni Oyun'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ZikirAndBreathScreen extends StatefulWidget {
  const _ZikirAndBreathScreen({required this.onScore});

  final ValueChanged<int> onScore;

  @override
  State<_ZikirAndBreathScreen> createState() => _ZikirAndBreathScreenState();
}

class _ZikirAndBreathScreenState extends State<_ZikirAndBreathScreen> {
  int _count = 0;
  int _target = 33;
  bool _breathing = false;
  int _breathPhase = 0;
  int _breathSeconds = 4;
  Timer? _breathTimer;

  static const _phases = [
    (label: 'Nefes Al (4 sn)', seconds: 4),
    (label: 'Tut (7 sn)', seconds: 7),
    (label: 'Yavaşça Ver (8 sn)', seconds: 8),
  ];

  @override
  void dispose() {
    _breathTimer?.cancel();
    super.dispose();
  }

  void _toggleBreathing() {
    if (_breathing) {
      _breathTimer?.cancel();
      setState(() => _breathing = false);
      return;
    }
    setState(() {
      _breathing = true;
      _breathPhase = 0;
      _breathSeconds = _phases[0].seconds;
    });
    _breathTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _breathSeconds -= 1;
        if (_breathSeconds <= 0) {
          _breathPhase = (_breathPhase + 1) % _phases.length;
          _breathSeconds = _phases[_breathPhase].seconds;
          HapticFeedback.selectionClick();
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final progress = (_count % _target) / _target;

    return Scaffold(
      appBar: AppBar(title: const Text('Zikirmatik & Nefes')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              for (final t in const [33, 99, 100])
                ChoiceChip(
                  label: Text('Hedef $t'),
                  selected: _target == t,
                  onSelected: (_) => setState(() => _target = t),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Center(
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () {
                HapticFeedback.lightImpact();
                setState(() => _count += 1);
                if (_count % _target == 0) {
                  HapticFeedback.mediumImpact();
                }
                widget.onScore(_count);
              },
              child: SizedBox(
                width: 190,
                height: 190,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 190,
                      height: 190,
                      child: CircularProgressIndicator(
                        value: progress == 0 && _count > 0 ? 1 : progress,
                        strokeWidth: 10,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$_count',
                          style: TextStyle(
                            fontSize: 48,
                            fontWeight: FontWeight.w900,
                            color: primary,
                          ),
                        ),
                        const Text('Dokun ve say'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: TextButton.icon(
              onPressed: () => setState(() => _count = 0),
              icon: const Icon(Icons.refresh),
              label: const Text('Sayacı Sıfırla'),
            ),
          ),
          const Divider(height: 32),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const Text(
                    '4-7-8 Sakinleştirici Nefes Egzersizi',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _breathing
                        ? '${_phases[_breathPhase].label} · $_breathSeconds sn'
                        : 'Başlat’a basarak ritmi takip edin.',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: primary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: _toggleBreathing,
                    icon: Icon(_breathing ? Icons.stop : Icons.play_arrow),
                    label: Text(_breathing ? 'Durdur' : 'Başlat'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuizScreen extends StatefulWidget {
  const _QuizScreen({
    required this.bestScore,
    required this.onScore,
    required this.onInvite,
  });

  final int bestScore;
  final void Function(int score, int streak) onScore;
  final ValueChanged<int> onInvite;

  @override
  State<_QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends State<_QuizScreen> {
  int _index = 0;
  int _score = 0;
  int _streak = 0;
  String? _feedback;

  void _answer(int optIdx) {
    final q = OfflineQuizBank.questions[_index];
    final correct = optIdx == q.correctIndex;
    setState(() {
      if (correct) {
        _streak += 1;
        _score += 10 + _streak * 2;
        _feedback = 'Doğru! (+${10 + _streak * 2} puan)';
        HapticFeedback.selectionClick();
      } else {
        _streak = 0;
        _feedback = 'Doğru cevap: ${q.options[q.correctIndex]}';
      }
      widget.onScore(_score, _streak);
      _index = (_index + 1) % OfflineQuizBank.questions.length;
    });
  }

  @override
  Widget build(BuildContext context) {
    final q = OfflineQuizBank.questions[_index];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bilgi Yarışması'),
        actions: [
          IconButton(
            tooltip: 'Skoru sohbette paylaş',
            icon: const Icon(Icons.share_outlined),
            onPressed: () => widget.onInvite(_score),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Puan: $_score · Seri: $_streak · Rekor: ${max(widget.bestScore, _score)}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Text(
                  q.question,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
            ),
            const SizedBox(height: 12),
            for (int i = 0; i < q.options.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: FilledButton.tonal(
                  onPressed: () => _answer(i),
                  child: Text(q.options[i]),
                ),
              ),
            if (_feedback != null) ...[
              const SizedBox(height: 8),
              Text(
                _feedback!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _QuickMathScreen extends StatefulWidget {
  const _QuickMathScreen({required this.bestScore, required this.onScore});

  final int bestScore;
  final ValueChanged<int> onScore;

  @override
  State<_QuickMathScreen> createState() => _QuickMathScreenState();
}

class _QuickMathScreenState extends State<_QuickMathScreen> {
  final Random _rng = Random();
  late QuickMathProblem _problem = OfflineQuizBank.generateMath(_rng);
  int _score = 0;
  int _streak = 0;

  void _pick(int value) {
    setState(() {
      if (value == _problem.answer) {
        _streak += 1;
        _score += 5 + _streak;
        widget.onScore(_score);
      } else {
        _streak = 0;
      }
      _problem = OfflineQuizBank.generateMath(_rng);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Hızlı Zihin Egzersizi')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Puan: $_score · Seri: $_streak · Rekor: ${max(widget.bestScore, _score)}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 24),
            Center(
              child: Text(
                _problem.prompt,
                style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w900),
              ),
            ),
            const SizedBox(height: 24),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 2.1,
              children: [
                for (final opt in _problem.options)
                  FilledButton(
                    onPressed: () => _pick(opt),
                    child: Text(
                      '$opt',
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WordGuessScreen extends StatefulWidget {
  const _WordGuessScreen({required this.onScore});

  final ValueChanged<int> onScore;

  @override
  State<_WordGuessScreen> createState() => _WordGuessScreenState();
}

class _WordGuessScreenState extends State<_WordGuessScreen> {
  static const _letters = 'ABCÇDEFGĞHIİJKLMNOÖPRSŞTUÜVYZ';
  int _idx = 0;
  int _wrong = 0;
  int _score = 0;
  final Set<String> _guessed = {};

  void _guess(String ch) {
    if (_guessed.contains(ch)) return;
    final word = OfflineWordBank.entries[_idx].word;
    setState(() {
      _guessed.add(ch);
      if (!word.contains(ch)) {
        _wrong += 1;
      }
      final solved = word.split('').every(_guessed.contains);
      if (solved) {
        _score += 20;
        widget.onScore(_score);
        _nextWord();
      } else if (_wrong >= 6) {
        _nextWord();
      }
    });
  }

  void _nextWord() {
    _idx = (_idx + 1) % OfflineWordBank.entries.length;
    _wrong = 0;
    _guessed.clear();
  }

  @override
  Widget build(BuildContext context) {
    final entry = OfflineWordBank.entries[_idx];
    final masked = entry.word
        .split('')
        .map((c) => _guessed.contains(c) ? c : '_')
        .join(' ');
    return Scaffold(
      appBar: AppBar(title: const Text('Kelime Avı')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(
              'Puan: $_score · Kalan hak: ${6 - _wrong}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            Text('İpucu: ${entry.hint}', textAlign: TextAlign.center),
            const SizedBox(height: 20),
            Text(
              masked,
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: 4),
            ),
            const SizedBox(height: 24),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                for (final ch in _letters.split(''))
                  SizedBox(
                    width: 40,
                    height: 40,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                      onPressed: _guessed.contains(ch) ? null : () => _guess(ch),
                      child: Text(ch, style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MemoryMatchScreen extends StatefulWidget {
  const _MemoryMatchScreen({required this.onScore});

  final ValueChanged<int> onScore;

  @override
  State<_MemoryMatchScreen> createState() => _MemoryMatchScreenState();
}

class _MemoryMatchScreenState extends State<_MemoryMatchScreen> {
  static const List<IconData> _symbols = [
    Icons.star_outline,
    Icons.brightness_2_outlined,
    Icons.wb_sunny_outlined,
    Icons.eco_outlined,
    Icons.favorite_outline,
    Icons.diamond_outlined,
  ];
  late List<IconData> _deck;
  final Set<int> _matched = {};
  final List<int> _flipped = [];
  int _moves = 0;

  @override
  void initState() {
    super.initState();
    _reset();
  }

  void _reset() {
    _deck = [..._symbols, ..._symbols]..shuffle(Random());
    _matched.clear();
    _flipped.clear();
    _moves = 0;
  }

  void _tap(int idx) {
    if (_matched.contains(idx) || _flipped.contains(idx) || _flipped.length == 2) {
      return;
    }
    setState(() {
      _flipped.add(idx);
      if (_flipped.length == 2) {
        _moves += 1;
        final a = _flipped[0];
        final b = _flipped[1];
        if (_deck[a] == _deck[b]) {
          _matched.addAll([a, b]);
          _flipped.clear();
          if (_matched.length == _deck.length) {
            final score = max(10, 120 - _moves * 5);
            widget.onScore(score);
          }
        } else {
          Future<void>.delayed(const Duration(milliseconds: 600), () {
            if (!mounted) return;
            setState(() => _flipped.clear());
          });
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hafıza Kartları'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(_reset),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(
              'Hamle: $_moves · Eşleşen: ${_matched.length ~/ 2}/${_symbols.length}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            GridView.builder(
              shrinkWrap: true,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemCount: _deck.length,
              itemBuilder: (_, idx) {
                final open = _matched.contains(idx) || _flipped.contains(idx);
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _tap(idx),
                  child: Container(
                    decoration: BoxDecoration(
                      color: open ? primary.withValues(alpha: 0.16) : primary,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      open ? _deck[idx] : Icons.question_mark,
                      color: open ? primary : Colors.white,
                      size: 32,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ReflexAndPopScreen extends StatefulWidget {
  const _ReflexAndPopScreen({required this.onScore});

  final ValueChanged<int> onScore;

  @override
  State<_ReflexAndPopScreen> createState() => _ReflexAndPopScreenState();
}

class _ReflexAndPopScreenState extends State<_ReflexAndPopScreen> {
  final Set<int> _popped = {};
  bool _waiting = false;
  bool _ready = false;
  DateTime? _greenAt;
  int? _lastMs;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startReflex() {
    _timer?.cancel();
    setState(() {
      _waiting = true;
      _ready = false;
      _lastMs = null;
    });
    final delayMs = 1200 + Random().nextInt(2500);
    _timer = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted) return;
      setState(() {
        _waiting = false;
        _ready = true;
        _greenAt = DateTime.now();
      });
    });
  }

  void _tapReflex() {
    if (_ready && _greenAt != null) {
      final ms = DateTime.now().difference(_greenAt!).inMilliseconds;
      setState(() {
        _ready = false;
        _lastMs = ms;
      });
      widget.onScore(max(10, 1000 - ms));
    } else if (_waiting) {
      _timer?.cancel();
      setState(() {
        _waiting = false;
        _lastMs = -1;
      });
    } else {
      _startReflex();
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final boxColor = _ready
        ? const Color(0xFF15803D)
        : (_waiting ? const Color(0xFFD97706) : primary);
    final boxLabel = _ready
        ? 'ŞİMDİ DOKUN!'
        : (_waiting
            ? 'Yeşil olunca dokun…'
            : (_lastMs == null
                ? 'Refleks Testini Başlat'
                : (_lastMs == -1 ? 'Erken bastın! Tekrar dene' : '$_lastMs ms! Tekrar dene')));

    return Scaffold(
      appBar: AppBar(title: const Text('Refleks & Stres Balonu')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: _tapReflex,
            child: Container(
              height: 150,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: boxColor,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                boxLabel,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Sakinleştirici Stres Balonları',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              TextButton(
                onPressed: () => setState(() => _popped.clear()),
                child: const Text('Yenile'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 5,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: 20,
            itemBuilder: (_, idx) {
              final popped = _popped.contains(idx);
              return GestureDetector(
                onTap: () {
                  HapticFeedback.lightImpact();
                  setState(() => _popped.add(idx));
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: popped
                        ? primary.withValues(alpha: 0.14)
                        : primary.withValues(alpha: 0.85),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
