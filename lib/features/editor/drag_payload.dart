import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/model/loom_node.dart';
import 'editor_controller.dart';

/// What is being dragged: a new widget (source code) or an existing node.
class DragPayload {
  const DragPayload.insert(this.source, this.label) : moveId = null;
  const DragPayload.move(String id, this.label) : moveId = id, source = null;

  final String? source;
  final String? moveId;
  final String label;
}

/// Feedback chip shown under the cursor while dragging.
class DragChip extends StatelessWidget {
  const DragChip(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: LoomColors.of(context).surface2,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: LoomColors.of(context).accent),
      ),
      child: Text(label, style: TextStyle(fontSize: 12, color: LoomColors.of(context).text)),
    ),
  );
}

/// Applies a drop on the controller.
void performDrop(EditorController c, DragPayload p, DropTarget t) {
  if (p.moveId != null) {
    c.moveTo(p.moveId!, t);
  } else if (p.source != null) {
    c.insertAt(t, p.source!);
  }
}

/// True when [target] is [moving] or inside it.
bool isInside(String target, String? moving) =>
    moving != null && (target == moving || target.startsWith('$moving/'));

/// Axis along which a node lays out its children.
Axis childAxis(LoomNode n) {
  if (n.type == 'Row' || n.type == 'Wrap') return Axis.horizontal;
  if (n.type == 'AppBar') return Axis.horizontal;
  final dir = n.props['scrollDirection']?.source ?? n.props['direction']?.source;
  if (dir != null && dir.contains('horizontal')) return Axis.horizontal;
  return Axis.vertical;
}
