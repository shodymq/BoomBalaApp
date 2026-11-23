class BranchOption {
  const BranchOption({
    required this.id,
    required this.name,
    required this.address,
    required this.workingHours,
    required this.description,
    required this.phone,
    required this.whatsAppPhone,
    required this.heroImagePath,
    required this.galleryImagePaths,
    required this.facilities,
    required this.shortLabel,
  });

  final String id;
  final String name;
  final String address;
  final String workingHours;
  final String description;
  final String phone;
  final String whatsAppPhone;
  final String heroImagePath;
  final List<String> galleryImagePaths;
  final List<String> facilities;
  final String shortLabel;
}

extension BranchOptionPlaceholder on BranchOption {
  /// Neutral stand-in shown only until the API answers (production). It carries
  /// no address, hours, phone, area or facility claims: real branch facts come
  /// exclusively from the API. Development builds may use the seed instead.
  static const unresolved = BranchOption(
    id: 'unresolved',
    name: 'Boom Bala',
    address: '',
    workingHours: '',
    description: '',
    phone: '',
    whatsAppPhone: '',
    heroImagePath: 'assets/images/branch_hero.jpg',
    galleryImagePaths: <String>[],
    facilities: <String>[],
    shortLabel: 'Boom Bala',
  );
}

