import 'package:flutter/material.dart';
import 'package:file_selector/file_selector.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase.dart';
import '../platform/desktop.dart';

const _bucket = 'menu-images';

/// Depo yolu ya da (toplu yüklemede verilen) http(s) adresi.
String? menuImageUrl(String? path) => path == null || path.isEmpty
    ? null
    : path.startsWith(RegExp(r'https?://', caseSensitive: false))
        ? path
        : supabase.storage.from(_bucket).getPublicUrl(path);

/// Galeriden (ya da kameradan) fotoğraf seçip küçültür ve yükler.
/// Dönen değer depo yolu; vazgeçilirse null.
/// Yol: `business_id/klasör/id-zaman.jpg` (eski önbellek görünmesin diye zamanlı).
Future<String?> pickAndUploadMenuImage({
  required String businessId,
  required String folder,
  required String id,
  ImageSource source = ImageSource.gallery,
}) async {
  // Bilgisayarda (Windows) dosya seçme penceresi; telefonda galeri/kamera.
  final XFile? file = isDesktop
      ? await openFile(acceptedTypeGroups: const [
          XTypeGroup(label: 'Resim', extensions: ['jpg', 'jpeg', 'png', 'webp']),
        ])
      : await ImagePicker().pickImage(source: source, maxWidth: 800, maxHeight: 800, imageQuality: 80);
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  if (bytes.length > 5 * 1024 * 1024) {
    throw Exception('Fotoğraf 5 MB\'tan büyük olamaz');
  }
  final name = file.name.toLowerCase();
  final (ext, type) = name.endsWith('.png')
      ? ('png', 'image/png')
      : name.endsWith('.webp')
          ? ('webp', 'image/webp')
          : ('jpg', 'image/jpeg');
  final path = '$businessId/$folder/$id-${DateTime.now().millisecondsSinceEpoch}.$ext';
  await supabase.storage.from(_bucket).uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(contentType: type),
      );
  return path;
}

Future<void> deleteMenuImage(String? path) async {
  if (path == null || path.isEmpty || path.startsWith('http')) return;
  try {
    await supabase.storage.from(_bucket).remove([path]);
  } catch (_) {
    // Eski dosya silinemezse sorun değil; yeni yol zaten kayıtlı.
  }
}

/// Fotoğraf ya da (yoksa) addan üretilen renkli harf kutusu.
class MenuImage extends StatelessWidget {
  const MenuImage({super.key, required this.path, required this.name, this.fit = BoxFit.cover});

  final String? path;
  final String name;
  final BoxFit fit;

  static const _palette = [
    Color(0xFFE8566C),
    Color(0xFF0E9F9A),
    Color(0xFF2E9E6A),
    Color(0xFF2D6CDF),
    Color(0xFF8B5CF6),
    Color(0xFF0F766E),
    Color(0xFFDB2777),
    Color(0xFF0B7F7B),
  ];

  static String initials(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) {
      final w = words.first;
      return (w.length >= 2 ? w.substring(0, 2) : w).toUpperCase();
    }
    return (words[0][0] + words[1][0]).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final url = menuImageUrl(path);
    final placeholder = _Initials(
      text: initials(name),
      color: _palette[name.codeUnits.fold<int>(0, (a, b) => a + b) % _palette.length],
    );
    if (url == null) return placeholder;
    return Image.network(
      url,
      fit: fit,
      errorBuilder: (_, _, _) => placeholder,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest),
    );
  }
}

class _Initials extends StatelessWidget {
  const _Initials({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color, Color.lerp(color, Colors.black, 0.15)!],
        ),
      ),
      child: Center(
        child: FittedBox(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              text,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 32,
                fontWeight: FontWeight.w700,
                letterSpacing: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
