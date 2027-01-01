import 'package:dubois_shop_finance/financial_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('financial amounts split sales and include cash adjustments', () {
    const amounts = FinancialAmounts(
      sales: 800,
      profitRate: .25,
      cashAdded: 40,
      expenses: 15,
    );

    expect(amounts.profit, 200);
    expect(amounts.salesCash, 600);
    expect(amounts.cashChange, 625);
  });
}
