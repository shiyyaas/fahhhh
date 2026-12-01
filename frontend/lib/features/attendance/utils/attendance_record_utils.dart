import '../../timetable/models/timetable_slot.dart';

/// Whether an attendance record belongs to the batch a timetable slot teaches.
///
/// A missing batch reference on either side is treated as a match so older
/// records and unpopulated references remain usable.
bool attendanceRecordBelongsToSlotBatch(
  Map<String, dynamic> record,
  TimetableSlot slot,
) {
  final slotBatchId = slot.batchId?.trim() ?? '';
  if (slotBatchId.isEmpty) return true;

  final batch = record['batch'];
  final recordBatchId = batch is Map
      ? (batch['_id'] ?? batch['id'])?.toString().trim() ?? ''
      : batch?.toString().trim() ?? '';

  return recordBatchId.isEmpty || recordBatchId == slotBatchId;
}
