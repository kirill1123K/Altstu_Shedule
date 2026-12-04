import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class Note {
  String id, text;
  DateTime? due;
  bool done;
  Note(this.id, this.text, {this.due, this.done = false});
  Map<String, dynamic> toJson() =>
      {'i': id, 't': text, 'd': due?.millisecondsSinceEpoch, 'x': done};
  factory Note.fromJson(Map j) => Note(j['i'], j['t'],
      due: j['d'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['d']),
      done: j['x'] == true);
}

class NotesStore {
  static String _k(String subject) => 'notes_${subject.toLowerCase()}';

  static Future<List<Note>> load(String subject) async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString(_k(subject));
    if (s == null) return [];
    try {
      return (jsonDecode(s) as List).map((e) => Note.fromJson(e)).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(String subject, List<Note> l) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_k(subject), jsonEncode(l.map((e) => e.toJson()).toList()));
  }
}
