import 'package:flutter/material.dart';

import '../app_state.dart';
import '../components/progress_card.dart';
import '../components/task_tile.dart';
import '../data/sample_data.dart';
import 'new_task_page.dart';
import 'settings_page.dart';
import 'stats_page.dart';
import '../theme/app_theme.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  String project = 'All';

  @override
  Widget build(BuildContext context) {
    AppState.watch(context);
    final total = sampleTasks.length + AppState().newTasks.length;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.of(context).primaryBackground,
        title: Text('Hello, ${AppState().userName.split(' ').first}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.bar_chart),
            onPressed: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const StatsPage()));
            },
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsPage()));
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppTheme.of(context).primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('New task'),
        onPressed: () {
          Navigator.push(context, MaterialPageRoute(builder: (_) => const NewTaskPage()));
        },
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 820,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
            children: [
              ProgressCard(done: AppState().doneTasks.length, total: total),
              const SizedBox(height: 20),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final p in projects)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(p),
                          selected: project == p,
                          onSelected: (_) {
                            setState(() => project = p);
                          },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Tasks',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.of(context).primaryText,
                ),
              ),
              const SizedBox(height: 10),
              for (final task in sampleTasks)
                if (project == 'All' || task.project == project) TaskTile(task: task),
              for (final title in AppState().newTasks)
                TaskTile(
                  task: Task(
                    title: title,
                    description: '',
                    due: 'No date',
                    priority: 'Medium',
                    project: 'Inbox',
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
