import '../../core/api/api_client.dart';
import '../../features/availability/data/api_availability_repository.dart';
import '../../features/v1/data/v1_api_data_source.dart';
import '../../features/v1/home/v1_home_loader.dart';
import '../../features/v1/presentation/pages/v1_birthday_request_page.dart';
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
    selectedBranchId: resolveSelectedBranchId,
  );
}

/// The branch the parent chose. Read at call time, so a branch change is seen on the next load.
String resolveSelectedBranchId() => ServiceRegistry.selectedBranchController.selectedBranchId;

/// Everything the V1 birthday request needs. Production wiring only; no demo data here.
V1RequestDeps resolveV1RequestDeps() {
  return V1RequestDeps(
    branches: ServiceRegistry.branchRepository,
    packages: ServiceRegistry.birthdayPackageRepository,
    children: ServiceRegistry.childrenRepository,
    requests: ServiceRegistry.birthdayRequestRepository,
    profile: ServiceRegistry.profileRepository,
    availability: ApiAvailabilityRepository(
      apiClient: ApiClient(baseUrl: AppEnvironment.apiRootBaseUrl),
    ),
    selectedBranchId: resolveSelectedBranchId,
  );
}

/// The data of the dynamic home. Each block is loaded independently; see V1HomeLoader.
V1HomeLoader resolveV1HomeLoader() {
  return V1HomeLoader(
    tickets: ServiceRegistry.issuedTicketRepository,
    requests: ServiceRegistry.requestHistoryRepository,
    children: ServiceRegistry.childrenRepository,
    news: ServiceRegistry.newsRepository,
    promotions: ServiceRegistry.promotionRepository,
    selectedBranchId: resolveSelectedBranchId,
  );
}
