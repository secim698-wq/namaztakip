import 'dart:math';

enum SwipeDir { left, right, up, down }

/// Lightweight, pure-Dart 2048 game engine (zero allocations per frame).
class Game2048Engine {
  Game2048Engine({Random? random}) : _rng = random ?? Random() {
    reset();
  }

  final Random _rng;
  List<int> board = List<int>.filled(16, 0);
  int score = 0;
  bool gameOver = false;

  void reset() {
    board = List<int>.filled(16, 0);
    score = 0;
    gameOver = false;
    _spawn();
    _spawn();
  }

  int get maxTile => board.fold<int>(0, (m, v) => v > m ? v : m);

  bool move(SwipeDir dir) {
    if (gameOver) return false;
    final previous = List<int>.from(board);
    for (int i = 0; i < 4; i++) {
      final line = _readLine(dir, i);
      final merged = _collapseLine(line);
      _writeLine(dir, i, merged);
    }
    var changed = false;
    for (int i = 0; i < 16; i++) {
      if (board[i] != previous[i]) {
        changed = true;
        break;
      }
    }
    if (changed) {
      _spawn();
      gameOver = !_hasMoves();
    }
    return changed;
  }

  List<int> _readLine(SwipeDir dir, int index) {
    return List<int>.generate(4, (j) {
      return switch (dir) {
        SwipeDir.left => board[index * 4 + j],
        SwipeDir.right => board[index * 4 + (3 - j)],
        SwipeDir.up => board[j * 4 + index],
        SwipeDir.down => board[(3 - j) * 4 + index],
      };
    });
  }

  void _writeLine(SwipeDir dir, int index, List<int> vals) {
    for (int j = 0; j < 4; j++) {
      final target = switch (dir) {
        SwipeDir.left => index * 4 + j,
        SwipeDir.right => index * 4 + (3 - j),
        SwipeDir.up => j * 4 + index,
        SwipeDir.down => (3 - j) * 4 + index,
      };
      board[target] = vals[j];
    }
  }

  List<int> _collapseLine(List<int> line) {
    final compact = line.where((v) => v != 0).toList();
    final out = <int>[];
    for (int i = 0; i < compact.length; i++) {
      if (i + 1 < compact.length && compact[i] == compact[i + 1]) {
        final merged = compact[i] * 2;
        score += merged;
        out.add(merged);
        i++;
      } else {
        out.add(compact[i]);
      }
    }
    while (out.length < 4) {
      out.add(0);
    }
    return out;
  }

  void _spawn() {
    final empties = <int>[];
    for (int i = 0; i < 16; i++) {
      if (board[i] == 0) empties.add(i);
    }
    if (empties.isEmpty) return;
    final idx = empties[_rng.nextInt(empties.length)];
    board[idx] = _rng.nextInt(10) == 0 ? 4 : 2;
  }

  bool _hasMoves() {
    for (int r = 0; r < 4; r++) {
      for (int c = 0; c < 4; c++) {
        final v = board[r * 4 + c];
        if (v == 0) return true;
        if (c < 3 && v == board[r * 4 + c + 1]) return true;
        if (r < 3 && v == board[(r + 1) * 4 + c]) return true;
      }
    }
    return false;
  }
}

/// Pure-Dart Tic-Tac-Toe (XOX) engine with unbeatable minimax AI.
class TicTacToeEngine {
  TicTacToeEngine() {
    reset();
  }

  static const List<List<int>> _winLines = [
    [0, 1, 2],
    [3, 4, 5],
    [6, 7, 8],
    [0, 3, 6],
    [1, 4, 7],
    [2, 5, 8],
    [0, 4, 8],
    [2, 4, 6],
  ];

  List<String> cells = List<String>.filled(9, '');
  String? winner;
  bool isDraw = false;

  void reset() {
    cells = List<String>.filled(9, '');
    winner = null;
    isDraw = false;
  }

  bool playPlayer(int index) {
    if (winner != null || isDraw || index < 0 || index > 8 || cells[index].isNotEmpty) {
      return false;
    }
    cells[index] = 'X';
    _evaluateEnd();
    if (winner == null && !isDraw) {
      final move = _bestAiMove();
      if (move >= 0) {
        cells[move] = 'O';
        _evaluateEnd();
      }
    }
    return true;
  }

  void _evaluateEnd() {
    winner = _detectWinner(cells);
    isDraw = winner == null && cells.every((c) => c.isNotEmpty);
  }

  String? _detectWinner(List<String> b) {
    for (final line in _winLines) {
      final a = b[line[0]];
      if (a.isNotEmpty && a == b[line[1]] && a == b[line[2]]) {
        return a;
      }
    }
    return null;
  }

  int _bestAiMove() {
    int bestScore = -100;
    int bestIdx = -1;
    for (int i = 0; i < 9; i++) {
      if (cells[i].isNotEmpty) continue;
      cells[i] = 'O';
      final score = _minimax(cells, false, 0);
      cells[i] = '';
      if (score > bestScore) {
        bestScore = score;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  int _minimax(List<String> b, bool isMax, int depth) {
    final w = _detectWinner(b);
    if (w == 'O') return 10 - depth;
    if (w == 'X') return depth - 10;
    if (b.every((c) => c.isNotEmpty)) return 0;

    int best = isMax ? -100 : 100;
    for (int i = 0; i < 9; i++) {
      if (b[i].isNotEmpty) continue;
      b[i] = isMax ? 'O' : 'X';
      final s = _minimax(b, !isMax, depth + 1);
      b[i] = '';
      if (isMax ? s > best : s < best) best = s;
    }
    return best;
  }
}

class QuizQuestion {
  const QuizQuestion({
    required this.question,
    required this.options,
    required this.correctIndex,
  });

  final String question;
  final List<String> options;
  final int correctIndex;
}

class QuickMathProblem {
  const QuickMathProblem({
    required this.prompt,
    required this.answer,
    required this.options,
  });

  final String prompt;
  final int answer;
  final List<int> options;
}

class OfflineQuizBank {
  const OfflineQuizBank._();

  static const List<QuizQuestion> questions = [
    QuizQuestion(
      question: 'İslam’ın şartı kaçtır?',
      options: ['3', '4', '5', '6'],
      correctIndex: 2,
    ),
    QuizQuestion(
      question: 'Günde farz olan vakit namazı sayısı kaçtır?',
      options: ['3', '5', '6', '7'],
      correctIndex: 1,
    ),
    QuizQuestion(
      question: 'Kadir Gecesi hangi ayın içerisindedir?',
      options: ['Recep', 'Şaban', 'Ramazan', 'Zilhicce'],
      correctIndex: 2,
    ),
    QuizQuestion(
      question: 'Hicri takvimin ilk ayı hangisidir?',
      options: ['Muharrem', 'Safer', 'Ramazan', 'Şevval'],
      correctIndex: 0,
    ),
    QuizQuestion(
      question: 'Mersin’den Kıble yönü yaklaşık hangi yöndedir?',
      options: ['Kuzeybatı', 'Güneydoğu', 'Kuzeydoğu', 'Batı'],
      correctIndex: 1,
    ),
    QuizQuestion(
      question: 'Sabah namazının sünneti dahil toplam rekât sayısı kaçtır?',
      options: ['2', '4', '6', '8'],
      correctIndex: 1,
    ),
    QuizQuestion(
      question: 'Kur’an-ı Kerim’de toplam kaç sure vardır?',
      options: ['112', '114', '116', '120'],
      correctIndex: 1,
    ),
    QuizQuestion(
      question: 'Aşağıdakilerden hangisi kerahat vakitlerinden biri değildir?',
      options: ['Güneş doğarken', 'İstiva (tepe)', 'Güneş batarken', 'Yatsı sonrası'],
      correctIndex: 3,
    ),
  ];

  static QuickMathProblem generateMath(Random rng) {
    final op = rng.nextInt(3);
    final a = rng.nextInt(25) + 5;
    final b = rng.nextInt(15) + 2;
    final int answer;
    final String prompt;
    if (op == 0) {
      answer = a + b;
      prompt = '$a + $b = ?';
    } else if (op == 1) {
      final hi = max(a, b);
      final lo = min(a, b);
      answer = hi - lo;
      prompt = '$hi − $lo = ?';
    } else {
      final smallA = rng.nextInt(9) + 2;
      final smallB = rng.nextInt(9) + 2;
      answer = smallA * smallB;
      prompt = '$smallA × $smallB = ?';
    }
    final opts = <int>{answer};
    while (opts.length < 4) {
      final delta = rng.nextInt(9) - 4;
      if (delta != 0 && answer + delta >= 0) {
        opts.add(answer + delta);
      }
    }
    final list = opts.toList()..shuffle(rng);
    return QuickMathProblem(prompt: prompt, answer: answer, options: list);
  }
}

/// Pure-Dart Turkish Islamic/general word guessing list for offline Kelime Avı.
class OfflineWordBank {
  const OfflineWordBank._();

  static const List<({String word, String hint})> entries = [
    (word: 'SABIR', hint: 'Zorlukta metanet göstermek'),
    (word: 'HIDAYET', hint: 'Doğru yolu bulmak'),
    (word: 'BEREKET', hint: 'Azın çoğalması ve hayır'),
    (word: 'MERSIN', hint: 'Akdeniz incisi ilimiz'),
    (word: 'RAMAZAN', hint: 'On bir ayın sultanı'),
    (word: 'KIBLE', hint: 'Namazda yönelinen istikamet'),
    (word: 'TESBIH', hint: 'Zikir sayarken kullanılan dizi'),
    (word: 'SUKUR', hint: 'Nimetin kıymetini bilmek'),
  ];
}

enum SnakeDir { up, down, left, right }

class SnakePoint {
  const SnakePoint(this.x, this.y);
  final int x;
  final int y;

  @override
  bool operator ==(Object other) =>
      other is SnakePoint && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);
}

/// Pure-Dart deterministic Snake engine (12x12 grid, wall/self collision, food spawn).
class SnakeEngine {
  SnakeEngine({this.gridSize = 12, Random? random}) : _rng = random ?? Random() {
    reset();
  }

  final int gridSize;
  final Random _rng;

  List<SnakePoint> body = [];
  SnakeDir direction = SnakeDir.right;
  SnakeDir _pendingDirection = SnakeDir.right;
  SnakePoint food = const SnakePoint(8, 6);
  int score = 0;
  bool gameOver = false;

  void reset() {
    final mid = gridSize ~/ 2;
    body = [
      SnakePoint(mid, mid),
      SnakePoint(mid - 1, mid),
      SnakePoint(mid - 2, mid),
    ];
    direction = SnakeDir.right;
    _pendingDirection = SnakeDir.right;
    score = 0;
    gameOver = false;
    _spawnFood();
  }

  void setDirection(SnakeDir next) {
    final opposite = (direction == SnakeDir.up && next == SnakeDir.down) ||
        (direction == SnakeDir.down && next == SnakeDir.up) ||
        (direction == SnakeDir.left && next == SnakeDir.right) ||
        (direction == SnakeDir.right && next == SnakeDir.left);
    if (!opposite) {
      _pendingDirection = next;
    }
  }

  bool tick() {
    if (gameOver) return false;
    direction = _pendingDirection;
    final head = body.first;
    final next = switch (direction) {
      SnakeDir.up => SnakePoint(head.x, head.y - 1),
      SnakeDir.down => SnakePoint(head.x, head.y + 1),
      SnakeDir.left => SnakePoint(head.x - 1, head.y),
      SnakeDir.right => SnakePoint(head.x + 1, head.y),
    };

    if (next.x < 0 ||
        next.x >= gridSize ||
        next.y < 0 ||
        next.y >= gridSize) {
      gameOver = true;
      return false;
    }

    final ateFood = next == food;
    final bodyToCheck = ateFood ? body : body.sublist(0, body.length - 1);
    if (bodyToCheck.contains(next)) {
      gameOver = true;
      return false;
    }

    body.insert(0, next);
    if (ateFood) {
      score += 10;
      _spawnFood();
    } else {
      body.removeLast();
    }
    return true;
  }

  void _spawnFood() {
    final occupied = body.toSet();
    final empties = <SnakePoint>[];
    for (int y = 0; y < gridSize; y++) {
      for (int x = 0; x < gridSize; x++) {
        final pt = SnakePoint(x, y);
        if (!occupied.contains(pt)) empties.add(pt);
      }
    }
    if (empties.isEmpty) {
      gameOver = true;
      return;
    }
    food = empties[_rng.nextInt(empties.length)];
  }
}

class MinesweeperCell {
  MinesweeperCell({
    this.isMine = false,
    this.isRevealed = false,
    this.isFlagged = false,
    this.adjacentMines = 0,
  });

  bool isMine;
  bool isRevealed;
  bool isFlagged;
  int adjacentMines;
}

/// Pure-Dart Minesweeper engine with safe first click, flood-fill reveal, and flags.
class MinesweeperEngine {
  MinesweeperEngine({
    this.rows = 8,
    this.cols = 8,
    this.mineCount = 10,
    Random? random,
  }) : _rng = random ?? Random() {
    reset();
  }

  final int rows;
  final int cols;
  final int mineCount;
  final Random _rng;

  late List<MinesweeperCell> cells;
  bool initialized = false;
  bool gameOver = false;
  bool won = false;
  int flagsUsed = 0;

  void reset() {
    cells = List<MinesweeperCell>.generate(rows * cols, (_) => MinesweeperCell());
    initialized = false;
    gameOver = false;
    won = false;
    flagsUsed = 0;
  }

  int _idx(int r, int c) => r * cols + c;

  void _placeMinesAvoiding(int safeR, int safeC) {
    final candidates = <int>[];
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        if ((r - safeR).abs() <= 1 && (c - safeC).abs() <= 1) continue;
        candidates.add(_idx(r, c));
      }
    }
    candidates.shuffle(_rng);
    final count = min(mineCount, candidates.length);
    for (int i = 0; i < count; i++) {
      cells[candidates[i]].isMine = true;
    }
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        final cell = cells[_idx(r, c)];
        if (cell.isMine) continue;
        int adj = 0;
        for (int dr = -1; dr <= 1; dr++) {
          for (int dc = -1; dc <= 1; dc++) {
            final nr = r + dr;
            final nc = c + dc;
            if (nr >= 0 && nr < rows && nc >= 0 && nc < cols) {
              if (cells[_idx(nr, nc)].isMine) adj++;
            }
          }
        }
        cell.adjacentMines = adj;
      }
    }
    initialized = true;
  }

  void toggleFlag(int r, int c) {
    if (gameOver || won) return;
    final cell = cells[_idx(r, c)];
    if (cell.isRevealed) return;
    cell.isFlagged = !cell.isFlagged;
    flagsUsed += cell.isFlagged ? 1 : -1;
  }

  void reveal(int r, int c) {
    if (gameOver || won) return;
    if (!initialized) {
      _placeMinesAvoiding(r, c);
    }
    final cell = cells[_idx(r, c)];
    if (cell.isRevealed || cell.isFlagged) return;
    if (cell.isMine) {
      cell.isRevealed = true;
      gameOver = true;
      for (final other in cells) {
        if (other.isMine) other.isRevealed = true;
      }
      return;
    }

    final stack = <(int, int)>[(r, c)];
    while (stack.isNotEmpty) {
      final (cr, cc) = stack.removeLast();
      final cur = cells[_idx(cr, cc)];
      if (cur.isRevealed || cur.isFlagged) continue;
      cur.isRevealed = true;
      if (cur.adjacentMines == 0) {
        for (int dr = -1; dr <= 1; dr++) {
          for (int dc = -1; dc <= 1; dc++) {
            final nr = cr + dr;
            final nc = cc + dc;
            if (nr >= 0 && nr < rows && nc >= 0 && nc < cols) {
              final next = cells[_idx(nr, nc)];
              if (!next.isRevealed && !next.isMine) {
                stack.add((nr, nc));
              }
            }
          }
        }
      }
    }

    final safeRemaining = cells.where((c) => !c.isMine && !c.isRevealed).length;
    if (safeRemaining == 0) {
      won = true;
    }
  }

  int get revealedSafeCount => cells.where((c) => !c.isMine && c.isRevealed).length;
}

class BlockShape {
  const BlockShape(this.id, this.offsets);
  final String id;
  final List<(int dr, int dc)> offsets;
}

/// Pure-Dart 8x8 Block Puzzle engine (tap-to-place piece tray, row/col clear, scoring).
class BlockPuzzleEngine {
  BlockPuzzleEngine({this.size = 8, Random? random}) : _rng = random ?? Random() {
    reset();
  }

  static const List<BlockShape> catalog = [
    BlockShape('dot', [(0, 0)]),
    BlockShape('h2', [(0, 0), (0, 1)]),
    BlockShape('v2', [(0, 0), (1, 0)]),
    BlockShape('h3', [(0, 0), (0, 1), (0, 2)]),
    BlockShape('v3', [(0, 0), (1, 0), (2, 0)]),
    BlockShape('sq2', [(0, 0), (0, 1), (1, 0), (1, 1)]),
    BlockShape('l3', [(0, 0), (1, 0), (1, 1)]),
  ];

  final int size;
  final Random _rng;
  late List<bool> board;
  List<BlockShape?> tray = [null, null, null];
  int score = 0;
  bool gameOver = false;

  void reset() {
    board = List<bool>.filled(size * size, false);
    score = 0;
    gameOver = false;
    _refillTray();
  }

  bool canPlace(BlockShape shape, int row, int col) {
    for (final (dr, dc) in shape.offsets) {
      final nr = row + dr;
      final nc = col + dc;
      if (nr < 0 || nr >= size || nc < 0 || nc >= size) return false;
      if (board[nr * size + nc]) return false;
    }
    return true;
  }

  bool placeFromTray(int trayIndex, int row, int col) {
    if (gameOver || trayIndex < 0 || trayIndex >= tray.length) return false;
    final shape = tray[trayIndex];
    if (shape == null || !canPlace(shape, row, col)) return false;

    for (final (dr, dc) in shape.offsets) {
      board[(row + dr) * size + (col + dc)] = true;
    }
    score += shape.offsets.length;
    tray[trayIndex] = null;

    _clearFullLines();
    if (tray.every((s) => s == null)) {
      _refillTray();
    }
    gameOver = !_hasAnyValidMove();
    return true;
  }

  void _clearFullLines() {
    final fullRows = <int>[];
    final fullCols = <int>[];
    for (int r = 0; r < size; r++) {
      bool full = true;
      for (int c = 0; c < size; c++) {
        if (!board[r * size + c]) {
          full = false;
          break;
        }
      }
      if (full) fullRows.add(r);
    }
    for (int c = 0; c < size; c++) {
      bool full = true;
      for (int r = 0; r < size; r++) {
        if (!board[r * size + c]) {
          full = false;
          break;
        }
      }
      if (full) fullCols.add(c);
    }
    for (final r in fullRows) {
      for (int c = 0; c < size; c++) {
        board[r * size + c] = false;
      }
    }
    for (final c in fullCols) {
      for (int r = 0; r < size; r++) {
        board[r * size + c] = false;
      }
    }
    final cleared = fullRows.length + fullCols.length;
    if (cleared > 0) {
      score += cleared * 10;
    }
  }

  void _refillTray() {
    tray = List<BlockShape?>.generate(
      3,
      (_) => catalog[_rng.nextInt(catalog.length)],
    );
  }

  bool _hasAnyValidMove() {
    for (final shape in tray) {
      if (shape == null) continue;
      for (int r = 0; r < size; r++) {
        for (int c = 0; c < size; c++) {
          if (canPlace(shape, r, c)) return true;
        }
      }
    }
    return false;
  }
}

