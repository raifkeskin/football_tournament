import 'package:supabase_flutter/supabase_flutter.dart';

/// Ekranda gösterilecek hata metni: yetki hatası (42501, RLS) anlaşılır
/// Türkçe; diğer veritabanı hatalarında yalnız sunucunun mesajı (teknik
/// "PostgrestException(…)" kalıbı değil).
String dbErrorText(Object e) {
  if (e is PostgrestException) {
    final m = e.message;
    if (e.code == '42501' ||
        m.contains('permission denied') ||
        m.contains('row-level security')) {
      return 'Bu işlem için yetkiniz yok.';
    }
    return m;
  }
  if (e is StorageException && e.message.contains('row-level security')) {
    return 'Bu işlem için yetkiniz yok.';
  }
  return e.toString();
}
