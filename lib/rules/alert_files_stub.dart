import 'dart:typed_data';

/// The web keeps warnings only while the page is open.
class AlertFiles {
  AlertFiles(this.dir);
  final String? dir;

  Future<String?> read() async => null;
  Future<void> write(String json) async {}
  Future<bool> save(String name, Uint8List bytes) async => false;
  Future<void> delete(String name) async {}
  String? pathOf(String name) => null;
  Future<int> size() async => 0;
}
