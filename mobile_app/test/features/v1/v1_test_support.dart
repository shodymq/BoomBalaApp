import 'dart:async';

import 'package:star_kids_mobile/features/birthdays/domain/birthday_package.dart';
import 'package:star_kids_mobile/features/branches/domain/branch_option.dart';
import 'package:star_kids_mobile/features/promotions/domain/promotion_offer.dart';
import 'package:star_kids_mobile/features/v1/data/v1_data_source.dart';

class FakeV1DataSource implements V1DataSource {
  FakeV1DataSource({
    Future<V1HomeData> Function()? home,
    Future<List<BirthdayPackage>> Function()? birthdayPackages,
    Future<List<PromotionOffer>> Function()? promotions,
    Future<List<BranchOption>> Function()? branches,
    Future<V1ProfileData?> Function()? profile,
  })  : _home = home,
        _birthdayPackages = birthdayPackages,
        _promotions = promotions,
        _branches = branches,
        _profile = profile;

  final Future<V1HomeData> Function()? _home;
  final Future<List<BirthdayPackage>> Function()? _birthdayPackages;
  final Future<List<PromotionOffer>> Function()? _promotions;
  final Future<List<BranchOption>> Function()? _branches;
  final Future<V1ProfileData?> Function()? _profile;

  @override
  Future<V1HomeData> loadHome() =>
      _home?.call() ??
      Future.value(const V1HomeData(events: [], promotions: []));

  @override
  Future<List<BirthdayPackage>> loadBirthdayPackages() =>
      _birthdayPackages?.call() ?? Future.value(const <BirthdayPackage>[]);

  @override
  Future<List<PromotionOffer>> loadPromotions() =>
      _promotions?.call() ?? Future.value(const <PromotionOffer>[]);

  @override
  Future<List<BranchOption>> loadBranches() =>
      _branches?.call() ?? Future.value(const <BranchOption>[]);

  @override
  Future<V1ProfileData?> loadProfile() =>
      _profile?.call() ?? Future.value(null);
}

Completer<T> pending<T>() => Completer<T>();
