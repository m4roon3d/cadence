// To-dos and reminders. "Remind me to call Priya at 6" lands here and rings at 6.
import 'package:material_ui/material_ui.dart';

import 'look.dart';
import 'phone.dart';
import 'store.dart';
import 'todos.dart';

/// Saves a to-do and sets its reminder.
Future<void> addTodo(Store s, Todo t) async {
  s.putTodo(t);
  if (t.due != null && t.due!.isAfter(DateTime.now())) {
    await Phone.it.askNotify();
    await Phone.it.remind(t.id, t.due!);
  }
}

Future<void> dropTodo(Store s, Todo t) async {
  s.removeTodo(t.id);
  await Phone.it.unremind(t.id);
}

/// Turns what was said into a to-do, if it asked for one.
Todo? spot(String text) {
  final x = findTodo(text);
  if (x == null) return null;
  return Todo(id: DateTime.now().microsecondsSinceEpoch.toRadixString(36), title: x.title, due: x.due, timed: x.timed, from: x.from, kind: x.kind, who: x.who);
}

class TodosPane extends StatefulWidget {
  const TodosPane(this.store, this.status, {super.key});
  final Store store;
  final Map<String, bool> status;
  @override
  State<TodosPane> createState() => _TodosPaneState();
}

class _TodosPaneState extends State<TodosPane> {
  final add = TextEditingController();
  bool showDone = false;
  Store get s => widget.store;

  @override
  void dispose() { add.dispose(); super.dispose(); }

  Future<void> create() async {
    final t = add.text.trim();
    if (t.isEmpty) return;
    final w = findWhen(t);
    var title = w?.rest ?? t;
    title = title.replaceFirst(RegExp(r'^(?:remind me to|remind me|to do|todo)[,: ]+', caseSensitive: false), '');
    if (title.isEmpty) title = t;
    await addTodo(s, Todo(id: DateTime.now().microsecondsSinceEpoch.toRadixString(36), title: title[0].toUpperCase() + title.substring(1), due: w?.due, timed: w?.timed ?? false));
    add.clear();
    setState(() {});
  }

  Future<void> tick(Todo t, bool done) async {
    s.putTodo(t..done = done);
    done ? await Phone.it.unremind(t.id) : t.due != null ? await Phone.it.remind(t.id, t.due!) : null;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), all = s.todos;
    final open = all.where((t) => !t.done).toList()..sort((a, b) => (a.due ?? DateTime(9999)).compareTo(b.due ?? DateTime(9999)));
    final done = all.where((t) => t.done).toList();
    final now = DateTime.now();
    Widget row(Todo t) => Container(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: l.line))),
          child: Row(children: [
            Checkbox(value: t.done, onChanged: (v) => tick(t, v ?? false), semanticLabel: t.title),
            Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.title, style: type(17, color: t.done ? l.dim : l.text).copyWith(decoration: t.done ? TextDecoration.lineThrough : null)),
              if (t.due != null) Text(whenText(t.due!, t.timed), style: type(14, w: 550, color: !t.done && t.due!.isBefore(now) ? l.bad : l.dim)),
            ]))),
            PopupMenuButton<String>(
              tooltip: 'More for ${t.title}', icon: Icon(Icons.more_vert_rounded, color: l.dim), color: l.raise,
              onSelected: (v) async {
                if (v == 'cal' && !await Phone.it.calendar(t.title, t.due, t.timed, t.from) && context.mounted) say(context, 'No calendar app was found.');
                if (v == 'del') { await dropTodo(s, t); setState(() {}); }
              },
              itemBuilder: (_) => const [PopupMenuItem(value: 'cal', child: Text('Add to calendar')), PopupMenuItem(value: 'del', child: Text('Delete'))],
            ),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 14), Text('To-dos', style: title(33)), const SizedBox(height: 14),
      TextField(controller: add, textInputAction: TextInputAction.done, onSubmitted: (_) => create(), decoration: InputDecoration(hintText: 'Call Priya at 6', suffixIcon: IconButton(tooltip: 'Add', onPressed: create, icon: const Icon(Icons.add_rounded)))),
      const SizedBox(height: 8),
      Text('Or say “remind me to…” when you dictate in Cadence. It rings at the time you said.', style: type(15, color: l.dim)),
      if (widget.status['notify'] == false) ...[const SizedBox(height: 12), Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: l.sunk, borderRadius: BorderRadius.circular(18)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Reminders can’t ring until Cadence may send notifications.'), const SizedBox(height: 10), Pill('Allow notifications', () async { if (!await Phone.it.askNotify()) await Phone.it.openApp(); })]))],
      if (widget.status['exact'] == false && open.any((t) => t.due != null)) ...[const SizedBox(height: 12), Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: l.sunk, borderRadius: BorderRadius.circular(18)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Reminders may ring a few minutes late. Allow alarms and reminders for exact times.'), const SizedBox(height: 10), Pill('Allow exact times', Phone.it.exactAlarms)]))],
      const SizedBox(height: 14),
      if (all.isEmpty) Text('Nothing to do yet.', style: type(17, color: l.dim)),
      for (final t in open) row(t),
      if (done.isNotEmpty) ...[
        const SizedBox(height: 14),
        Align(alignment: Alignment.centerLeft, child: Pill(showDone ? 'Hide done' : 'Done (${done.length})', () => setState(() => showDone = !showDone))),
        if (showDone) for (final t in done) row(t),
      ],
    ]);
  }
}
