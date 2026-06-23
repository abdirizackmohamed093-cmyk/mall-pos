import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../database/database_provider.dart';
import '../../presentation/providers/cart_provider.dart';

final salesRepositoryProvider = Provider<SalesRepository>((ref) {
  return SalesRepository(ref.read(databaseProvider));
});

class SalesRepository {
  final AppDatabase _db;

  SalesRepository(this._db);

  // ← CHANGE 1: return type void → Future<int>
  Future<int> executeCheckout({
    required int branchId,
    required int cashierId,
    required List<EnhancedCartItem> cartItems,
    required String paymentMethod,
  }) async {
    if (cartItems.isEmpty) {
      throw Exception('Cannot checkout an empty cart.');
    }

    // ← CHANGE 2: capture and return the saleId out of the transaction
    final int saleId = await _db.transaction(() async {
      double totalAmount = 0;

      for (final item in cartItems) {
        final product = await (_db.select(_db.products)
              ..where((p) => p.id.equals(item.product.id)))
            .getSingle();

        if (product.stockQuantity < item.quantity) {
          throw Exception(
            'Insufficient stock for ${product.name}',
          );
        }

        totalAmount += item.product.sellingPrice * item.quantity;
      }

      final saleId = await _db.into(_db.sales).insert(
            SalesCompanion.insert(
              totalAmount: totalAmount,
              branchId: branchId,
              cashierId: cashierId,
            ),
          );

      for (final item in cartItems) {
        await _db.into(_db.saleItems).insert(
              SaleItemsCompanion.insert(
                saleId: saleId,
                productId: item.product.id,
                quantity: item.quantity,
                priceAtSale: item.product.sellingPrice,
              ),
            );

        final product = await (_db.select(_db.products)
              ..where((p) => p.id.equals(item.product.id)))
            .getSingle();

        final updatedStock = product.stockQuantity - item.quantity;

        await (_db.update(_db.products)
              ..where((p) => p.id.equals(item.product.id)))
            .write(
          ProductsCompanion(
            stockQuantity: Value(updatedStock),
          ),
        );
      }

      return saleId; // ← transaction returns saleId to the outer scope
    });

    return saleId; // ← method returns saleId to pos_screen.dart
  }

  Future<List<Sale>> getRecentSales({int limit = 20}) {
    return (_db.select(_db.sales)
          ..orderBy([(s) => OrderingTerm.desc(s.timestamp)])
          ..limit(limit))
        .get();
  }
}