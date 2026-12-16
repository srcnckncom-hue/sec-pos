// Veritabanı satırlarının uygulamadaki karşılıkları.
// Alan adları supabase/migrations/..._init.sql ile aynıdır.

typedef DbRow = Map<String, dynamic>;

int _int(Object? value) => (value as num?)?.toInt() ?? 0;
String _str(Object? value) => value as String? ?? '';

enum StaffRole {
  owner('Patron'),
  cashier('Kasa'),
  waiter('Garson'),
  kitchen('Mutfak / Bar');

  const StaffRole(this.label);

  final String label;

  static StaffRole parse(Object? value) =>
      StaffRole.values.firstWhere((r) => r.name == value, orElse: () => StaffRole.waiter);
}

enum Station {
  kitchen('Mutfak'),
  bar('Bar');

  const Station(this.label);

  final String label;

  static Station parse(Object? value) =>
      Station.values.firstWhere((s) => s.name == value, orElse: () => Station.kitchen);
}

enum PaymentKind {
  cash('Nakit'),
  card('Kart'),
  account('Cari'),
  other('Diğer');

  const PaymentKind(this.label);

  final String label;

  static PaymentKind parse(Object? value) =>
      PaymentKind.values.firstWhere((k) => k.name == value, orElse: () => PaymentKind.other);
}

/// Giriş yapan personel ve işletmesi.
class StaffSession {
  const StaffSession({
    required this.staffId,
    required this.businessId,
    required this.businessCode,
    required this.businessName,
    required this.username,
    required this.fullName,
    required this.role,
  });

  factory StaffSession.fromRow(DbRow row) {
    final business = row['businesses'] as Map<String, dynamic>? ?? const {};
    return StaffSession(
      staffId: _str(row['id']),
      businessId: _str(row['business_id']),
      businessCode: _str(business['code']),
      businessName: _str(business['name']),
      username: _str(row['username']),
      fullName: _str(row['full_name']),
      role: StaffRole.parse(row['role']),
    );
  }

  final String staffId;
  final String businessId;
  final String businessCode;
  final String businessName;
  final String username;
  final String fullName;
  final StaffRole role;

  bool get isOwner => role == StaffRole.owner;
  bool get canTakePayment => role == StaffRole.owner || role == StaffRole.cashier;
  bool get canTakeOrders =>
      role == StaffRole.owner || role == StaffRole.cashier || role == StaffRole.waiter;
}

class StaffMember {
  const StaffMember({
    required this.id,
    required this.username,
    required this.fullName,
    required this.role,
  });

  factory StaffMember.fromRow(DbRow row) => StaffMember(
        id: _str(row['id']),
        username: _str(row['username']),
        fullName: _str(row['full_name']),
        role: StaffRole.parse(row['role']),
      );

  final String id;
  final String username;
  final String fullName;
  final StaffRole role;
}

class Area {
  const Area({required this.id, required this.name, required this.sortOrder});

  factory Area.fromRow(DbRow row) => Area(
        id: _str(row['id']),
        name: _str(row['name']),
        sortOrder: _int(row['sort_order']),
      );

  final String id;
  final String name;
  final int sortOrder;
}

class DiningTable {
  const DiningTable({
    required this.id,
    required this.areaId,
    required this.name,
    required this.seats,
    required this.sortOrder,
    this.qrToken = '',
  });

  factory DiningTable.fromRow(DbRow row) => DiningTable(
        id: _str(row['id']),
        areaId: _str(row['area_id']),
        name: _str(row['name']),
        seats: (row['seats'] as num?)?.toInt(),
        sortOrder: _int(row['sort_order']),
        qrToken: _str(row['qr_token']),
      );

  final String id;
  final String areaId;
  final String name;
  final int? seats;
  final int sortOrder;

  /// QR menü / garson çağır için masanın gizli kodu.
  final String qrToken;
}

class MenuCategory {
  const MenuCategory({
    required this.id,
    required this.name,
    required this.station,
    required this.sortOrder,
    this.parentId,
    this.imagePath,
    this.showInQr = true,
  });

  factory MenuCategory.fromRow(DbRow row) => MenuCategory(
        id: _str(row['id']),
        name: _str(row['name']),
        station: Station.parse(row['station']),
        sortOrder: _int(row['sort_order']),
        parentId: row['parent_id'] as String?,
        imagePath: row['image_path'] as String?,
        showInQr: row['show_in_qr'] as bool? ?? true,
      );

  final String id;
  final String name;
  final Station station;
  final int sortOrder;

  /// Alt kategoriyse üst kategorinin id'si.
  final String? parentId;

  /// Fotoğrafın depo yolu (menu-images kovasında).
  final String? imagePath;

  /// QR menüde görünür mü (gizliyse içindekiler de görünmez).
  final bool showInQr;
}

class MenuItem {
  const MenuItem({
    required this.id,
    required this.categoryId,
    required this.name,
    required this.description,
    required this.priceKurus,
    required this.available,
    required this.sortOrder,
    this.imagePath,
    this.isFavorite = false,
    this.trackStock = false,
    this.stockQty = 0,
    this.hotelPriceKurus,
    this.showInQr = true,
  });

  factory MenuItem.fromRow(DbRow row) => MenuItem(
        id: _str(row['id']),
        categoryId: _str(row['category_id']),
        name: _str(row['name']),
        description: row['description'] as String?,
        priceKurus: _int(row['price_kurus']),
        available: row['available'] as bool? ?? true,
        sortOrder: _int(row['sort_order']),
        imagePath: row['image_path'] as String?,
        isFavorite: row['is_favorite'] as bool? ?? false,
        trackStock: row['track_stock'] as bool? ?? false,
        stockQty: _int(row['stock_qty']),
        hotelPriceKurus: (row['hotel_price_kurus'] as num?)?.toInt(),
        showInQr: row['show_in_qr'] as bool? ?? true,
      );

  final String id;
  final String categoryId;
  final String name;
  final String? description;
  final int priceKurus;
  final bool available;
  final int sortOrder;
  final String? imagePath;
  final bool isFavorite;

  /// Stok takibi açıksa kalan adet (eksi olabilir; satış durmaz).
  final bool trackStock;
  final int stockQty;

  /// Otel müşterisine özel fiyat (isteğe bağlı). Null: normal fiyat.
  final int? hotelPriceKurus;

  /// QR menüde görünür mü (kategorisi de görünür olmalı).
  final bool showInQr;
}

class PaymentMethod {
  const PaymentMethod({
    required this.id,
    required this.name,
    required this.kind,
    required this.sortOrder,
  });

  factory PaymentMethod.fromRow(DbRow row) => PaymentMethod(
        id: _str(row['id']),
        name: _str(row['name']),
        kind: PaymentKind.parse(row['kind']),
        sortOrder: _int(row['sort_order']),
      );

  final String id;
  final String name;
  final PaymentKind kind;
  final int sortOrder;
}

class CustomerAccount {
  const CustomerAccount({
    required this.id,
    required this.name,
    required this.phone,
    required this.note,
    required this.balanceKurus,
  });

  factory CustomerAccount.fromRow(DbRow row) => CustomerAccount(
        id: _str(row['id']),
        name: _str(row['name']),
        phone: row['phone'] as String?,
        note: row['note'] as String?,
        balanceKurus: _int(row['balance_kurus']),
      );

  final String id;
  final String name;
  final String? phone;
  final String? note;

  /// Pozitif: müşterinin borcu.
  final int balanceKurus;
}

class AccountEntry {
  const AccountEntry({
    required this.id,
    required this.amountKurus,
    required this.note,
    required this.createdAt,
  });

  factory AccountEntry.fromRow(DbRow row) => AccountEntry(
        id: _str(row['id']),
        amountKurus: _int(row['amount_kurus']),
        note: row['note'] as String?,
        createdAt: DateTime.parse(_str(row['created_at'])).toLocal(),
      );

  final String id;
  final int amountKurus;
  final String? note;
  final DateTime createdAt;
}

/// Açık adisyonun özeti (order_summaries görünümü).
class OrderSummary {
  const OrderSummary({
    required this.id,
    required this.tableId,
    required this.label,
    required this.totalKurus,
    required this.remainingKurus,
    required this.itemCount,
    required this.openedAt,
    this.note,
    this.qrItemCount = 0,
    this.isHotel = false,
  });

  factory OrderSummary.fromRow(DbRow row) => OrderSummary(
        id: _str(row['id']),
        tableId: row['table_id'] as String?,
        label: row['label'] as String?,
        totalKurus: _int(row['total_kurus']),
        remainingKurus: _int(row['remaining_kurus']),
        itemCount: _int(row['item_count']),
        openedAt: DateTime.parse(_str(row['opened_at'])).toLocal(),
        note: row['note'] as String?,
        qrItemCount: _int(row['qr_item_count']),
        isHotel: row['is_hotel'] as bool? ?? false,
      );

  final String id;
  final String? tableId;
  final String? label;
  final int totalKurus;
  final int remainingKurus;
  final int itemCount;
  final DateTime openedAt;
  final String? note;

  /// QR menüden gelen (iptal edilmemiş) ürün adedi.
  final int qrItemCount;

  /// Otel müşterisi adisyonu (otel fiyatları).
  final bool isHotel;
}

/// Masanın bölümüyle birlikte adı: "Bahçe > Masa 4" (bölüm bilinmiyorsa yalnız masa).
String tableLabel(DiningTable table, Map<String, String> areaNames) {
  final area = areaNames[table.areaId];
  return area == null || area.isEmpty ? table.name : '$area > ${table.name}';
}
