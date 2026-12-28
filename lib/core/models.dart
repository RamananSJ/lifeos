import 'format.dart';
import 'recurrence.dart';

typedef Json = Map<String, dynamic>;

/// Record types that can be opened, linked, searched and trashed.
enum Kind {
  task('tasks', 'Task'),
  commitment('commitments', 'Payment'),
  payment('payments', 'Expense'),
  note('notes', 'Note'),
  date('important_dates', 'Date'),
  person('people', 'Person'),
  outing('outings', 'Outing'),
  inbox('inbox_items', 'Inbox item');

  const Kind(this.table, this.label);
  final String table;
  final String label;
}

/// Typed, zero-cost views over database rows.
extension type Rec(Json j) {
  String get id => j['id'] as String;
  bool get trashed => j['deleted_at'] != null;
  DateTime get createdAt => _time('created_at') ?? DateTime.now();
  DateTime get updatedAt => _time('updated_at') ?? DateTime.now();
  DateTime? get deletedAt => _time('deleted_at');
  DateTime? _time(String k) => j[k] == null ? null : DateTime.parse(j[k] as String).toLocal();
  String text(String k) => j[k] as String? ?? '';
  List<String> strings(String k) => (j[k] as List? ?? const []).cast<String>();
  List<Json> maps(String k) => [for (final m in j[k] as List? ?? const []) Map<String, dynamic>.from(m as Map)];
  List<String> get tags => strings('tags');
  String? get categoryId => j['category_id'] as String?;
  String? get seriesId => j['series_id'] as String?;
}

extension type Category(Json j) implements Rec {
  String get kind => text('kind');
  String get name => text('name');
  int get color => j['color'] as int? ?? 0;
  int get sort => j['sort'] as int? ?? 0;
  bool get archived => j['archived'] == true;
  bool get countsSpending => j['counts_spending'] != false;

  /// Planned spending for a month, or null when not planned.
  int? get budget => j['budget'] as int?;
}

extension type Person(Json j) implements Rec {
  String get name => text('name');
  String get phone => text('phone');
  String get notes => text('notes');
}

extension type Series(Json j) implements Rec {
  Rule get rule => Rule.fromJson(Map<String, dynamic>.from(j['rule'] as Map));
  Json get template => Map<String, dynamic>.from(j['template'] as Map? ?? {});
  bool get ended => j['ended'] == true;
  String get kind => text('kind');
}

const priorities = ['Low', 'Medium', 'High', 'Critical'];
const taskStatuses = {
  'not_started': 'Not started',
  'in_progress': 'In progress',
  'completed': 'Completed',
  'cancelled': 'Cancelled',
};

extension type Task(Json j) implements Rec {
  String get title => text('title');
  String get description => text('description');
  String get status => j['status'] as String? ?? 'not_started';
  bool get open => status == 'not_started' || status == 'in_progress';
  int get priority => j['priority'] as int? ?? 1;
  DateTime? get due => parseDay(j['due_on']);
  int? get dueMinute => j['due_minute'] as int?;
  DateTime? get completedAt => _time('completed_at');
  List<Json> get subtasks => maps('subtasks');
  List<String> get personIds => strings('person_ids');
  DateTime? get occurrence => parseDay(j['occurrence_on']);

  /// A timed task is overdue after its time; an untimed one from the next day.
  bool overdue(DateTime now) {
    final d = due;
    if (!open || d == null) return false;
    final m = dueMinute;
    return m == null ? dateOnly(now).isAfter(d) : now.isAfter(DateTime(d.year, d.month, d.day, m ~/ 60, m % 60));
  }
}

extension type Commitment(Json j) implements Rec {
  bool get isPay => j['direction'] == 'pay';
  String get title => text('title');
  int get amount => j['amount'] as int? ?? 0;
  DateTime? get due => parseDay(j['due_on']);
  String? get personId => j['person_id'] as String?;
  String get payee => text('payee');
  String get method => text('method');
  String get notes => text('notes');
  String? get closedAs => j['closed_as'] as String?;
  bool get countsSpending => j['counts_spending'] != false;
  DateTime? get occurrence => parseDay(j['occurrence_on']);
  String? get outingId => j['outing_id'] as String?;
}

extension type Payment(Json j) implements Rec {
  String? get outingId => j['outing_id'] as String?;
  List<Json> get parts => maps('parts');
  String? get commitmentId => j['commitment_id'] as String?;
  String get title => text('title');
  int get amount => j['amount'] as int? ?? 0;
  DateTime get paidOn => parseDay(j['paid_on'])!;
  String? get personId => j['person_id'] as String?;
  String get method => text('method');
  String get note => text('note');
  bool get reversed => j['reversed_at'] != null;
}

extension type Note(Json j) implements Rec {
  String get title => text('title');
  String get content => text('content');
  List<Json> get checklist => maps('checklist');
  List<String> get personIds => strings('person_ids');
  bool get pinned => j['pinned'] == true;
  bool get archived => j['archived'] == true;
  bool get locked => j['locked'] == true;
  String get heading => title.trim().isNotEmpty
      ? title
      : locked
      ? 'Locked note'
      : content.trim().isNotEmpty
      ? content.trim().split('\n').first
      : 'Untitled note';
}

const dateTypes = {
  'birthday': 'Birthday',
  'anniversary': 'Anniversary',
  'appointment': 'Appointment',
  'renewal': 'Renewal',
  'custom': 'Other',
};

extension type ImportantDate(Json j) implements Rec {
  String get title => text('title');
  String get type => j['type'] as String? ?? 'custom';
  DateTime get on => parseDay(j['on_date'])!;
  int? get minute => j['at_minute'] as int?;
  bool get yearly => j['yearly'] == true;
  bool get yearKnown => j['year_known'] != false;
  String? get personId => j['person_id'] as String?;
  String get notes => text('notes');

  DateTime inYear(int year) => DateTime(year, on.month, on.day.clamp(1, lastDayOf(year, on.month)));

  /// The first occurrence on or after [from]; null once a one-off date has passed.
  DateTime? next(DateTime from) {
    if (!yearly) return on.isBefore(dateOnly(from)) ? null : on;
    if (on.isAfter(from)) return on;
    final thisYear = inYear(from.year);
    return thisYear.isBefore(dateOnly(from)) ? inYear(from.year + 1) : thisYear;
  }

  bool fallsOn(DateTime day) => yearly ? !day.isBefore(on) && inYear(day.year) == day : on == day;

  /// For example "turns 30", when the original year is known.
  String? milestone(DateTime occurrence) {
    final years = occurrence.year - on.year;
    if (!yearly || !yearKnown || years < 1) return null;
    return switch (type) {
      'birthday' => 'turns $years',
      'anniversary' => '$years ${years == 1 ? 'year' : 'years'}',
      _ => null,
    };
  }
}

extension type Subscription(Json j) implements Rec {
  String get name => text('name');
  int get amount => j['amount'] as int;

  /// Months between payments.
  int get months => j['months'] as int? ?? 1;
  bool get active => j['active'] == true;
}

extension type Outing(Json j) implements Rec {
  String get title => text('title');
  DateTime get on => parseDay(j['on_date'])!;
  List<String> get personIds => strings('person_ids');
  List<Json> get expenses => maps('expenses');
  int get total => expenses.fold(0, (s, e) => s + (e['amount'] as int));
}

const mealNames = {'breakfast': 'Breakfast', 'lunch': 'Lunch', 'dinner': 'Dinner'};

extension type Dish(Json j) implements Rec {
  String get name => text('name');
  List<String> get meals => strings('meals');
  List<Json> get ingredients => maps('ingredients');
}

extension type Meal(Json j) implements Rec {
  DateTime get on => parseDay(j['on_date'])!;
  String get meal => text('meal');
  String get eating => text('eating');
  String? get dishId => j['dish_id'] as String?;
  int get servings => j['servings'] as int? ?? 1;
  List<String> get bought => strings('bought');
}

extension type StudyWeek(Json j) implements Rec {
  DateTime get on => parseDay(j['week_on'])!;
  bool get suggested => j['suggested'] == true;
  List<Json> get topics => maps('topics');
}

extension type Habit(Json j) implements Rec {
  String get name => text('name');
  int get target => j['target'] as int? ?? 1;
  String get unit => text('unit');
}

extension type Book(Json j) implements Rec {
  String get title => text('title');
  String get author => text('author');
  int? get pages => j['pages'] as int?;
  int get page => j['page'] as int? ?? 0;
  bool get finished => j['finished_on'] != null;
}
