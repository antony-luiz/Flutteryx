import 'package:flutter/material.dart';

import '../app_state.dart';
import '../data/sample_data.dart';
import '../pages/task_details_page.dart';
import '../theme/app_theme.dart';

class TaskTile extends StatefulWidget {
  const TaskTile({
    super.key,
    this.task = const Task(
      title: 'Task',
      description: 'Description',
      due: 'Today',
      priority: 'Medium',
      project: 'Work',
    ),
  });

  final Task task;

  @override
  State<TaskTile> createState() => _TaskTileState();
}

class _TaskTileState extends State<TaskTile> {
  @override
  Widget build(BuildContext context) {
    final done = AppState().doneTasks.contains(widget.task.title);
    final color = switch (widget.task.priority) {
      'High' => AppTheme.of(context).high,
      'Low' => AppTheme.of(context).low,
      _ => AppTheme.of(context).medium,
    };
    return Card(
      elevation: 0,
      color: AppTheme.of(context).secondaryBackground,
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Container(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: color, width: 4)),
        ),
        child: ListTile(
          leading: Checkbox(
            value: done,
            shape: const CircleBorder(),
            onChanged: (value) {
              if (value ?? false) {
                AppState().addToDoneTasks(widget.task.title);
              } else {
                AppState().removeFromDoneTasks(widget.task.title);
              }
              AppState().update(() {});
            },
          ),
          title: Text(
            widget.task.title,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              decoration: done ? TextDecoration.lineThrough : null,
              color: done ? AppTheme.of(context).secondaryText : AppTheme.of(context).primaryText,
            ),
          ),
          subtitle: Text('${widget.task.project} · ${widget.task.due}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => TaskDetailsPage(task: widget.task)),
            );
          },
        ),
      ),
    );
  }
}
