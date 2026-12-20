import 'package:flutter/material.dart';

import '../app_state.dart';
import '../data/sample_data.dart';
import '../theme/app_theme.dart';

class TaskDetailsPage extends StatefulWidget {
  const TaskDetailsPage({super.key, this.task});

  final Task? task;

  @override
  State<TaskDetailsPage> createState() => _TaskDetailsPageState();
}

class _TaskDetailsPageState extends State<TaskDetailsPage> {
  @override
  Widget build(BuildContext context) {
    AppState.watch(context);
    final t = widget.task ?? sampleTasks.first;
    final done = AppState().doneTasks.contains(t.title);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Task'),
        backgroundColor: AppTheme.of(context).primaryBackground,
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: () {
              AppState().removeFromNewTasks(t.title);
              AppState().update(() {});
              Navigator.pop(context);
            },
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 720,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                t.title,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.of(context).primaryText,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  Chip(avatar: const Icon(Icons.folder_outlined, size: 16), label: Text(t.project)),
                  Chip(avatar: const Icon(Icons.flag_outlined, size: 16), label: Text(t.priority)),
                  Chip(avatar: const Icon(Icons.schedule, size: 16), label: Text(t.due)),
                ],
              ),
              const SizedBox(height: 20),
              const Text('Notes', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppTheme.of(context).secondaryBackground,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  t.description.isEmpty ? 'No notes' : t.description,
                  style: const TextStyle(height: 1.5),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: Center(
        heightFactor: 1,
        child: SizedBox(
          width: 720,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: done
                      ? AppTheme.of(context).secondaryText
                      : AppTheme.of(context).primary,
                  minimumSize: const Size.fromHeight(52),
                ),
                icon: Icon(done ? Icons.undo : Icons.check),
                label: Text(done ? 'Mark as pending' : 'Mark as done'),
                onPressed: () {
                  if (done) {
                    AppState().removeFromDoneTasks(t.title);
                  } else {
                    AppState().addToDoneTasks(t.title);
                  }
                  AppState().update(() {});
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
