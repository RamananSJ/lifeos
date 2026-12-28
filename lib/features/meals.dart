import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/catalogue.dart';
import '../core/db.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/platform.dart';
import '../core/store.dart';
import '../shared/widgets.dart';
import 'tasks.dart';

/// Weekend breakfast is optional, so it is never asked for.
bool mealExpected(DateTime day, String meal) => meal != 'breakfast' || day.weekday < 6;

/// Days in the next three that still have a meal to decide.
List<DateTime> unplannedDays(Db db, DateTime today) => [
  for (var i = 0; i < 3; i++)
    if (mealNames.keys.any((m) =>
        mealExpected(addDays(today, i), m) && !db.meals.any((x) => x.on == addDays(today, i) && x.meal == m))) addDays(today, i),
];

int cookedDays(Db db, DateTime month) => {
  for (final m in db.meals)
    if (m.eating == 'cook' && m.on.year == month.year && m.on.month == month.month) m.on,
}.length;

class MealsPage extends ConsumerStatefulWidget {
  const MealsPage({super.key});
  @override
  ConsumerState<MealsPage> createState() => _MealsPageState();
}

class _MealsPageState extends ConsumerState<MealsPage> {
  String _tab = 'plan';
  int _shopDays = 3;
  Store get _store => ref.read(storeProvider.notifier);

  /// Picks one of the user's dishes or a starter dish, or makes a new one. Returns its id.
  Future<String?> _pickDish(String meal) async {
    final db = ref.read(dbProvider), have = {for (final d in db.dishes) d.name.toLowerCase()};
    final all = [...db.dishes.map((d) => d.j), for (final d in starterDishes) if (!have.contains((d['name'] as String).toLowerCase())) d];
    var q = '', every = false;
    final pick = await showDialog<Object>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, set) {
        final list = all.where((x) => (every || Dish(x).meals.contains(meal)) && Dish(x).name.toLowerCase().contains(q.toLowerCase())).toList();
        return AlertDialog(
          title: Text('Choose for ${mealNames[meal]!.toLowerCase()}'),
          content: SizedBox(
            width: 400, height: 460,
            child: Column(children: [
              TextField(decoration: const InputDecoration(labelText: 'Search dishes'), onChanged: (v) => set(() => q = v)),
              Row(children: [
                Checkbox(value: every, onChanged: (v) => set(() => every = v ?? false)), const Expanded(child: Text('Show dishes for every meal')),
              ]),
              Expanded(
                child: ListView(children: [
                  for (final x in list)
                    ListTile(
                      title: Text(Dish(x).name),
                      subtitle: Text(Dish(x).ingredients.map((i) => i['n']).join(', '), maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: () => Navigator.pop(d, x),
                    ),
                  ListTile(leading: const Icon(Icons.add), title: Text(q.trim().isEmpty ? 'New dish' : 'New dish "${q.trim()}"'), onTap: () => Navigator.pop(d, 'new')),
                ]),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Close'))],
        );
      }),
    );
    if (pick == null || !mounted) return null;
    if (pick == 'new') return editDish(context, _store, start: {'name': q.trim(), 'meals': [meal]});
    final dish = pick as Json;
    if (dish['id'] != null) return dish['id'] as String;
    // A starter dish becomes the user's own once chosen, so it can be edited.
    String? id;
    await attempt(() async => id = await _store.put('dishes', dish));
    return id;
  }

  Future<void> _addDish(DateTime day, String meal, List<Meal> now) async {
    final dish = await _pickDish(meal);
    if (dish == null) return;
    await attempt(() async {
      for (final m in now.where((m) => m.eating != 'cook')) {
        await _store.deleteForever('meal_plans', m.id);
      }
      await _store.put('meal_plans', {'on_date': isoDay(day), 'meal': meal, 'eating': 'cook', 'dish_id': dish});
    });
  }

  Future<void> _setEating(DateTime day, String meal, List<Meal> now, String? eating) => attempt(() async {
    for (final m in now) {
      await _store.deleteForever('meal_plans', m.id);
    }
    if (eating != null) await _store.put('meal_plans', {'on_date': isoDay(day), 'meal': meal, 'eating': eating});
  });

  List<Widget> _plan(Db db, DateTime today) {
    final waiting = unplannedDays(db, today);
    return [
      Card(
        child: ListTile(
          leading: Icon(waiting.isEmpty ? Icons.check_circle_outline : Icons.restaurant_menu),
          title: Text(waiting.isEmpty ? 'The next 3 days are planned' : 'Plan meals for ${waiting.map((d) => dayLabel(d, today).toLowerCase()).join(', ')}'),
          subtitle: Text('${cookedDays(db, today)} of $cookTarget cooking days planned this month'),
        ),
      ),
      const SizedBox(height: 16),
      for (var i = 0; i < 7; i++) _day(db, today, addDays(today, i)),
    ];
  }

  Widget _day(Db db, DateTime today, DateTime day) => Section(
    '${dayLabel(day, today)}, ${DateFormat('d MMM').format(day)}',
    children: [
      for (final meal in mealNames.entries)
        () {
          final now = db.meals.where((m) => m.on == day && m.meal == meal.key).toList();
          final state = now.firstOrNull?.eating;
          return ListTile(
            title: Text(meal.value),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: state == 'out' ? const Text('Eating out') : state == 'skip' ? const Text('Skipped') : Wrap(spacing: 8, runSpacing: 4, children: [
                if (now.isEmpty && !mealExpected(day, meal.key)) const Text('Optional at the weekend'),
                for (final m in now)
                  InputChip(
                    label: Text('${db.row('dishes', m.dishId)?['name'] ?? 'Dish'}${m.servings > 1 ? ' x${m.servings}' : ''}'),
                    onPressed: () async {
                      final n = await choose(context, 'How many people?', {for (var n = 1; n <= 6; n++) n: '$n'});
                      if (n != null) await attempt(() => _store.put('meal_plans', {...m.j, 'servings': n}));
                    },
                    onDeleted: () => attempt(() => _store.deleteForever('meal_plans', m.id)),
                  ),
              ]),
            ),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(icon: const Icon(Icons.add), tooltip: 'Add a dish', onPressed: () => _addDish(day, meal.key, now)),
              PopupMenuButton<String>(
                tooltip: 'More', onSelected: (v) => _setEating(day, meal.key, now, v == 'clear' ? null : v),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'out', child: Text('Eating out')),
                  const PopupMenuItem(value: 'skip', child: Text('Skip')),
                  if (now.isNotEmpty) const PopupMenuItem(value: 'clear', child: Text('Clear')),
                ],
              ),
            ]),
          );
        }(),
    ],
  );

  List<Widget> _shopping(Db db, DateTime today) {
    final end = addDays(today, _shopDays - 1);
    final meals = db.meals.where((m) => m.eating == 'cook' && !m.on.isBefore(today) && !m.on.isAfter(end)).toList();
    // Totals by ingredient and unit, kept apart for what is and is not bought yet.
    final need = <(String, String), int>{}, bought = <(String, String), int>{};
    for (final m in meals) {
      final dish = db.row('dishes', m.dishId);
      if (dish == null) continue;
      for (final i in Dish(dish).ingredients) {
        final name = i['n'] as String, into = m.bought.contains(name) ? bought : need, key = (name, i['u'] as String);
        into[key] = (into[key] ?? 0) + (i['q'] as int) * m.servings;
      }
    }
    Future<void> tick(String name, bool on) => attempt(() => _store.putAll('meal_plans', [
      for (final m in meals)
        if (db.row('dishes', m.dishId) case final d? when Dish(d).ingredients.any((i) => i['n'] == name))
          {...m.j, 'bought': on ? {...m.bought, name}.toList() : ([...m.bought]..remove(name))},
    ]));
    Widget line(MapEntry<(String, String), int> e, bool done) => CheckboxListTile(
      value: done, onChanged: (v) => tick(e.key.$1, v ?? false), controlAffinity: ListTileControlAffinity.leading,
      title: Text(e.key.$1, style: done ? const TextStyle(decoration: TextDecoration.lineThrough) : null),
      secondary: Text(quantityLabel(e.value, e.key.$2)),
    );
    String group(String name) => ingredientGroup[name] ?? 'Other';
    final sorted = need.entries.toList()..sort((a, b) => a.key.$1.compareTo(b.key.$1));
    final fresh = {for (final g in [...freshGroups, 'Other']) g: sorted.where((e) => group(e.key.$1) == g).toList()}..removeWhere((_, v) => v.isEmpty);
    final staples = sorted.where((e) => group(e.key.$1) != 'Other' && !freshGroups.contains(group(e.key.$1))).toList();
    final extras = db.groceries.where((g) => g.j['bought'] != true).toList(), extrasDone = db.groceries.where((g) => g.j['bought'] == true).toList();
    String text() => [
      'Shopping for ${DateFormat('d MMM').format(today)} to ${DateFormat('d MMM').format(end)}',
      for (final g in fresh.values) for (final e in g) '- ${e.key.$1}: ${quantityLabel(e.value, e.key.$2)}',
      for (final g in extras) '- ${g.text('name')}',
      if (staples.isNotEmpty) ...['Check at home:', for (final e in staples) '- ${e.key.$1}: ${quantityLabel(e.value, e.key.$2)}'],
    ].join('\n');

    return [
      Row(children: [
        Expanded(
          child: Wrap(spacing: 8, children: [
            for (final n in [3, 5, 7]) ChoiceChip(label: Text('$n days'), selected: _shopDays == n, onSelected: (_) => setState(() => _shopDays = n)),
          ]),
        ),
        IconButton(
          icon: const Icon(Icons.share_outlined), tooltip: 'Share the list',
          onPressed: () => attempt(() async {
            if (!await Platform.share(text())) await Platform.copy(text()).then((_) => toast('List copied'));
          }),
        ),
      ]),
      const SizedBox(height: 8),
      if (need.isEmpty && bought.isEmpty) const Empty(Icons.shopping_basket_outlined, 'Nothing to buy yet', 'Choose dishes in Plan and their ingredients appear here.'),
      for (final g in fresh.entries) Section(g.key, count: g.value.length, children: [for (final e in g.value) line(e, false)]),
      Section('Anything else', children: [
        for (final g in extras)
          CheckboxListTile(
            value: false, controlAffinity: ListTileControlAffinity.leading, title: Text(g.text('name')),
            onChanged: (_) => attempt(() => _store.put('grocery_items', {...g.j, 'bought': true})),
          ),
        AddLine(label: 'Add an item', onAdd: (v) => attempt(() => _store.put('grocery_items', {'name': v}))),
      ]),
      if (staples.isNotEmpty) Section('Check at home', count: staples.length, children: [for (final e in staples) line(e, false)]),
      if (bought.isNotEmpty || extrasDone.isNotEmpty)
        Section(
          'Bought',
          trailing: extrasDone.isEmpty ? null : TextButton(
            onPressed: () => attempt(() async {
              for (final g in extrasDone) {
                await _store.deleteForever('grocery_items', g.id);
              }
            }),
            child: const Text('Clear extras'),
          ),
          children: [
            for (final e in bought.entries) line(e, true),
            for (final g in extrasDone)
              CheckboxListTile(
                value: true, controlAffinity: ListTileControlAffinity.leading,
                title: Text(g.text('name'), style: const TextStyle(decoration: TextDecoration.lineThrough)),
                onChanged: (_) => attempt(() => _store.put('grocery_items', {...g.j, 'bought': false})),
              ),
          ],
        ),
    ];
  }

  List<Widget> _dishes(Db db) => [
    if (db.dishes.isEmpty)
      Empty(Icons.ramen_dining_outlined, 'No dishes of your own yet', 'Starter dishes are saved here when you choose them in Plan. Their quantities are estimates you can edit.',
          action: 'Add a dish', onAction: () => editDish(context, _store))
    else
      Section('Your dishes', count: db.dishes.length,
          trailing: IconButton(icon: const Icon(Icons.add), tooltip: 'Add a dish', onPressed: () => editDish(context, _store)),
          children: [
            for (final d in db.dishes)
              ListTile(
                title: Text(d.name), onTap: () => editDish(context, _store, start: d.j),
                subtitle: Text(d.ingredients.map((i) => '${i['n']} ${quantityLabel(i['q'] as int, i['u'] as String)}').join(', ')),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline), tooltip: 'Delete ${d.name}',
                  onPressed: () => attempt(() async {
                    await _store.hide('dishes', d.id);
                    toast('Deleted ${d.name}', action: 'Undo', onAction: () => _store.unhide('dishes', d.id));
                  }),
                ),
              ),
          ]),
  ];

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(dbProvider), today = dateOnly(ref.watch(clockProvider));
    return Scaffold(
      appBar: AppBar(title: const Text('Meals and groceries')),
      body: PageBody(children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'plan', label: Text('Plan')), ButtonSegment(value: 'shop', label: Text('Shopping')), ButtonSegment(value: 'dishes', label: Text('Dishes')),
          ],
          selected: {_tab}, onSelectionChanged: (v) => setState(() => _tab = v.first),
        ),
        const SizedBox(height: 16),
        ...switch (_tab) { 'shop' => _shopping(db, today), 'dishes' => _dishes(db), _ => _plan(db, today) },
      ]),
    );
  }
}

/// Creates or edits a dish by selecting ingredients. Returns its id, or null if dismissed.
Future<String?> editDish(BuildContext context, Store store, {Json start = const {}}) =>
    showDialog<String>(context: context, builder: (_) => Dialog.fullscreen(child: _DishEditor(store, start)));

class _DishEditor extends StatefulWidget {
  const _DishEditor(this.store, this.start);
  final Store store;
  final Json start;
  @override
  State<_DishEditor> createState() => _DishEditorState();
}

class _DishEditorState extends State<_DishEditor> {
  late final _name = TextEditingController(text: widget.start['name'] as String?);
  late final _meals = {...Dish(widget.start).meals};
  late final _items = {for (final i in Dish(widget.start).ingredients) i['n'] as String: (i['q'] as int, i['u'] as String)};
  String _q = '';
  bool _saving = false;

  Future<void> _save() async {
    if (_name.text.trim().isEmpty || _meals.isEmpty) return toast(_meals.isEmpty ? 'Choose at least one meal.' : 'Name the dish.');
    if (_items.isEmpty) return toast('Choose at least one ingredient.');
    setState(() => _saving = true);
    String? id;
    final ok = await attempt(() async => id = await widget.store.put('dishes', {
      ...widget.start, 'name': _name.text.trim(), 'meals': _meals.toList(),
      'ingredients': [for (final e in _items.entries) {'n': e.key, 'q': e.value.$1, 'u': e.value.$2}],
    }));
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.pop(context, id);
  }

  Widget _row(String name, String unit, int step) {
    final q = _items[name]?.$1;
    return ListTile(
      dense: true, title: Text(name), onTap: q == null ? () => setState(() => _items[name] = (step, unit)) : null,
      trailing: q == null
          ? const Icon(Icons.add)
          : Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                icon: const Icon(Icons.remove), tooltip: 'Less $name',
                onPressed: () => setState(() => q <= step ? _items.remove(name) : _items[name] = (q - step, unit)),
              ),
              SizedBox(width: 64, child: Text(quantityLabel(q, unit), textAlign: TextAlign.center)),
              IconButton(icon: const Icon(Icons.add), tooltip: 'More $name', onPressed: () => setState(() => _items[name] = (q + step, unit))),
            ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Close', onPressed: () => Navigator.pop(context)),
        title: Text(widget.start['id'] == null ? 'New dish' : 'Edit dish'),
        actions: [Padding(padding: const EdgeInsets.only(right: 12), child: FilledButton(onPressed: _saving ? null : _save, child: const Text('Save')))],
      ),
      body: PageBody(width: 680, children: [
        TextField(controller: _name, autofocus: _name.text.isEmpty, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Dish')),
        const SizedBox(height: 12),
        Wrap(spacing: 8, children: [
          for (final m in mealNames.entries)
            FilterChip(label: Text(m.value), selected: _meals.contains(m.key), onSelected: (v) => setState(() => v ? _meals.add(m.key) : _meals.remove(m.key))),
        ]),
        const SizedBox(height: 16),
        if (_items.isNotEmpty)
          Section('For one person', count: _items.length, children: [
            for (final e in _items.entries.toList())
              _row(e.key, e.value.$2, ingredients.values.expand((g) => g).where((i) => i.$1 == e.key).firstOrNull?.$3 ?? (e.value.$2 == 'pcs' ? 1 : 10)),
          ]),
        TextField(
          onChanged: (v) => setState(() => _q = v),
          decoration: const InputDecoration(labelText: 'Find an ingredient', prefixIcon: Icon(Icons.search)),
        ),
        const SizedBox(height: 8),
        for (final g in ingredients.entries)
          if (g.value.where((i) => !_items.containsKey(i.$1) && i.$1.toLowerCase().contains(q)).toList() case final list when list.isNotEmpty)
            Section(g.key, children: [for (final (n, u, s) in list) _row(n, u, s)]),
        if (q.isNotEmpty && !ingredientGroup.keys.any((n) => n.toLowerCase() == q))
          ActionChip(
            avatar: const Icon(Icons.add, size: 18), label: Text('Add "${_q.trim()}"'),
            onPressed: () async {
              final unit = await choose(context, 'How is it measured?', {'g': 'Grams', 'ml': 'Millilitres', 'pcs': 'Pieces'});
              if (unit != null) setState(() => _items[_q.trim()] = (unit == 'pcs' ? 1 : 50, unit));
            },
          ),
      ]),
    );
  }
}
