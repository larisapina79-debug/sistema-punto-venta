import 'package:flutter_test/flutter_test.dart';
import 'package:puntoventa/services/sale_service.dart';

void main() {
  group('Pruebas de ventas', () {
    test('Convertir importe con formato monetario', () {
      expect(SaleService.number(r'$1,500.50'), 1500.50);
    });
    test('Convertir cantidades negativas', () {
      expect(SaleService.number('-20'), -20);
    });
    test('Convertir valores vacios', () {
      expect(SaleService.number(null), 0);
      expect(SaleService.number(''), 0);
    });
    test('Redondear importes monetarios', () {
      expect(SaleService.roundMoney(125.456), 125.46);
    });
    test('Aplicar promocion de cantidad fija', () {
      final promotion = {
        'enabled': true,
        'min_quantity': 2,
        'discount_type': 'amount',
        'discount_value': 20
      };
      expect(SaleService.promotionDiscount(promotion, 2, 100), 20);
    });
    test('No aplicar promocion sin cantidad minima', () {
      final promotion = {
        'enabled': true,
        'min_quantity': 2,
        'discount_type': 'amount',
        'discount_value': 20
      };
      expect(SaleService.promotionDiscount(promotion, 1, 100), 0);
    });
    test('No aplicar promociones desactivadas', () {
      final promotion = {
        'enabled': false,
        'min_quantity': 2,
        'discount_type': 'amount',
        'discount_value': 20
      };
      expect(SaleService.promotionDiscount(promotion, 2, 100), 0);
    });
    test('Evitar descuentos superiores al importe', () {
      final promotion = {
        'enabled': true,
        'min_quantity': 2,
        'discount_type': 'amount',
        'discount_value': 300
      };
      expect(SaleService.promotionDiscount(promotion, 2, 100), 200);
    });
  });

  group('Pruebas de roles y sucursales', () {
    test('Identificar rol administrador', () {
      expect(SaleService.roleOf({'role_user': 'Administrador'}),
          'administrador');
    });
    test('Identificar rol supervisor', () {
      expect(SaleService.roleOf({'role_user': 'Supervisor'}),
          'supervisor');
    });
    test('Identificar rol empleado', () {
      expect(SaleService.roleOf({'role_user': 'Empleado'}),
          'empleado');
    });
    test('Identificar sucursales asignadas', () {
      expect(SaleService.branchIds(['sucursal1', 'sucursal2']),
          {'sucursal1', 'sucursal2'});
    });
    test('Evitar sucursales duplicadas', () {
      expect(SaleService.branchIds(['sucursal1', 'sucursal1']),
          {'sucursal1'});
    });
  });

  group('Pruebas de formas de pago', () {
    test('Identificar forma de pago activa', () {
      expect(SaleService.paymentMethodActive({
        'payment_methods_status': true
      }), isTrue);
    });
    test('Identificar forma de pago desactivada', () {
      expect(SaleService.paymentMethodActive({
        'payment_methods_status': false
      }), isFalse);
    });
    test('Identificar forma de pago inexistente', () {
      expect(SaleService.paymentMethodActive(null), isFalse);
    });
  });
}