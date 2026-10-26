import '../../features/v1/data/v1_api_data_source.dart';
import '../../features/v1/data/v1_data_source.dart';
import '../../features/v1/data/v1_demo_data_source.dart';
import '../config/app_environment.dart';
import '../di/service_registry.dart';

/// The data the V1 screens read. Production (and every release build) gets the real API. Demo data is returned only when
/// `AppEnvironment.demoDataAllowed` is true, i.e. development or test with an explicit flag.
V1DataSource resolveV1DataSource() {
  if (AppEnvironment.demoDataCompiledIn) return const V1DemoDataSource();
  return ApiV1DataSource(
    branches: ServiceRegistry.branchRepository,
    packages: ServiceRegistry.birthdayPackageRepository,
    promotions: ServiceRegistry.promotionRepository,
    news: ServiceRegistry.newsRepository,
    requests: ServiceRegistry.requestHistoryRepository,
    profile: ServiceRegistry.profileRepository,
  );
}
