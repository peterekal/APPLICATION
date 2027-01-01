class FinancialAmounts {
  const FinancialAmounts({
    required this.sales,
    required this.profitRate,
    required this.cashAdded,
    required this.expenses,
  });

  final double sales;
  final double profitRate;
  final double cashAdded;
  final double expenses;

  double get profit => sales * profitRate;
  double get salesCash => sales - profit;
  double get cashChange => salesCash + cashAdded - expenses;
}
