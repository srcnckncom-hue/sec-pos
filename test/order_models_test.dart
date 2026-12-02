import 'package:flutter_test/flutter_test.dart';
import 'package:sec_pos/data/order_models.dart';

OrderLine line({
  int quantity = 3,
  int lineTotal = 7500,
  int paidQuantity = 0,
  int paidAmount = 0,
  String status = 'new',
}) {
  return OrderLine.fromRow({
    'id': 'x',
    'order_id': 'o',
    'name': 'Çay',
    'unit_price_kurus': 2500,
    'quantity': quantity,
    'discount_kurus': 0,
    'is_complimentary': false,
    'status': status,
    'line_total_kurus': lineTotal,
    'paid_quantity': paidQuantity,
    'paid_amount_kurus': paidAmount,
  });
}

void main() {
  test('kısmi adet tutarı oransal', () => expect(line().amountFor(1), 2500));
  test('kalan adetlerin tamamı = kalan tutar', () {
    // 1000 kuruş indirimli 3 çay: 6500. 1 adet ödendi (2167).
    final l = line(lineTotal: 6500, paidQuantity: 1, paidAmount: 2167);
    expect(l.unpaidQuantity, 2);
    expect(l.amountFor(2), 4333);
  });
  test('iptal kalemde ödenecek adet yok', () {
    expect(line(status: 'cancelled').unpaidQuantity, 0);
  });
  test('sıfır adet', () => expect(line().amountFor(0), 0));
}
