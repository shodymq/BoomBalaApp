import '../../../core/utils/result.dart';
import 'child.dart';

abstract class ChildrenRepository {
  Future<Result<List<Child>>> fetchChildren();

  /// [childConsentVersion]: the parent/guardian consent the user just gave for
  /// this child's data (null only for callers that did not collect it).
  Future<Result<Child>> createChild({
    required String name,
    required DateTime birthDate,
    required ChildGender gender,
    String? childConsentVersion,
  });

  Future<Result<Child>> updateChild({
    required String childId,
    String? name,
    DateTime? birthDate,
    ChildGender? gender,
  });

  Future<Result<void>> deleteChild(String childId);
}
