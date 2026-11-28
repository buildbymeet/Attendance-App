import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'ist.dart';
import 'models.dart';
import 'repo.dart';
import 'ui.dart';

const maxFileBytes = 3 * 1024 * 1024; // per attachment
const maxFiles = 3;
const _chunkChars = 500000; // base64 chars per Firestore doc (< 1 MiB doc limit)

class ExpAtt {
  final String name, type, fileId;
  final int size, chunks;
  ExpAtt(Map<String, dynamic> m)
      : name = m['name'] ?? 'file',
        type = m['type'] ?? 'image',
        fileId = m['fileId'] ?? '',
        size = (m['size'] ?? 0).toInt(),
        chunks = (m['chunks'] ?? 1).toInt();
  bool get isPdf => type == 'pdf';
}

class Expense {
  final String id, userId, userName, empCode, title, description, date;
  final double amount;
  final List<ExpAtt> files;
  final DateTime? createdAt;
  Expense(this.id, Map<String, dynamic> m)
      : userId = m['userId'] ?? '',
        userName = m['userName'] ?? '',
        empCode = m['empCode'] ?? '',
        title = m['title'] ?? '',
        description = m['description'] ?? '',
        date = m['date'] ?? '',
        amount = (m['amount'] ?? 0).toDouble(),
        files = [for (final f in (m['attachments'] ?? const []) as List) ExpAtt(Map<String, dynamic>.from(f as Map))],
        createdAt = m['createdAt'] is Timestamp ? (m['createdAt'] as Timestamp).toDate() : null;
}

class ExpFile {
  final String name, type; // type: image | pdf
  final Uint8List bytes;
  ExpFile(this.name, this.type, this.bytes);
}

String fmtMoney(double v) => '₹${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2)}';
String fmtSize(int b) => b > 1024 * 1024 ? '${(b / 1048576).toStringAsFixed(1)} MB' : '${(b / 1024).round()} KB';

class ExpenseRepo {
  static Stream<List<Expense>> mine(String uid) => db
      .collection('expenses')
      .where('userId', isEqualTo: uid)
      .snapshots()
      .map((s) => s.docs.map((d) => Expense(d.id, d.data())).toList()..sort((a, b) => b.date != a.date ? b.date.compareTo(a.date) : (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0))));

  /// Admin only (enforced by security rules).
  static Stream<List<Expense>> all() => db
      .collection('expenses')
      .orderBy('createdAt', descending: true)
      .limit(500)
      .snapshots()
      .map((s) => s.docs.map((d) => Expense(d.id, d.data())).toList());

  static Future<void> submit(Emp me,
      {required String title, required String description, required double amount, required String date, required List<ExpFile> files}) async {
    final ref = db.collection('expenses').doc();
    final atts = <Map<String, dynamic>>[];
    for (var k = 0; k < files.length; k++) {
      final f = files[k];
      final b64 = base64Encode(f.bytes);
      final parts = <String>[for (var i = 0; i < b64.length; i += _chunkChars) b64.substring(i, i + _chunkChars > b64.length ? b64.length : i + _chunkChars)];
      final fileId = '${ref.id}_$k';
      for (var i = 0; i < parts.length; i += 8) {
        final b = db.batch();
        for (var j = i; j < parts.length && j < i + 8; j++) {
          b.set(db.doc('expenseFiles/${me.id}_${fileId}_$j'), {'userId': me.id, 'expenseId': ref.id, 'data': parts[j], 'createdAt': serverNow});
        }
        await b.commit();
      }
      atts.add({'name': f.name, 'type': f.type, 'size': f.bytes.length, 'fileId': fileId, 'chunks': parts.length});
    }
    await ref.set({
      'userId': me.id,
      'userName': me.fullName,
      'empCode': me.code,
      'title': title,
      'description': description,
      'amount': amount,
      'date': date,
      'attachments': atts,
      'createdAt': serverNow,
    });
  }

  static Future<Uint8List> fileBytes(String ownerUid, ExpAtt a) async {
    final docs = await Future.wait([for (var i = 0; i < a.chunks; i++) db.doc('expenseFiles/${ownerUid}_${a.fileId}_$i').get()]);
    final sb = StringBuffer();
    for (final d in docs) {
      final v = d.data()?['data'];
      if (v is! String) throw 'Attachment is missing or damaged';
      sb.write(v);
    }
    return base64Decode(sb.toString());
  }
}

/// Opens an attachment: images in a zoomable dialog, PDFs in a viewer page.
Future<void> openAttachment(BuildContext context, String ownerUid, ExpAtt a) async {
  final nav = Navigator.of(context);
  showDialog(context: context, barrierDismissible: false, builder: (_) => const Center(child: CircularProgressIndicator()));
  try {
    final bytes = await ExpenseRepo.fileBytes(ownerUid, a);
    nav.pop();
    if (!context.mounted) return;
    if (a.isPdf) {
      nav.push(MaterialPageRoute(
          builder: (_) => Scaffold(
                appBar: AppBar(title: Text(a.name, overflow: TextOverflow.ellipsis)),
                body: PdfPreview(build: (_) async => bytes, canChangeOrientation: false, canChangePageFormat: false, canDebug: false, pdfFileName: a.name),
              )));
    } else {
      showDialog(
          context: context,
          builder: (_) => Dialog(
                clipBehavior: Clip.antiAlias,
                child: Stack(children: [
                  InteractiveViewer(maxScale: 5, child: Image.memory(bytes, fit: BoxFit.contain)),
                  Positioned(right: 4, top: 4, child: IconButton(icon: const Icon(Icons.close), style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white), onPressed: () => Navigator.pop(context))),
                ]),
              ));
    }
  } catch (e) {
    nav.pop();
    if (context.mounted) toast(context, friendlyError(e), error: true);
  }
}

class AttachmentChips extends StatelessWidget {
  final Expense e;
  const AttachmentChips(this.e, {super.key});
  @override
  Widget build(BuildContext c) => Wrap(spacing: 8, runSpacing: 6, children: [
        for (final a in e.files)
          ActionChip(
            avatar: Icon(a.isPdf ? Icons.picture_as_pdf : Icons.image_outlined, size: 18, color: a.isPdf ? Colors.red : Colors.indigo),
            label: Text('${a.name.length > 22 ? '${a.name.substring(0, 20)}…' : a.name} · ${fmtSize(a.size)}'),
            onPressed: () => openAttachment(c, e.userId, a),
          ),
      ]);
}
