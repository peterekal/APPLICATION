import 'package:dubois_shop_finance/financial_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('allocates 25 percent profit and calculates remaining cash', () {
    const amounts = FinancialAmounts(
      sales: 100,
      profitRate: .25,
      cashAdded: 20,
      expenses: 30,
    );

    expect(amounts.profit, 25);
    expect(amounts.salesCash, 75);
    expect(amounts.cashChange, 65);
  });

  test('supports zero sales and cash change below zero', () {
    const amounts = FinancialAmounts(
      sales: 0,
      profitRate: .25,
      cashAdded: 5,
      expenses: 12,
    );

    expect(amounts.profit, 0);
    expect(amounts.salesCash, 0);
    expect(amounts.cashChange, -7);
  });
}
