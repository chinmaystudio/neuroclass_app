import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/neuro_api.dart';
import 'home_source.dart';
import 'home_widgets.dart';

class RosterEntry {
  const RosterEntry(
    this.id,
    this.name,
    this.roll,
    this.faceStatus, {
    this.email = '',
  });
  factory RosterEntry.fromRow(Map row) => RosterEntry(
    (row['id'] ?? '').toString(),
    (row['name'] ?? 'Student').toString(),
    (row['roll_number'] ?? '').toString(),
    (row['face_registration_status'] ?? '').toString(),
    email: (row['email'] ?? '').toString(),
  );
  final String id, name, roll, faceStatus, email;
  String get registration => switch (faceStatus.toUpperCase()) {
    'REGISTERED' => 'Registered',
    'NOT_REGISTERED' => 'Not registered',
    _ => 'Status unavailable',
  };
}

abstract interface class RosterReader {
  Future<List<RosterEntry>> readPage(
    String classId,
    int offset,
    int pageSize, {
    required String by,
    required String term,
  });
  Future<RosterEntry> readDetail(String classId, String studentId);
}

class SupabaseRosterReader implements RosterReader {
  SupabaseRosterReader(this.api) : uid = api.client.auth.currentUser?.id;
  final NeuroApi api;
  final String? uid;
  void check() {
    if (uid == null || api.client.auth.currentUser?.id != uid) {
      throw const HomeFailure('Sign in again to view the classroom roster.');
    }
  }

  @override
  Future<List<RosterEntry>> readPage(
    String classId,
    int offset,
    int pageSize, {
    required String by,
    required String term,
  }) async {
    check();
    var q = api.client
        .from('students')
        .select('id,name,roll_number,face_registration_status')
        .eq('classroom_id', classId);
    if (term.isNotEmpty) {
      final literal = term
          .replaceAll('\\', '\\\\')
          .replaceAll('%', '\\%')
          .replaceAll('_', '\\_');
      q = q.ilike(by == 'roll' ? 'roll_number' : 'name', '%$literal%');
    }
    final data = await q
        .order('name')
        .order('id')
        .range(offset, offset + pageSize)
        .timeout(const Duration(seconds: 20));
    check();
    return data.map(RosterEntry.fromRow).toList();
  }

  @override
  Future<RosterEntry> readDetail(String classId, String studentId) async {
    check();
    final row = await api.client
        .from('students')
        .select('id,name,roll_number,face_registration_status,email')
        .eq('classroom_id', classId)
        .eq('id', studentId)
        .maybeSingle()
        .timeout(const Duration(seconds: 20));
    check();
    if (row == null) {
      throw const HomeFailure(
        'This student is no longer available in this classroom.',
      );
    }
    return RosterEntry.fromRow(row);
  }
}

/// Read-only, authenticated teacher roster. Search only name or roll number;
/// email is fetched for an explicitly selected student, not the whole class.
class RosterScreen extends StatefulWidget {
  const RosterScreen({
    super.key,
    required NeuroApi this.api,
    required this.room,
    this.reader,
  });
  const RosterScreen.withReader({
    super.key,
    required RosterReader this.reader,
    required this.room,
  }) : api = null;
  final NeuroApi? api;
  final NeuroClassroom room;
  final RosterReader? reader;
  @override
  State<RosterScreen> createState() => _RosterState();
}

class _RosterState extends State<RosterScreen> {
  static const size = 50;
  late final reader = widget.reader ?? SupabaseRosterReader(widget.api!);
  List<RosterEntry> rows = [];
  final search = TextEditingController();
  String by = 'name', term = '';
  Timer? debounce;
  bool busy = true, more = false;
  Object? problem;
  int epoch = 0;
  @override
  void initState() {
    super.initState();
    load(true);
  }

  @override
  void dispose() {
    debounce?.cancel();
    epoch++;
    search.dispose();
    super.dispose();
  }

  void filter(String v, {bool immediate = false}) {
    term = v.trim();
    debounce?.cancel();
    epoch++;
    setState(() {
      busy = true;
      problem = null;
      rows = [];
      more = false;
    });
    if (immediate || term.isEmpty) {
      load(true);
    } else {
      debounce = Timer(const Duration(milliseconds: 300), () => load(true));
    }
  }

  Future<void> load(bool reset) async {
    debounce?.cancel();
    if (!reset && (busy || !more)) return;
    final token = ++epoch;
    if (mounted) {
      setState(() {
        busy = true;
        problem = null;
        if (reset) {
          rows = [];
          more = false;
        }
      });
    }
    try {
      final data = await reader.readPage(
        widget.room.id,
        reset ? 0 : rows.length,
        size,
        by: by,
        term: term,
      );
      if (!mounted || token != epoch) return;
      setState(() {
        rows = [...rows, ...data.take(size)];
        more = data.length > size;
        busy = false;
      });
    } catch (e) {
      if (mounted && token == epoch) {
        setState(() {
          busy = false;
          problem = e;
        });
      }
    }
  }

  void detail(RosterEntry entry) {
    final result = reader.readDetail(widget.room.id, entry.id);
    showDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('Student details'),
        content: FutureBuilder<RosterEntry>(
          future: result,
          builder: (_, s) {
            if (s.hasError) return Text(safeHomeError(s.error));
            if (!s.hasData) {
              return const HomeLoading(label: 'Loading student details');
            }
            final r = s.data!;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.name, style: Theme.of(c).textTheme.titleMedium),
                const SizedBox(height: 8),
                SelectableText(
                  'Roll number: ${r.roll.isEmpty ? 'Not provided' : r.roll}',
                ),
                SelectableText(
                  'Email: ${r.email.isEmpty ? 'Not provided' : r.email}',
                ),
                Text('Face ID: ${r.registration}'),
                const SizedBox(height: 8),
                const Text(
                  'To review attendance, open Attendance in this classroom. A registration status is not an attendance mark.',
                ),
              ],
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: const Text('Students')),
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: () => load(true),
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          itemCount: rows.length + 2,
          itemBuilder: (ctx, i) {
            if (i == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HomeHeading('Class roster', description: widget.room.name),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final option in const [
                        ('name', 'Name'),
                        ('roll', 'Roll number'),
                      ])
                        ChoiceChip(
                          selected: by == option.$1,
                          label: Text(option.$2),
                          onSelected: (_) {
                            by = option.$1;
                            filter(search.text, immediate: true);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: search,
                    maxLength: 80,
                    onChanged: filter,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      labelText:
                          'Search by ${by == 'name' ? 'name' : 'roll number'}',
                      counterText: '',
                      suffixIcon: search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.close),
                              onPressed: () {
                                search.clear();
                                filter('');
                              },
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              );
            }
            if (i <= rows.length) {
              final row = rows[i - 1];
              return ListTile(
                title: Text(row.name),
                subtitle: Text(
                  [
                    if (row.roll.isNotEmpty) 'Roll: ${row.roll}',
                    'Face ID: ${row.registration}',
                  ].join(' · '),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => detail(row),
              );
            }
            if (problem != null) {
              return HomeProblem(problem, () => load(rows.isEmpty));
            }
            if (busy) return const HomeLoading(label: 'Loading roster');
            if (rows.isEmpty) {
              return HomeEmpty(
                title: term.isEmpty
                    ? 'No students yet'
                    : 'No matching students',
                description: term.isEmpty
                    ? 'Share the class code with the students you want to invite.'
                    : 'Try another name or roll number.',
              );
            }
            if (more) {
              return OutlinedButton(
                onPressed: () => load(false),
                child: const Text('Load more students'),
              );
            }
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                '${rows.length} ${rows.length == 1 ? 'student' : 'students'}${term.isEmpty ? '' : ' matching your search'}',
                style: Theme.of(c).textTheme.bodySmall,
              ),
            );
          },
        ),
      ),
    ),
  );
}
