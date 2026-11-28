import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../core/export.dart';
import '../core/expenses.dart';
import '../core/ist.dart';
import '../core/models.dart';
import '../core/repo.dart';
import '../core/ui.dart';

class AdminExpensesPage extends StatefulWidget {
  final AppStore store;
  const AdminExpensesPage({super.key, required this.store});
  @override
  State<AdminExpensesPage> createState() => _AdminExpensesState();
}

class _AdminExpensesState extends State<AdminExpensesPage> {
  String? empId;
  late DateTime from = DateTime(nowIst().year, nowIst().month, 1), to = nowIst();
  final search = TextEditingController();

  String _k(DateTime d) => dateKeyOf(DateTime(d.year, d.month, d.day));

  Future<void> pick(bool isFrom) async {
    final d = await showDatePicker(context: context, initialDate: isFrom ? from : to, firstDate: DateTime(2020), lastDate: DateTime(2100));
    if (d == null) return;
    setState(() {
      if (isFrom) {
        from = d;
        if (to.isBefore(d)) to = d;
      } else {
        to = d;
        if (from.isAfter(d)) from = d;
      }
    });
  }

  @override
  Widget build(BuildContext c) => StreamBuilder<List<Expense>>(
        stream: ExpenseRepo.all(),
        builder: (c, s) {
          if (s.hasError) return Empty(friendlyError(s.error!), icon: Icons.error_outline);
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final f = _k(from), t = _k(to), q = search.text.trim().toLowerCase();
          final l = s.data!.where((e) {
            if (e.date.compareTo(f) < 0 || e.date.compareTo(t) > 0) return false;
            if (empId != null && e.userId != empId) return false;
            return q.isEmpty || e.title.toLowerCase().contains(q) || e.description.toLowerCase().contains(q) || e.userName.toLowerCase().contains(q);
          }).toList()
            ..sort((a, b) => b.date.compareTo(a.date));
          final total = l.fold<double>(0, (a, e) => a + e.amount);
          ReportTable table() => ReportTable('Expenses $f to $t', ['Date', 'Emp ID', 'Employee', 'Title', 'Description', 'Amount', 'Attachments'],
              [for (final e in l) [e.date, e.empCode, e.userName, e.title, e.description, e.amount.toStringAsFixed(2), '${e.files.length}']]);
          final byEmp = <String, double>{};
          for (final e in l) {
            byEmp[e.userName] = (byEmp[e.userName] ?? 0) + e.amount;
          }
          return PageBody(maxWidth: 1000, children: [
            Wrap(spacing: 10, runSpacing: 10, children: [
              OutlinedButton.icon(onPressed: () => pick(true), icon: const Icon(Icons.event), label: Text('From ${DateFormat('dd MMM yy').format(from)}')),
              OutlinedButton.icon(onPressed: () => pick(false), icon: const Icon(Icons.event), label: Text('To ${DateFormat('dd MMM yy').format(to)}')),
              SizedBox(
                  width: 220,
                  child: DropdownButtonFormField<String?>(
                      initialValue: empId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Employee'),
                      items: [const DropdownMenuItem(value: null, child: Text('All')), for (final e in widget.store.employees) DropdownMenuItem(value: e.id, child: Text(e.fullName, overflow: TextOverflow.ellipsis))],
                      onChanged: (v) => setState(() => empId = v))),
              SizedBox(width: 220, child: TextField(controller: search, decoration: const InputDecoration(labelText: 'Search', prefixIcon: Icon(Icons.search)), onChanged: (_) => setState(() {}))),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: StatCard(Icons.receipt_long, '${l.length} expenses', fmtMoney(total), color: Colors.indigo)),
              const SizedBox(width: 10),
              OutlinedButton.icon(onPressed: l.isEmpty ? null : () => shareCsv(c, table()), icon: const Icon(Icons.download), label: const Text('CSV')),
            ]),
            if (byEmp.length > 1) ...[
              const SectionTitle('By employee'),
              Wrap(spacing: 8, runSpacing: 6, children: [for (final e in byEmp.entries) Badge2('${e.key}: ${fmtMoney(e.value)}', Colors.indigo)]),
            ],
            const SectionTitle('Submitted expenses'),
            if (l.isEmpty) const Card(child: Empty('No expenses for these filters', icon: Icons.receipt_long_outlined)),
            for (final e in l)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        CircleAvatar(radius: 16, child: Text(e.userName.isEmpty ? '?' : e.userName[0].toUpperCase())),
                        const SizedBox(width: 10),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(e.userName, style: const TextStyle(fontWeight: FontWeight.w700)), Text('${e.empCode} · ${fmtDate(e.date)}', style: Theme.of(c).textTheme.bodySmall)])),
                        Text(fmtMoney(e.amount), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                      ]),
                      const Divider(height: 20),
                      Text(e.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                      if (e.description.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(e.description)),
                      Padding(padding: const EdgeInsets.only(top: 4), child: Text('Submitted ${fmtDateTime(e.createdAt)}', style: Theme.of(c).textTheme.bodySmall)),
                      if (e.files.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: AttachmentChips(e)),
                    ]),
                  ),
                ),
              ),
          ]);
        },
      );
}
