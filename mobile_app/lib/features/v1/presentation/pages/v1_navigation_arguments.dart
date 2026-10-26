import '../../../birthdays/domain/birthday_package.dart';
import '../../../branches/domain/branch_option.dart';

class V1BranchDetailsArguments {
  const V1BranchDetailsArguments(this.branch);

  final BranchOption branch;
}

class V1BirthdayRequestArguments {
  const V1BirthdayRequestArguments(this.package);

  final BirthdayPackage package;
}
