import 'package:flutter/material.dart';

import '../../../../core/design_system/widgets/sk_card.dart';
import '../../../branches/domain/branch_option.dart';
import 'v1_page_scaffold.dart';

class V1BranchDetailsPage extends StatelessWidget {
  const V1BranchDetailsPage({super.key, required this.branch});

  final BranchOption? branch;

  @override
  Widget build(BuildContext context) {
    final selectedBranch = branch;
    return V1PageScaffold(
      title: 'Филиал',
      body: selectedBranch == null
          ? const Center(child: Text('Филиал не выбран'))
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                SkCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        selectedBranch.name,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 12),
                      Text(selectedBranch.description),
                      const SizedBox(height: 12),
                      Text(selectedBranch.address),
                      const SizedBox(height: 8),
                      Text(selectedBranch.workingHours),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text('Что есть в филиале',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                ...selectedBranch.facilities.map(
                  (facility) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.check_circle_outline_rounded),
                    title: Text(facility),
                  ),
                ),
              ],
            ),
    );
  }
}
