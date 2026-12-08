import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/supabase/supabase.dart';
import 'scope.dart';
import 'models.dart';

// Okuma sağlayıcıları. Yazma işlemlerinden sonra ilgili sağlayıcı
// ref.invalidate(...) ile yenilenir. RLS her sorguyu işletmeye kısıtlar.

final areasProvider = FutureProvider<List<Area>>((ref) async {
  final businessId = await currentBusinessId(ref);
  final rows = await supabase
      .from('areas')
      .select()
      .eq('business_id', businessId)
      .eq('active', true)
      .eq('is_quick', false)
      .order('sort_order')
      .order('created_at');
  return rows.map(Area.fromRow).toList();
});

final tablesProvider = FutureProvider<List<DiningTable>>((ref) async {
  final businessId = await currentBusinessId(ref);
  final rows = await supabase
      .from('tables')
      .select()
      .eq('business_id', businessId)
      .eq('active', true)
      .eq('is_quick', false)
      .order('sort_order')
      .order('created_at');
  return rows.map(DiningTable.fromRow).toList();
});

final menuCategoriesProvider = FutureProvider<List<MenuCategory>>((ref) async {
  final businessId = await currentBusinessId(ref);
  final rows = await supabase
      .from('menu_categories')
      .select()
      .eq('business_id', businessId)
      .eq('active', true)
      .order('sort_order')
      .order('created_at');
  return rows.map(MenuCategory.fromRow).toList();
});

final menuItemsProvider = FutureProvider<List<MenuItem>>((ref) async {
  final businessId = await currentBusinessId(ref);
  final rows = await supabase
      .from('menu_items')
      .select()
      .eq('business_id', businessId)
      .eq('active', true)
      .order('sort_order')
      .order('name');
  return rows.map(MenuItem.fromRow).toList();
});

final paymentMethodsProvider = FutureProvider<List<PaymentMethod>>((ref) async {
  final businessId = await currentBusinessId(ref);
  final rows = await supabase
      .from('payment_methods')
      .select()
      .eq('business_id', businessId)
      .eq('active', true)
      .order('sort_order')
      .order('created_at');
  return rows.map(PaymentMethod.fromRow).toList();
});

final staffMembersProvider = FutureProvider<List<StaffMember>>((ref) async {
  final businessId = await currentBusinessId(ref);
  final rows = await supabase
      .from('staff')
      .select('id, username, full_name, role')
      .eq('business_id', businessId)
      .eq('active', true)
      .order('full_name');
  return rows.map(StaffMember.fromRow).toList();
});

final customerAccountsProvider = FutureProvider<List<CustomerAccount>>((ref) async {
  final businessId = await currentBusinessId(ref);
  final rows = await supabase
      .from('account_balances')
      .select()
      .eq('business_id', businessId)
      .eq('active', true)
      .order('name');
  return rows.map(CustomerAccount.fromRow).toList();
});

final accountEntriesProvider =
    FutureProvider.family<List<AccountEntry>, String>((ref, accountId) async {
  final businessId = await currentBusinessId(ref);
  final rows = await supabase
      .from('account_entries')
      .select('id, amount_kurus, note, created_at')
      .eq('business_id', businessId)
      .eq('account_id', accountId)
      .order('created_at', ascending: false)
      .limit(100);
  return rows.map(AccountEntry.fromRow).toList();
});

final openOrdersProvider = FutureProvider<List<OrderSummary>>((ref) async {
  final businessId = await currentBusinessId(ref);
  final rows = await supabase
      .from('order_summaries')
      .select('id, table_id, label, note, total_kurus, remaining_kurus, item_count, qr_item_count, is_hotel, opened_at')
      .eq('business_id', businessId)
      .eq('status', 'open')
      .order('opened_at');
  return rows.map(OrderSummary.fromRow).toList();
});
