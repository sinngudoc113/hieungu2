import 'dart:async';

import 'package:flutter/material.dart';

import 'add_transaction_page.dart';
import 'budget_page.dart';
import 'dashboard_page.dart';
import 'group_fund_page.dart';
import 'history_page.dart';
import 'stats_page.dart';
import '../config/api_config.dart';
import '../l10n/app_localizations.dart';
import '../models/monthly_budget.dart';
import '../models/transaction_entry.dart';
import '../services/budget_service.dart';
import '../services/transaction_service.dart';
import '../utils/currency_format.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, this.service});

  final TransactionService? service;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  late final TransactionService _service;
  late final BudgetService _budgetService;
  bool _initialDataLoaded = false;
  bool _budgetWarningScheduled = false;
  bool _budgetWarningShown = false;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? TransactionService.node(baseUrl: apiBaseUrl());
    _budgetService = widget.service == null
        ? BudgetService.node(baseUrl: apiBaseUrl())
        : BudgetService.memory();
    _service.listenable.addListener(_scheduleBudgetWarning);
    _budgetService.listenable.addListener(_scheduleBudgetWarning);
    unawaited(_loadInitialData());
  }

  @override
  void dispose() {
    _service.listenable.removeListener(_scheduleBudgetWarning);
    _budgetService.listenable.removeListener(_scheduleBudgetWarning);
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    await Future.wait([_service.load(), _budgetService.load()]);
    if (!mounted) {
      return;
    }
    _initialDataLoaded = true;
    _scheduleBudgetWarning();
  }

  void _scheduleBudgetWarning() {
    if (!_initialDataLoaded || _budgetWarningShown || _budgetWarningScheduled) {
      return;
    }
    _budgetWarningScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _budgetWarningScheduled = false;
      _showBudgetWarningIfNeeded();
    });
  }

  void _showBudgetWarningIfNeeded() {
    if (!mounted || _budgetWarningShown) {
      return;
    }

    final l10n = AppLocalizations.of(context);
    final currentMonth = currentMonthKey();
    final budgets = _budgetService.listenable.value
        .where((budget) => budget.month == currentMonth && budget.limit > 0)
        .toList();
    if (budgets.isEmpty) {
      return;
    }

    final spending = _buildMonthlySpending(
      _service.listenable.value,
      currentMonth,
    );
    final exceeded =
        budgets
            .map((budget) {
              final spent = budget.category == 'overall'
                  ? spending.values.fold<double>(0, (sum, value) => sum + value)
                  : spending[budget.category] ?? 0;
              return _ExceededBudget(budget: budget, spent: spent);
            })
            .where((item) => item.spent > item.budget.limit)
            .toList()
          ..sort(
            (a, b) =>
                (b.spent / b.budget.limit).compareTo(a.spent / a.budget.limit),
          );

    if (exceeded.isEmpty) {
      return;
    }

    _budgetWarningShown = true;
    final warning = exceeded.first;
    final categoryLabel = _budgetCategoryLabel(l10n, warning.budget.category);
    showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          icon: const Icon(
            Icons.warning_amber_rounded,
            color: Color(0xFFB8335B),
          ),
          title: Text(l10n.budgetExceededTitle),
          content: Text(
            l10n.budgetExceededMessage(
              category: categoryLabel,
              spent: formatCurrency(warning.spent),
              limit: formatCurrency(warning.budget.limit),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.gotIt),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final pages = [
      DashboardPage(
        service: _service,
        budgetService: _budgetService,
        onNavigateToTab: (value) => setState(() => _index = value),
      ),
      AddTransactionPage(service: _service),
      HistoryPage(service: _service),
      BudgetPage(transactionService: _service, budgetService: _budgetService),
      const GroupFundPage(),
      StatsPage(
        service: _service,
        onNavigateHome: () => setState(() => _index = 0),
      ),
    ];

    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: l10n.navHome,
          ),
          NavigationDestination(
            icon: Icon(Icons.add_circle_outline),
            selectedIcon: Icon(Icons.add_circle),
            label: l10n.navAdd,
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: l10n.navHistory,
          ),
          NavigationDestination(
            icon: Icon(Icons.savings_outlined),
            selectedIcon: Icon(Icons.savings),
            label: l10n.navBudget,
          ),
          NavigationDestination(
            icon: Icon(Icons.groups_2_outlined),
            selectedIcon: Icon(Icons.groups_2),
            label: l10n.navGroupFund,
          ),
          NavigationDestination(
            icon: Icon(Icons.stacked_bar_chart_outlined),
            selectedIcon: Icon(Icons.stacked_bar_chart),
            label: l10n.navStats,
          ),
        ],
      ),
    );
  }
}

class _ExceededBudget {
  const _ExceededBudget({required this.budget, required this.spent});

  final MonthlyBudget budget;
  final double spent;
}

Map<String, double> _buildMonthlySpending(
  List<TransactionEntry> transactions,
  String month,
) {
  final totals = <String, double>{};
  for (final item in transactions) {
    final itemMonth =
        '${item.createdAt.year}-${item.createdAt.month.toString().padLeft(2, '0')}';
    if (itemMonth != month || item.type != TransactionType.expense) {
      continue;
    }
    totals.update(
      item.category,
      (value) => value + item.amount,
      ifAbsent: () => item.amount,
    );
  }
  return totals;
}

String _budgetCategoryLabel(AppLocalizations l10n, String category) {
  if (category == 'overall') {
    return l10n.overallBudget;
  }
  return l10n.categoryName(category);
}
