import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/passes/domain/pass.dart';
import 'package:star_kids_mobile/features/passes/domain/pass_repository.dart';
import 'package:star_kids_mobile/features/tickets/domain/issued_ticket.dart';
import 'package:star_kids_mobile/features/tickets/domain/issued_ticket_repository.dart';

class LocalIssuedTickets implements IssuedTicketRepository {
  @override
  Future<List<IssuedTicket>> listIssuedTickets() async => const [];

  @override
  Future<IssuedTicket> getIssuedTicket(String ticketId) async =>
      throw StateError('В локальном просмотре нет выданных билетов.');

  @override
  Future<String> getIssuedTicketQrPayload(String ticketId) async =>
      throw StateError('QR недоступен в локальном просмотре.');
}

class LocalPasses implements PassRepository {
  @override
  Future<Result<List<PassPlan>>> listPlans({String? branchId}) async =>
      const Success([]);

  @override
  Future<Result<List<CustomerPass>>> listPasses() async => const Success([]);

  @override
  Future<Result<CustomerPass>> getPass(String passId) async =>
      const Failure('В локальном просмотре нет абонементов.');

  @override
  Future<Result<String>> getPassQrPayload(String passId) async =>
      const Failure('QR недоступен в локальном просмотре.');

  @override
  Future<Result<PassQuote>> quote({
    required String childId,
    required String passPlanId,
    required String branchId,
  }) async =>
      const Failure('Оформление недоступно в локальном просмотре.');

  @override
  Future<Result<PassPaymentStart>> startPayment({
    required String childId,
    required String passPlanId,
    required String branchId,
    required String idempotencyKey,
  }) async =>
      const Failure('Оплата недоступна в локальном просмотре.');
}
