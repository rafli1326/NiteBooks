import 'package:flutter_test/flutter_test.dart';
import 'package:my_library/providers/library_providers.dart';

void main() {
  group('resolveBookShelf (Option A: level-1 subfolder)', () {
    const scanFolders = [
      '/storage/emulated/0/Books',
      '/storage/emulated/0/Books/Special',
    ];

    test('assigns level-1 subfolder name for direct subfolder file', () {
      expect(
        resolveBookShelf('/storage/emulated/0/Books/Novel/dilan.epub', scanFolders),
        'Novel',
      );
    });

    test('assigns level-1 subfolder name for deeply nested subfolder file', () {
      expect(
        resolveBookShelf(
          '/storage/emulated/0/Books/Komik/One Piece/Vol 01/ch1.cbz',
          scanFolders,
        ),
        'Komik',
      );
    });

    test('prefers longest matching scan folder when nested', () {
      expect(
        resolveBookShelf(
          '/storage/emulated/0/Books/Special/Artbooks/art.pdf',
          scanFolders,
        ),
        'Artbooks',
      );
    });

    test('assigns defaultShelfName for files directly in scan root', () {
      expect(
        resolveBookShelf('/storage/emulated/0/Books/standalone.pdf', scanFolders),
        defaultShelfName,
      );
    });

    test('assigns defaultShelfName for files outside scan folders', () {
      expect(
        resolveBookShelf('/storage/emulated/0/Download/imported.epub', scanFolders),
        defaultShelfName,
      );
    });
  });
}
