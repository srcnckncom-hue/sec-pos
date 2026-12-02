import 'package:supabase_flutter/supabase_flutter.dart';

SupabaseClient get supabase => Supabase.instance.client;

/// Sunucudan gelen hatayı kullanıcıya gösterilecek Türkçe metne çevirir.
String errorMessage(Object error) {
  if (error is AuthException) {
    final message = error.message.toLowerCase();
    if (message.contains('invalid login credentials')) {
      return 'İşletme kodu, kullanıcı adı ya da şifre hatalı.';
    }
    if (message.contains('network') || message.contains('socket')) {
      return 'İnternet bağlantısı yok.';
    }
    return error.message;
  }
  if (error is FunctionException) {
    final details = error.details;
    if (details is Map && details['error'] is String) {
      return details['error'] as String;
    }
    return 'Sunucu hatası (${error.status}).';
  }
  if (error is PostgrestException) {
    if (error.code == '42501') return 'Bu işlem için yetkiniz yok.';
    return error.message;
  }
  final text = error.toString();
  if (text.contains('SocketException') || text.contains('Failed host lookup')) {
    return 'İnternet bağlantısı yok.';
  }
  return text;
}

/// Edge function çağrısı; hata varsa [FunctionException] fırlatır.
Future<void> invokeFunction(String name, Map<String, dynamic> body) async {
  await supabase.functions.invoke(name, body: body);
}
