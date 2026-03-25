import 'package:flutter_test/flutter_test.dart';
import 'package:guard_app/main.dart';

void main() {
  test('PurchaseOrder model test', () {
    final po = PurchaseOrder(id: 1, poNumber: 'PO-123');
    expect(po.poNumber, 'PO-123');
    
    final map = po.toMap();
    expect(map['id'], 1);
    expect(map['po_number'], 'PO-123');
    
    final newPo = PurchaseOrder.fromMap(map);
    expect(newPo.id, 1);
    expect(newPo.poNumber, 'PO-123');
  });
}
