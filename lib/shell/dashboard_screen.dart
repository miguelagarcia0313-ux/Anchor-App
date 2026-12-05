import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../shared/anchor_module.dart';
import '../modules/finance/finance_module.dart';
import '../modules/fitness/fitness.dart';
import '../modules/health/health_module.dart';
import '../modules/tasks/tasks_module.dart';
import '../modules/nutrition/nutrition_module.dart';
import 'module_preferences.dart';
import 'settings_screen.dart';

/// The dashboard shell — the home screen that hosts whichever modules
/// the user has enabled.
///
/// To add a new module once it's built: add one line to [_allModules].
/// Nothing else on this screen needs to change — that's the whole point
/// of the module contract.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.isDarkMode,
    required this.onDarkModeChanged,
  });

  final bool isDarkMode;
  final ValueChanged<bool> onDarkModeChanged;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late final TasksModule _tasksModule = TasksModule();
  late final HealthModule _healthModule = HealthModule(
    onMedicineSaved: (medicine) => _tasksModule.syncMedicationDoseReminders(
      medicationId: medicine.id,
      medicationName: medicine.name,
      firstDoseHour: medicine.firstDoseHour,
      firstDoseMinute: medicine.firstDoseMinute,
      intervalHours: medicine.intervalHours,
    ),
    onMedicineDeleted: _tasksModule.removeMedicationDoseReminders,
  );

  late final List<AnchorModule> _allModules = [
    _tasksModule,
    _healthModule,
    NutritionModule(),
    FitnessModule(),
    FinanceModule(
      onRecurringBillsChanged: (bills) => _tasksModule.syncBillReminders([
        for (final bill in bills)
          (
            billId: bill.id,
            name: bill.name,
            amount: bill.amount,
            dueOn: bill.nextDueOn,
          ),
      ]),
    ),
    

    ///Add new modules here. The module contract ensures that the dashboard
    ///screen doesn't need to know anything about the module's implementation.
  ];

  Set<String> _enabledModuleIds = {};
  int _selectedTab = 0;
  bool _isLoadingPreferences = true;
  final ModulePreferences _modulePreferences = const ModulePreferences();

  @override
  void initState() {
    super.initState();
    _enabledModuleIds = _allModules.map((module) => module.id).toSet();
    _loadModulePreferences();
  }

  void _toggleModule(String moduleId) {
    setState(() {
      if (_enabledModuleIds.contains(moduleId)) {
        _enabledModuleIds.remove(moduleId);
      } else {
        _enabledModuleIds.add(moduleId);
      }
    });
    _saveModulePreferences();
  }

  Future<void> _loadModulePreferences() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) {
        setState(() => _isLoadingPreferences = false);
      }
      return;
    }

    final allModuleIds = _allModules.map((module) => module.id).toSet();
    final enabledModuleIds = await _modulePreferences.load(
      userId: user.uid,
      defaultModuleIds: allModuleIds,
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _enabledModuleIds = enabledModuleIds;
      _isLoadingPreferences = false;
    });
  }

  Future<void> _saveModulePreferences() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return;
    }
    await _modulePreferences.save(
      userId: user.uid,
      enabledModuleIds: _enabledModuleIds,
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabledModules = _allModules
        .where((module) => _enabledModuleIds.contains(module.id))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(_selectedTab == 0 ? 'Anchor' : 'Settings'),
        actions: [
          IconButton(
            onPressed: FirebaseAuth.instance.signOut,
            icon: const Icon(Icons.logout),
            tooltip: 'Sign out',
          ),
        ],
      ),
      body: _isLoadingPreferences
          ? const Center(child: CircularProgressIndicator())
          : _selectedTab == 0
          ? _DashboardModuleList(modules: enabledModules)
          : SettingsScreen(
              modules: _allModules,
              enabledModuleIds: _enabledModuleIds,
              onModuleChanged: _toggleModule,
              isDarkMode: widget.isDarkMode,
              onDarkModeChanged: widget.onDarkModeChanged,
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedTab,
        onDestinationSelected: (index) {
          setState(() => _selectedTab = index);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'Dashboard',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}

class _DashboardModuleList extends StatelessWidget {
  const _DashboardModuleList({required this.modules});

  final List<AnchorModule> modules;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final greeting = _greetingLabel();

    if (modules.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.dashboard_customize_rounded,
                size: 48,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text('No modules enabled', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(
                'Open Settings to choose the modules you want on your dashboard.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              greeting,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text('Your active modules', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.5,
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  _HeaderStat(
                    label: 'Modules',
                    value: '${modules.length}',
                    icon: Icons.widgets_outlined,
                  ),
                  const SizedBox(width: 10),
                  _HeaderStat(
                    label: 'Overview',
                    value: 'Live',
                    icon: Icons.auto_awesome_outlined,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: GridView.builder(
                padding: EdgeInsets.zero,
                itemCount: modules.length,
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 320,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: 1.1,
                ),
                itemBuilder: (context, index) {
                  final module = modules[index];
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(builder: module.buildDetailView),
                          );
                        },
                        borderRadius: BorderRadius.circular(18),
                        child: module.buildSummaryCard(context),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _greetingLabel() {
    final hour = DateTime.now().hour;
    if (hour < 12) {
      return 'Good morning';
    }
    if (hour < 18) {
      return 'Good afternoon';
    }
    return 'Good evening';
  }
}

class _HeaderStat extends StatelessWidget {
  const _HeaderStat({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              icon,
              size: 16,
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              Text(
                value,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
