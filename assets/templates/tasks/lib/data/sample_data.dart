/// Sample tasks shown by the template. Replace with your API or database.
class Task {
  const Task({
    required this.title,
    required this.description,
    required this.due,
    required this.priority,
    required this.project,
  });

  final String title;
  final String description;
  final String due;

  /// 'High', 'Medium' or 'Low'.
  final String priority;
  final String project;
}

const sampleTasks = [
  Task(
    title: 'Prepare the client presentation',
    description: 'Slides with the results of the quarter and next steps.',
    due: 'Today, 15:00',
    priority: 'High',
    project: 'Work',
  ),
  Task(
    title: 'Review pull requests',
    description: 'Two pending reviews in the mobile app repository.',
    due: 'Today, 18:00',
    priority: 'Medium',
    project: 'Work',
  ),
  Task(
    title: 'Grocery shopping',
    description: 'Fruits, coffee, rice and cleaning products.',
    due: 'Tomorrow',
    priority: 'Low',
    project: 'Home',
  ),
  Task(
    title: 'Gym - leg day',
    description: '45 minutes of training and 15 of stretching.',
    due: 'Tomorrow, 07:00',
    priority: 'Medium',
    project: 'Health',
  ),
  Task(
    title: 'Pay the internet bill',
    description: 'Due on the 10th.',
    due: 'Friday',
    priority: 'High',
    project: 'Home',
  ),
];

const projects = ['All', 'Work', 'Home', 'Health'];
