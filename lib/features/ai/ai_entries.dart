/// What the IA tab shows, entry by entry (also saved with the conversation).
sealed class AiEntry {
  const AiEntry();

  Map<String, Object?> toJson();

  static AiEntry? fromJson(Object? j) {
    if (j is! Map) return null;
    String s(String k) => '${j[k] ?? ''}';
    return switch (j['t']) {
      'user' => AiUserEntry(s('text')),
      'reply' => AiReplyEntry(s('text')),
      'step' => AiStepEntry(s('kind'), s('target'), failed: j['failed'] == true),
      'edit' => AiEditEntry(
        s('id'),
        s('path'),
        null,
        null,
        status: AiDecision.values.asNameMap()[j['status']] ?? AiDecision.accepted,
      ),
      'command' => AiCommandEntry(
        s('id'),
        s('command'),
        status: AiDecision.values.asNameMap()[j['status']] ?? AiDecision.accepted,
      ),
      'done' => AiDoneEntry(
        taskId: s('taskId'),
        cost: (j['cost'] as num?)?.toDouble(),
        files: [for (final f in (j['files'] as List?) ?? const []) '$f'],
        detail: j['detail'] as String?,
        // Undo data lives in memory only: after a restart there is nothing to undo.
        undone: j['undone'] == true,
        canUndo: false,
      ),
      'error' => AiErrorEntry(s('text'), detail: j['detail'] as String?),
      'notice' => AiNoticeEntry(s('text')),
      _ => null,
    };
  }
}

class AiUserEntry extends AiEntry {
  const AiUserEntry(this.text);
  final String text;

  @override
  Map<String, Object?> toJson() => {'t': 'user', 'text': text};
}

class AiReplyEntry extends AiEntry {
  const AiReplyEntry(this.text);
  final String text;

  @override
  Map<String, Object?> toJson() => {'t': 'reply', 'text': text};
}

/// One tool step: `read` | `search` | `edit` | `check` | `command` | `list` | `other`.
class AiStepEntry extends AiEntry {
  const AiStepEntry(this.kind, this.target, {this.failed = false});
  final String kind;
  final String target;
  final bool failed;

  @override
  Map<String, Object?> toJson() => {
    't': 'step',
    'kind': kind,
    'target': target,
    if (failed) 'failed': true,
  };
}

enum AiDecision { pending, accepted, rejected }

/// A file change: a card with the diff ("Aplicar" / "Recusar" when asking).
class AiEditEntry extends AiEntry {
  const AiEditEntry(
    this.id,
    this.path,
    this.before,
    this.after, {
    this.status = AiDecision.pending,
  });
  final String id;
  final String path;

  /// null = new file (or a loaded conversation, where the diff is not kept).
  final String? before;
  final String? after;
  final AiDecision status;

  AiEditEntry withStatus(AiDecision s) => AiEditEntry(id, path, before, after, status: s);

  @override
  Map<String, Object?> toJson() => {
    't': 'edit',
    'id': id,
    'path': path,
    'status': status == AiDecision.pending ? AiDecision.rejected.name : status.name,
  };
}

/// A command that changes files (format, pub get), asked like an edit.
class AiCommandEntry extends AiEntry {
  const AiCommandEntry(this.id, this.command, {this.status = AiDecision.pending});
  final String id;
  final String command;
  final AiDecision status;

  AiCommandEntry withStatus(AiDecision s) => AiCommandEntry(id, command, status: s);

  @override
  Map<String, Object?> toJson() => {
    't': 'command',
    'id': id,
    'command': command,
    'status': status == AiDecision.pending ? AiDecision.rejected.name : status.name,
  };
}

/// End of a task: cost, changed files, Desfazer / Manter.
class AiDoneEntry extends AiEntry {
  const AiDoneEntry({
    required this.taskId,
    this.cost,
    this.files = const [],
    this.detail,
    this.review = false,
    this.undone = false,
    this.canUndo = true,
  });

  final String taskId;
  final double? cost;

  /// Changed files, relative to the project.
  final List<String> files;

  /// Model and tier ("anthropic/claude-sonnet-5.5 · médio"), shown folded.
  final String? detail;

  /// Command-line agents in "Perguntar antes": the user keeps or undoes.
  final bool review;
  final bool undone;
  final bool canUndo;

  AiDoneEntry copyWith({bool? review, bool? undone, bool? canUndo}) => AiDoneEntry(
    taskId: taskId,
    cost: cost,
    files: files,
    detail: detail,
    review: review ?? this.review,
    undone: undone ?? this.undone,
    canUndo: canUndo ?? this.canUndo,
  );

  @override
  Map<String, Object?> toJson() => {
    't': 'done',
    'taskId': taskId,
    'cost': ?cost,
    'files': files,
    'detail': ?detail,
    if (undone) 'undone': true,
  };
}

class AiErrorEntry extends AiEntry {
  const AiErrorEntry(this.text, {this.detail});
  final String text;
  final String? detail;

  @override
  Map<String, Object?> toJson() => {'t': 'error', 'text': text, 'detail': ?detail};
}

class AiNoticeEntry extends AiEntry {
  const AiNoticeEntry(this.text);
  final String text;

  @override
  Map<String, Object?> toJson() => {'t': 'notice', 'text': text};
}
