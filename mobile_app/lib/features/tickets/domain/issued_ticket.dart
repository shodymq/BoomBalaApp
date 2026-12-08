class IssuedTicket {
  const IssuedTicket({
    required this.ticketId,
    required this.ticketNumber,
    required this.ticketItemId,
    required this.title,
    required this.branchId,
    required this.branchName,
    required this.visitDate,
    required this.priceTenge,
    required this.status,
    required this.issuedAt,
  });

  final String ticketId;
  final String ticketNumber;
  final String ticketItemId;
  final String title;
  final String branchId;
  final String branchName;
  final DateTime? visitDate;
  final int priceTenge;
  final String status;
  final DateTime issuedAt;

  bool get isIssued => status == 'issued';

  /// Russian and Kazakh labels for the ticket status. Unknown codes fall
  /// back to a neutral label so raw backend values never reach the UI.
  (String, String) get statusLabels => switch (status) {
        'issued' => ('Действует', 'Жарамды'),
        'used' => ('Использован', 'Пайдаланылды'),
        'cancelled' || 'canceled' => ('Отменён', 'Күші жойылды'),
        'refunded' => ('Возвращён', 'Қайтарылды'),
        _ => ('Недействителен', 'Жарамсыз'),
      };
}
