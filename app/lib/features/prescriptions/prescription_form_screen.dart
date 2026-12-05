import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/optics.dart';
import '../../core/theme.dart';
import '../../data/models/prescription.dart';
import '../../data/photos/photo_sync.dart';
import '../../data/providers.dart';
import '../../data/scan/rx_parser.dart';
import '../../data/scan/text_scanner.dart';
import '../../widgets/common.dart';
import '../../widgets/customer_entry.dart';
import '../../widgets/photos.dart';
import '../../widgets/power_grid.dart';
import '../../widgets/scan_rx.dart';

/// New prescription (optionally for [customerId]) or edit [prescriptionId].
class PrescriptionFormScreen extends ConsumerStatefulWidget {
  const PrescriptionFormScreen({super.key, this.prescriptionId, this.customerId});
  final String? prescriptionId;
  final String? customerId;

  @override
  ConsumerState<PrescriptionFormScreen> createState() => _PrescriptionFormScreenState();
}

class _PrescriptionFormScreenState extends ConsumerState<PrescriptionFormScreen> {
  Prescription? _existing;
  final _entry = CustomerEntryController();

  /// The RX number a new prescription will most likely get, shown in the header.
  String? _nextNo;
  DateTime _date = DateTime.now();
  RxType _type = RxType.spectacle;
  RxSource _source = RxSource.inShop;
  EyePower _right = const EyePower();
  EyePower _left = const EyePower();
  List<String> _photos = [];
  final _ipdD = TextEditingController();
  final _ipdN = TextEditingController();
  final _vaR = TextEditingController();
  final _vaL = TextEditingController();
  final _checkedBy = TextEditingController();
  final _doctor = TextEditingController();
  final _remarks = TextEditingController();
  final _notes = TextEditingController();
  bool _loading = true;
  bool _saving = false;

  /// The last slip scanned, and the boxes it filled that haven't been checked yet.
  RxScan? _scan;
  Set<String> _scanned = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _num(double? v) => v == null ? '' : (v == v.roundToDouble() ? v.toInt().toString() : v.toString());

  Future<void> _load() async {
    final rxRepo = ref.read(prescriptionRepositoryProvider);
    final customers = ref.read(customerRepositoryProvider);
    if (widget.prescriptionId != null) {
      final rx = await rxRepo.get(widget.prescriptionId!);
      if (rx != null) {
        _existing = rx;
        final c = await customers.get(rx.customerId);
        if (c != null) _entry.link(c);
        _date = rx.date;
        _type = rx.type;
        _source = rx.source;
        _right = rx.right;
        _left = rx.left;
        _photos = [...rx.photoPaths];
        _ipdD.text = _num(rx.ipdDistance);
        _ipdN.text = _num(rx.ipdNear);
        _vaR.text = rx.right.va;
        _vaL.text = rx.left.va;
        _checkedBy.text = rx.checkedBy;
        _doctor.text = rx.doctorName;
        _remarks.text = rx.remarks;
        _notes.text = rx.notes;
      }
    } else {
      if (widget.customerId != null) {
        final c = await customers.get(widget.customerId!);
        if (c != null) _entry.link(c);
      }
      _nextNo = await rxRepo.previewNextNumber();
    }
    if (!mounted) return;
    setState(() => _loading = false);
    _initial = _signature();
  }

  /// The form's contents when it opened, to tell whether anything changed since.
  String? _initial;
  String _signature() => jsonEncode({..._draft().toMap(), 'customer': _entry.signature});
  bool _hasChanges() => _initial != null && _signature() != _initial;

  /// The prescription as currently entered (customer fields blank until one is chosen).
  Prescription _draft() {
    final c = _entry.current;
    return (_existing ??
            Prescription(
                id: '', rxNo: '', customerId: c.id, customerName: c.name, customerMobile: c.mobile, date: _date))
        .copyWith(
      customerId: c.id,
      customerName: c.name,
      customerMobile: c.mobile,
      date: _date,
      type: _type,
      source: _source,
      right: _right.copyWith(va: _vaR.text.trim()),
      left: _left.copyWith(va: _vaL.text.trim()),
      ipdDistance: () => double.tryParse(_ipdD.text.trim()),
      ipdNear: () => double.tryParse(_ipdN.text.trim()),
      checkedBy: _checkedBy.text.trim(),
      doctorName: _source == RxSource.doctor ? _doctor.text.trim() : '',
      remarks: _remarks.text.trim(),
      notes: _notes.text.trim(),
      photoPaths: _photos,
    );
  }

  /// Shows [warnings]; true if the person chooses to save anyway.
  Future<bool> _confirmWarnings(List<String> warnings) async {
    final t = context.tokens;
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.warning_amber_rounded, color: t.warning),
        title: const Text('Check these values'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final w in warnings)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.sm),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [const Text('•  '), Expanded(child: Text(w))],
                ),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Go back and fix')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save anyway')),
        ],
      ),
    );
    return save ?? false;
  }

  @override
  void dispose() {
    _entry.dispose();
    for (final c in [_ipdD, _ipdN, _vaR, _vaL, _checkedBy, _doctor, _remarks, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Reads the power from a photo of the slip, attaches the photo and highlights
  /// what it filled for the person to check.
  Future<void> _scanSlip() async {
    final slip = await pickAndScan(context, ref);
    if (slip == null || !mounted) return;
    // The slip is kept with the prescription, like any photo (uploaded to Drive later).
    if (_photos.length < 20) {
      try {
        final stored = await ref.read(photoStoreProvider).store(slip.path);
        setState(() => _photos = [..._photos, stored]);
      } catch (_) {
        // The power can still be used without the photo.
      }
    }
    if (!mounted) return;
    final s = slip.scan;
    if (s.isEmpty) {
      toast(context, 'Couldn’t find the power on this photo. It’s attached; please enter the power by hand.');
      return;
    }
    if (!_right.isEmpty || !_left.isEmpty) {
      final replace = await confirm(
        context,
        title: 'Use the power from the photo?',
        message: 'The values read from the slip replace what you entered in the same boxes.',
        action: 'Use photo',
      );
      if (!replace || !mounted) return;
    }
    Motion.confirm();
    setState(() {
      _right = mergeScan(_right, s, 'right');
      _left = mergeScan(_left, s, 'left');
      if (s.filled.contains('right.va')) _vaR.text = s.right.va;
      if (s.filled.contains('left.va')) _vaL.text = s.left.va;
      if (s.ipdDistance != null) _ipdD.text = _num(s.ipdDistance);
      if (s.ipdNear != null) _ipdN.text = _num(s.ipdNear);
      _scan = s;
      _scanned = {...s.filled};
    });
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, firstDate: DateTime(2015), lastDate: DateTime.now(), initialDate: _date);
    if (d != null) setState(() => _date = DateTime(d.year, d.month, d.day, _date.hour, _date.minute));
  }

  Future<void> _save() async {
    final problem = _entry.problem;
    if (problem != null) {
      toast(context, problem);
      return;
    }
    final draft = _draft();
    if (draft.right.isEmpty && draft.left.isEmpty && _photos.isEmpty) {
      toast(context, 'Enter the power, or attach a photo of the prescription');
      return;
    }
    final warnings = Optics.rxWarnings(
        right: draft.right, left: draft.left, ipdDistance: draft.ipdDistance, ipdNear: draft.ipdNear);
    if (warnings.isNotEmpty && !await _confirmWarnings(warnings)) return;
    if (!mounted) return;
    final customers = ref.read(customerRepositoryProvider);
    if (!await confirmNewCustomer(context, _entry, customers) || !mounted) return;
    setState(() => _saving = true);
    try {
      // A customer typed on this form is created now, then the prescription is filed under them.
      await _entry.saveIfNew(customers);
      final saved = await ref.read(prescriptionRepositoryProvider).save(_draft());
      // New photos are queued for the owner's Google Drive (uploads in the background).
      unawaited(ref.read(photoSyncProvider.notifier).enqueue(saved));
      if (!mounted) return;
      Motion.confirm();
      toast(context, _existing == null ? '${saved.rxNo} saved' : 'Changes saved');
      if (_existing == null) {
        context.pushReplacement('/prescriptions/${saved.id}');
      } else {
        context.pop();
      }
    } catch (e) {
      if (mounted) toast(context, 'Couldn’t save the prescription. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final decimal = [FilteringTextInputFormatter.allow(RegExp(r'^\d{0,2}(\.\d?)?'))];

    final page = PageScaffold(
      title: _existing == null ? 'New prescription' : 'Edit ${_existing!.rxNo}',
      subtitle: _loading ? null : (_existing == null ? formHeader(_nextNo, _date) : formatDate(_date)),
      large: false,
      bottomBar: _loading
          ? null
          : BottomActionBar(
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Save prescription'),
              ),
            ),
      slivers: [
        if (_loading)
          const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator(strokeWidth: 2))))
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            sliver: SliverList.list(
              children: [
                SectionLabel('Customer', top: 0),
                CustomerEntry(
                  controller: _entry,
                  footer: [
                    GroupRow(
                      leading: Icon(Icons.event_outlined, color: t.textSecondary),
                      title: formatDate(_date),
                      subtitle: 'Test date',
                      chevron: true,
                      onTap: _pickDate,
                    ),
                  ],
                ),
                const SectionLabel('Type'),
                Segmented<RxType>(values: RxType.values, selected: _type, label: (v) => v.label, onChanged: (v) => setState(() => _type = v)),
                const SizedBox(height: Space.sm),
                Segmented<RxSource>(
                  values: RxSource.values,
                  selected: _source,
                  label: (v) => v == RxSource.inShop ? 'Tested here' : 'Doctor’s Rx',
                  onChanged: (v) => setState(() => _source = v),
                ),
                AnimatedSize(
                  duration: Motion.medium,
                  curve: Motion.enter,
                  child: _source == RxSource.doctor
                      ? Padding(
                          padding: const EdgeInsets.only(top: Space.md),
                          child: TextField(
                            controller: _doctor,
                            textCapitalization: TextCapitalization.words,
                            inputFormatters: [LengthLimitingTextInputFormatter(100)],
                            decoration: const InputDecoration(labelText: 'Doctor’s name'),
                          ),
                        )
                      : const SizedBox(width: double.infinity),
                ),
                const SectionLabel('Power'),
                if (ref.read(textScannerProvider).available) ...[
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    onPressed: _scanSlip,
                    icon: const Icon(Icons.document_scanner_outlined, size: 20),
                    label: const Text('Scan prescription'),
                  ),
                  const SizedBox(height: Space.md),
                ],
                if (_scan != null && _scanned.isNotEmpty) ...[
                  ScanNote(scan: _scan!),
                  const SizedBox(height: Space.md),
                ],
                Panel(
                  padding: const EdgeInsets.fromLTRB(Space.md, Space.lg, Space.md, Space.xs),
                  child: PowerGridEditor(
                    right: _right,
                    left: _left,
                    highlighted: _scanned,
                    onRightChanged: (p) => setState(() {
                      _scanned = uncheckEdited(_scanned, 'right', _right, p);
                      _right = p;
                    }),
                    onLeftChanged: (p) => setState(() {
                      _scanned = uncheckEdited(_scanned, 'left', _left, p);
                      _left = p;
                    }),
                  ),
                ),
                const SizedBox(height: Space.md),
                Row(
                  children: [
                    Expanded(child: TextField(controller: _vaR, inputFormatters: [LengthLimitingTextInputFormatter(20)], decoration: const InputDecoration(labelText: 'Vision, right', hintText: '6/6'))),
                    const SizedBox(width: Space.md),
                    Expanded(child: TextField(controller: _vaL, inputFormatters: [LengthLimitingTextInputFormatter(20)], decoration: const InputDecoration(labelText: 'Vision, left', hintText: '6/6'))),
                  ],
                ),
                const SizedBox(height: Space.md),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ipdD,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: decimal,
                        style: const TextStyle(fontFeatures: tabular),
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: 'IPD distance',
                          suffixText: 'mm',
                          helperText: Optics.ipdWarning(double.tryParse(_ipdD.text.trim())),
                          helperMaxLines: 2,
                          helperStyle: TextStyle(color: t.warning),
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: TextField(
                        controller: _ipdN,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: decimal,
                        style: const TextStyle(fontFeatures: tabular),
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: 'IPD near',
                          suffixText: 'mm',
                          helperText: Optics.ipdWarning(double.tryParse(_ipdN.text.trim()),
                              near: true, distance: double.tryParse(_ipdD.text.trim())),
                          helperMaxLines: 2,
                          helperStyle: TextStyle(color: t.warning),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Space.md),
                TextField(
                  controller: _checkedBy,
                  textCapitalization: TextCapitalization.words,
                  inputFormatters: [LengthLimitingTextInputFormatter(100)],
                  decoration: const InputDecoration(labelText: 'Checked by'),
                ),
                const SectionLabel('Prescription photo'),
                PhotoStrip(paths: _photos, onChanged: (p) => setState(() => _photos = p)),
                const SectionLabel('Notes'),
                TextField(
                  controller: _remarks,
                  maxLines: 2,
                  maxLength: 500,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Remarks', helperText: 'Shown on the prescription, e.g. blue-cut, constant use'),
                ),
                const SizedBox(height: Space.md),
                TextField(
                  controller: _notes,
                  maxLines: 2,
                  maxLength: 500,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Private notes', helperText: 'Never printed or shared'),
                ),
              ],
            ),
          ),
      ],
    );
    return UnsavedChangesGuard(hasChanges: _hasChanges, child: page);
  }
}
