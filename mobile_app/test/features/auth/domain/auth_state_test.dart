import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_api_models.dart';
import 'package:star_kids_mobile/features/auth/domain/auth_state.dart';

void main() {
  group('AuthState.tryParse', () {
    test('parses every phone status', () {
      for (final status in PhoneStatus.values) {
        final parsed = AuthState.tryParse({
          'phoneStatus': status.name,
          'hasPassword': true,
          'capabilities': {'verifyPhone': true, 'purchaseTickets': false},
        });
        expect(parsed, isNotNull, reason: status.name);
        expect(parsed!.phoneStatus, status);
        expect(parsed.hasPassword, isTrue);
        expect(parsed.capabilities.values['verifyPhone'], isTrue);
        expect(parsed.capabilities.values['purchaseTickets'], isFalse);
      }
    });

    test('returns null for garbage instead of throwing', () {
      for (final raw in <Object?>[
        null,
        'x',
        42,
        <Object?>[],
        <String, Object?>{},
        {'phoneStatus': 'bogus'},
        {'phoneStatus': 7},
        {'hasPassword': true},
      ]) {
        expect(AuthState.tryParse(raw), isNull, reason: '$raw');
      }
    });

    test('is tolerant: missing/odd fields fall back, extras are ignored', () {
      final parsed = AuthState.tryParse({
        'phoneStatus': 'unverified',
        'hasPassword': 'yes',
        'capabilities': {'verifyPhone': true, 'weird': 'x', 3: true},
        'somethingNew': {'a': 1},
      })!;
      expect(parsed.hasPassword, isFalse);
      expect(parsed.capabilities.values, {'verifyPhone': true});

      final noCaps = AuthState.tryParse({'phoneStatus': 'absent'})!;
      expect(noCaps.capabilities.values, isEmpty);
      expect(noCaps.hasPassword, isFalse);
    });

    test('toJson round-trips', () {
      const state = AuthState(
        phoneStatus: PhoneStatus.verified,
        hasPassword: true,
        capabilities: AuthCapabilities({'changePhone': true}),
      );
      expect(AuthState.tryParse(state.toJson()), state);
    });
  });

  group('AuthCapabilities.allows', () {
    test('absent capability answers whenAbsent (older backend)', () {
      const caps = AuthCapabilities({'a': true, 'b': false});
      expect(caps.allows('a', whenAbsent: false), isTrue);
      expect(caps.allows('b', whenAbsent: true), isFalse);
      expect(caps.allows('c', whenAbsent: true), isTrue);
      expect(caps.allows('c', whenAbsent: false), isFalse);
    });

    test('tryParse of non-map is null', () {
      expect(AuthCapabilities.tryParse('x'), isNull);
      expect(AuthCapabilities.tryParse(null), isNull);
    });
  });

  group('TokenResponseDto authState', () {
    Map<String, dynamic> body({Object? authState = _none}) => {
          'access_token': 'a',
          'refresh_token': 'r',
          'token_type': 'bearer',
          'expires_in_seconds': 900,
          'refresh_expires_in_seconds': 3600,
          'user': {'id': 'u1'},
          if (!identical(authState, _none)) 'authState': authState,
        };

    test('tokens stay snake_case, authState is camelCase', () {
      final dto = TokenResponseDto.fromJson(body(authState: {
        'phoneStatus': 'unverified',
        'hasPassword': true,
        'capabilities': {'verifyPhone': true},
      }));
      final session = dto.toDomain(verifiedAt: DateTime(2026, 1, 1));
      expect(session.accessToken, 'a');
      expect(session.authState!.phoneStatus, PhoneStatus.unverified);
      expect(session.user!.id, 'u1');
      expect(session.phone, isNull);
      expect(session.email, isNull);
    });

    test('missing or malformed authState does not break parsing', () {
      expect(TokenResponseDto.fromJson(body()).authState, isNull);
      expect(TokenResponseDto.fromJson(body(authState: 'junk')).authState,
          isNull);
    });
  });
}

const _none = Object();
