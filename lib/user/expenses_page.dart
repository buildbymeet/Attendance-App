import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../core/expenses.dart';
import '../core/ist.dart';
import '../core/repo.dart';
import '../core/ui.dart';

class ExpensesPage extends StatelessWidget {
  final AppStore store;
  const ExpensesPage({super.key, required this.store});

  @override
  Widget build(BuildContext c) => Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => ExpenseForm(store: store))),
          icon: const Icon(Icons.add),
          label: const Text('Add expense'),
        ),
        body: StreamBuilder<List<Expense>>(
          stream: ExpenseRepo.mine(store.me.id),
          builder: (c, s) {
            if (s.hasError) return Empty(friendlyError(s.error!), icon: Icons.error_outline);
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            final l = s.data!;
            final total = l.fold<double>(0, (a, e) => a + e.amount);
            return PageBody(children: [
              Card(
                color: Theme.of(c).colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(children: [
                    const Icon(Icons.receipt_long, size: 28),
                    const SizedBox(width: 12),
                    Expanded(child: Text('${l.length} submitted · only you and the admin can see these', style: Theme.of(c).textTheme.bodySmall)),
                    Text(fmtMoney(total), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  ]),
                ),
              ),
              const SizedBox(height: 12),
              if (l.isEmpty) const Empty('No expenses yet.\nTap "Add expense" to submit one.', icon: Icons.receipt_long_outlined),
              for (final e in l)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text(e.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                          Text(fmtMoney(e.amount), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                        ]),
                        Text(fmtDate(e.date), style: Theme.of(c).textTheme.bodySmall),
                        if (e.description.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(e.description)),
                        if (e.files.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: AttachmentChips(e)),
                      ]),
                    ),
                  ),
                ),
              const SizedBox(height: 70),
            ]);
          },
        ),
      );
}

class ExpenseForm extends StatefulWidget {
  final AppStore store;
  const ExpenseForm({super.key, required this.store});
  @override
  State<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<ExpenseForm> {
  final form = GlobalKey<FormState>();
  final title = TextEditingController(), desc = TextEditingController(), amount = TextEditingController();
  late DateTime date = nowIst();
  final files = <ExpFile>[];
  bool busy = false;

  Future<void> addImage(ImageSource src) async {
    if (files.length >= maxFiles) return toast(context, 'Maximum $maxFiles attachments', error: true);
    try {
      final x = await ImagePicker().pickImage(source: src, maxWidth: 1600, imageQuality: 70);
      if (x == null) return;
      final b = await x.readAsBytes();
      if (b.length > maxFileBytes) { if (mounted) toast(context, 'Image is larger than 3 MB', error: true); return; }
      setState(() => files.add(ExpFile(x.name, 'image', b)));
    } catch (e) {
      if (mounted) toast(context, 'Could not add image: ${friendlyError(e)}', error: true);
    }
  }

  Future<void> addPdf() async {
    if (files.length >= maxFiles) return toast(context, 'Maximum $maxFiles attachments', error: true);
    try {
      const group = XTypeGroup(label: 'PDF', extensions: ['pdf'], mimeTypes: ['application/pdf'], uniformTypeIdentifiers: ['com.adobe.pdf']);
      final f = await openFile(acceptedTypeGroups: const [group]);
      if (f == null) return;
      final b = await f.readAsBytes();
      if (b.length > maxFileBytes) { if (mounted) toast(context, 'PDF is larger than 3 MB', error: true); return; }
      setState(() => files.add(ExpFile(f.name, 'pdf', b)));
    } catch (e) {
      if (mounted) toast(context, 'Could not add PDF: ${friendlyError(e)}', error: true);
    }
  }

  void chooseSource() => showModalBottomSheet(
        context: context,
        builder: (c) => SafeArea(
          child: Wrap(children: [
            ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Take photo'), onTap: () { Navigator.pop(c); addImage(ImageSource.camera); }),
            ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Choose image from gallery'), onTap: () { Navigator.pop(c); addImage(ImageSource.gallery); }),
            ListTile(leading: const Icon(Icons.picture_as_pdf_outlined), title: const Text('Choose PDF'), onTap: () { Navigator.pop(c); addPdf(); }),
          ]),
        ),
      );

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    final ok = await guarded(
        context,
        () => ExpenseRepo.submit(widget.store.me,
            title: title.text.trim(),
            description: desc.text.trim(),
            amount: double.parse(amount.text.trim()),
            date: dateKeyOf(DateTime(date.year, date.month, date.day)),
            files: files),
        ok: 'Expense submitted');
    if (!mounted) return;
    setState(() => busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext c) => Scaffold(
        appBar: AppBar(title: const Text('Add expense')),
        body: PageBody(maxWidth: 560, children: [
          Form(
            key: form,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextFormField(controller: title, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Title *', hintText: 'e.g. Client visit – taxi'), validator: (v) => (v ?? '').trim().length < 2 ? 'Enter a title' : null),
              const SizedBox(height: 12),
              TextFormField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Amount *', prefixText: '₹ '),
                  validator: (v) {
                    final n = double.tryParse((v ?? '').trim());
                    return (n == null || n <= 0 || n > 9999999) ? 'Enter a valid amount' : null;
                  }),
              const SizedBox(height: 12),
              ListTile(
                shape: RoundedRectangleBorder(side: BorderSide(color: Theme.of(c).colorScheme.outline), borderRadius: BorderRadius.circular(12)),
                leading: const Icon(Icons.event),
                title: const Text('Expense date'),
                subtitle: Text(DateFormat('EEE, dd MMM yyyy').format(date)),
                onTap: () async {
                  final n = nowIst();
                  final d = await showDatePicker(context: c, initialDate: date, firstDate: DateTime(n.year - 1), lastDate: DateTime(n.year, n.month, n.day));
                  if (d != null) setState(() => date = d);
                },
              ),
              const SizedBox(height: 12),
              TextFormField(controller: desc, maxLines: 4, maxLength: 1500, decoration: const InputDecoration(labelText: 'Description', alignLabelWithHint: true)),
              const SizedBox(height: 4),
              Text('Attachments (images or PDF, up to $maxFiles files, 3 MB each)', style: Theme.of(c).textTheme.labelLarge),
              const SizedBox(height: 8),
              for (var i = 0; i < files.length; i++)
                Card(
                  child: ListTile(
                    leading: files[i].type == 'image' ? ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.memory(files[i].bytes, width: 44, height: 44, fit: BoxFit.cover)) : const Icon(Icons.picture_as_pdf, color: Colors.red, size: 36),
                    title: Text(files[i].name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(fmtSize(files[i].bytes.length)),
                    trailing: IconButton(icon: const Icon(Icons.close), onPressed: busy ? null : () => setState(() => files.removeAt(i))),
                  ),
                ),
              OutlinedButton.icon(onPressed: busy ? null : chooseSource, icon: const Icon(Icons.attach_file), label: const Text('Add attachment')),
              const SizedBox(height: 20),
              FilledButton.icon(onPressed: busy ? null : submit, icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send), label: Text(busy ? 'Uploading…' : 'Submit expense')),
              const SizedBox(height: 8),
              const Text('Submitted expenses can only be viewed by you and the admin.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
            ]),
          ),
        ]),
      );
}
