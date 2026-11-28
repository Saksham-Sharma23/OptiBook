import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/models/customer.dart';
import '../../data/models/prescription.dart';
import '../../data/photos/photo_sync.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/customer_picker.dart';
import '../../widgets/photos.dart';
import '../../widgets/power_grid.dart';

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
  Customer? _customer;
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
        _customer = await customers.get(rx.customerId);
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
    } else if (widget.customerId != null) {
      _customer = await customers.get(widget.customerId!);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    for (final c in [_ipdD, _ipdN, _vaR, _vaL, _checkedBy, _doctor, _remarks, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _chooseCustomer() async {
    final c = await pickCustomer(context);
    if (c != null) setState(() => _customer = c);
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, firstDate: DateTime(2015), lastDate: DateTime.now(), initialDate: _date);
    if (d != null) setState(() => _date = DateTime(d.year, d.month, d.day, _date.hour, _date.minute));
  }

  Future<void> _save() async {
    if (_customer == null) {
      toast(context, 'Choose a customer first');
      return;
    }
    final right = _right.copyWith(va: _vaR.text.trim());
    final left = _left.copyWith(va: _vaL.text.trim());
    if (right.isEmpty && left.isEmpty && _photos.isEmpty) {
      toast(context, 'Enter the power, or attach a photo of the prescription');
      return;
    }
    setState(() => _saving = true);
    final c = _customer!;
    final draft = (_existing ??
            Prescription(id: '', rxNo: '', customerId: c.id, customerName: c.name, customerMobile: c.mobile, date: _date))
        .copyWith(
      customerId: c.id,
      customerName: c.name,
      customerMobile: c.mobile,
      date: _date,
      type: _type,
      source: _source,
      right: right,
      left: left,
      ipdDistance: () => double.tryParse(_ipdD.text.trim()),
      ipdNear: () => double.tryParse(_ipdN.text.trim()),
      checkedBy: _checkedBy.text.trim(),
      doctorName: _source == RxSource.doctor ? _doctor.text.trim() : '',
      remarks: _remarks.text.trim(),
      notes: _notes.text.trim(),
      photoPaths: _photos,
    );
    final saved = await ref.read(prescriptionRepositoryProvider).save(draft);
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
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final decimal = [FilteringTextInputFormatter.allow(RegExp(r'^\d{0,2}(\.\d?)?'))];
    final c = _customer;

    return PageScaffold(
      title: _existing == null ? 'New prescription' : 'Edit ${_existing!.rxNo}',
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
                Group(
                  children: [
                    c == null
                        ? GroupRow(
                            leading: Icon(Icons.person_search_outlined, color: t.accent),
                            title: 'Choose customer',
                            subtitle: 'Search or add a new one',
                            chevron: true,
                            onTap: _chooseCustomer,
                          )
                        : GroupRow(
                            leading: Avatar(c.initials),
                            title: c.name,
                            subtitle: c.mobile,
                            trailing: Text('Change', style: context.text.labelMedium?.copyWith(color: t.accent)),
                            onTap: _chooseCustomer,
                          ),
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
                Panel(
                  padding: const EdgeInsets.fromLTRB(Space.md, Space.lg, Space.md, Space.xs),
                  child: PowerGridEditor(
                    right: _right,
                    left: _left,
                    onRightChanged: (p) => setState(() => _right = p),
                    onLeftChanged: (p) => setState(() => _left = p),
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
                        decoration: const InputDecoration(labelText: 'IPD distance', suffixText: 'mm'),
                      ),
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: TextField(
                        controller: _ipdN,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: decimal,
                        style: const TextStyle(fontFeatures: tabular),
                        decoration: const InputDecoration(labelText: 'IPD near', suffixText: 'mm'),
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
  }
}
