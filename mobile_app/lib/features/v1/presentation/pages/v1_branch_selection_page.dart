import 'package:flutter/material.dart';

import '../../../../app/di/service_registry.dart';
import '../../../../core/design_system/widgets/star_kids_branch_card.dart';
import '../../../branches/domain/branch_option.dart';
import '../../data/v1_data_source.dart';
import '../widgets/v1_state_view.dart';
import 'v1_navigation_arguments.dart';
import 'v1_page_scaffold.dart';

class V1BranchSelectionPage extends StatefulWidget {
  const V1BranchSelectionPage({super.key, required this.source});

  final V1DataSource source;

  @override
  State<V1BranchSelectionPage> createState() => _V1BranchSelectionPageState();
}

class _V1BranchSelectionPageState extends State<V1BranchSelectionPage> {
  late Future<List<BranchOption>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = widget.source.loadBranches();
  }

  @override
  Widget build(BuildContext context) {
    return V1PageScaffold(
      title: 'Филиалы',
      body: FutureBuilder<List<BranchOption>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const V1StateView.loading();
          }
          if (snapshot.hasError) {
            return V1StateView.error(onRetry: () => setState(_reload));
          }
          final branches = snapshot.data ?? const <BranchOption>[];
          if (branches.isEmpty) {
            return const V1StateView.empty(
                message: 'Филиалы пока не добавлены');
          }
          return ListView.separated(
            padding: const EdgeInsets.all(20),
            itemCount: branches.length,
            separatorBuilder: (_, __) => const SizedBox(height: 16),
            itemBuilder: (context, index) {
              final branch = branches[index];
              return StarKidsBranchCard(
                imagePath: branch.heroImagePath,
                title: branch.name,
                address: branch.address,
                workingHours: branch.workingHours,
                tagLabel: branch.shortLabel,
                onTap: () async {
                  // The parent's choice: saved before the details open, so home, offers and the request use it.
                  await ServiceRegistry.selectedBranchController.selectBranch(
                    branch.id,
                    selectedBranch: branch,
                  );
                  if (!context.mounted) return;
                  Navigator.of(context).pushNamed(
                    '/branches/details',
                    arguments: V1BranchDetailsArguments(branch),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
