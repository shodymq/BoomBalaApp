import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/config/app_environment.dart';
import 'package:star_kids_mobile/features/children/data/children_api_models.dart';
import 'package:star_kids_mobile/features/children/domain/child.dart';

void main() {
  group('optional gender', () {
    ChildGender parse(Object? g) => ChildDto.fromJson({
          'id': 'c',
          'name': 'Али',
          'birthDate': '2020-05-01',
          if (g != 'omit') 'gender': g,
        }).toDomain().gender;

    test('absent, null and unknown are "not specified", never male', () {
      expect(parse('omit'), ChildGender.unspecified);
      expect(parse(null), ChildGender.unspecified);
      expect(parse('other'), ChildGender.unspecified);
    });
    test('explicit values are kept', () {
      expect(parse('male'), ChildGender.male);
      expect(parse('female'), ChildGender.female);
    });
  });

  group('child consent version in production', () {
    void check(String v, {required bool throws}) {
      void run() => AppEnvironment.validateChildConsentVersion(
          environment: 'production', releaseMode: false, version: v);
      throws ? expect(run, throwsStateError) : run();
    }

    test('placeholder or empty versions are refused', () {
      for (final v in ['', 'v1-pending-legal', '2.0-draft.1', 'TODO']) {
        check(v, throws: true);
      }
    });
    test('an approved version passes',
        () => check('child-2026-12', throws: false));
    test('development is not blocked', () {
      AppEnvironment.validateChildConsentVersion(
          environment: 'development',
          releaseMode: false,
          version: 'v1-pending-legal');
    });
  });

  group('sign-in method guard', () {
    void v(String env, bool social, bool phone) =>
        AppEnvironment.validateSignInMethods(
            environment: env, social: social, phonePassword: phone);
    test('a production build with no sign-in method is refused', () {
      expect(() => v('production', false, false), throwsStateError);
      expect(() => v('staging', false, false), throwsStateError);
    });
    test('Option A (phone+password) and social-only pass; development is free',
        () {
      v('production', false, true);
      v('production', true, false);
      v('development', false, false);
    });
  });
}
