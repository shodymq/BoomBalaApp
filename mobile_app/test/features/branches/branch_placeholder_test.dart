import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/branches/domain/branch_option.dart';

void main() {
  test('production placeholder carries no branch facts', () {
    const b = BranchOptionPlaceholder.unresolved;
    expect(b.name, 'Boom Bala');
    for (final value in [
      b.address,
      b.workingHours,
      b.description,
      b.phone,
      b.whatsAppPhone,
    ]) {
      expect(value, isEmpty);
    }
    expect(b.facilities, isEmpty);
    final all = [b.name, b.shortLabel, ...b.facilities].join(' ').toLowerCase();
    expect(all, isNot(contains('шымкент')));
    expect(all, isNot(contains('кв.м')));
  });
}
