import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;

class SongMetadata {
  final String filePath;
  final String title;
  final String artist;
  final String album;
  final String year;
  final Uint8List? artwork;

  SongMetadata({
    required this.filePath,
    required this.title,
    required this.artist,
    required this.album,
    required this.year,
    this.artwork,
  });

  String get subtitle {
    final parts = <String>[];
    if (artist.isNotEmpty) parts.add(artist);
    if (album.isNotEmpty) parts.add(album);
    if (year.isNotEmpty) parts.add(year);
    return parts.isEmpty ? 'Unknown Artist' : parts.join(' · ');
  }
}

class Id3Parser {
  static Future<SongMetadata> parse(File file) async {
    final fallbackTitle = p.basenameWithoutExtension(file.path);
    String title = '';
    String artist = '';
    String album = '';
    String year = '';
    Uint8List? artwork;

    try {
      final raf = await file.open(mode: FileMode.read);
      final length = await raf.length();
      if (length > 10) {
        final header = await raf.read(10);
        // Check for "ID3" magic bytes
        if (header[0] == 0x49 && header[1] == 0x44 && header[2] == 0x33) {
          final version = header[3];
          final tagSize = _synchsafeToInt(header.sublist(6, 10));
          final readSize = tagSize < (length - 10) ? tagSize : (length - 10);
          final tagData = await raf.read(readSize);

          int offset = 0;
          while (offset + 10 <= tagData.length) {
            if (tagData[offset] == 0) break;

            String frameId;
            int frameSize;
            int headerLen;

            if (version == 2) {
              if (offset + 6 > tagData.length) break;
              frameId = ascii.decode(tagData.sublist(offset, offset + 3), allowInvalid: true);
              frameSize = (tagData[offset + 3] << 16) | (tagData[offset + 4] << 8) | tagData[offset + 5];
              headerLen = 6;
            } else {
              frameId = ascii.decode(tagData.sublist(offset, offset + 4), allowInvalid: true);
              if (version == 4) {
                frameSize = _synchsafeToInt(tagData.sublist(offset + 4, offset + 8));
              } else {
                frameSize = (tagData[offset + 4] << 24) |
                    (tagData[offset + 5] << 16) |
                    (tagData[offset + 6] << 8) |
                    tagData[offset + 7];
              }
              headerLen = 10;
            }

            if (frameSize <= 0 || offset + headerLen + frameSize > tagData.length) {
              break;
            }

            final content = tagData.sublist(offset + headerLen, offset + headerLen + frameSize);

            if (frameId == 'TIT2' || frameId == 'TT2') {
              title = _decodeTextFrame(content);
            } else if (frameId == 'TPE1' || frameId == 'TP1') {
              artist = _decodeTextFrame(content);
            } else if (frameId == 'TALB' || frameId == 'TAL') {
              album = _decodeTextFrame(content);
            } else if (frameId == 'TYER' || frameId == 'TDRC' || frameId == 'TYE') {
              final y = _decodeTextFrame(content);
              if (y.length >= 4) {
                year = y.substring(0, 4);
              } else {
                year = y;
              }
            } else if (frameId == 'APIC' || frameId == 'PIC') {
              artwork ??= _extractApic(content, version == 2);
            }

            offset += headerLen + frameSize;
          }
        }
      }

      // Check ID3v1 at end of file if title or artist is still empty
      if ((title.isEmpty || artist.isEmpty) && length >= 128) {
        await raf.setPosition(length - 128);
        final v1 = await raf.read(128);
        if (v1[0] == 0x54 && v1[1] == 0x41 && v1[2] == 0x47) {
          if (title.isEmpty) title = _cleanString(latin1.decode(v1.sublist(3, 33)));
          if (artist.isEmpty) artist = _cleanString(latin1.decode(v1.sublist(33, 63)));
          if (album.isEmpty) album = _cleanString(latin1.decode(v1.sublist(63, 93)));
          if (year.isEmpty) year = _cleanString(latin1.decode(v1.sublist(93, 97)));
        }
      }
      await raf.close();
    } catch (_) {
      // Fallback gracefully if file has corrupted headers
    }

    return SongMetadata(
      filePath: file.path,
      title: title.trim().isEmpty ? fallbackTitle : title.trim(),
      artist: artist.trim().isEmpty ? 'Unknown Artist' : artist.trim(),
      album: album.trim(),
      year: year.trim(),
      artwork: artwork,
    );
  }

  static int _synchsafeToInt(Uint8List bytes) {
    return ((bytes[0] & 0x7F) << 21) |
        ((bytes[1] & 0x7F) << 14) |
        ((bytes[2] & 0x7F) << 7) |
        (bytes[3] & 0x7F);
  }

  static String _decodeTextFrame(Uint8List bytes) {
    if (bytes.isEmpty) return '';
    final encoding = bytes[0];
    final data = bytes.sublist(1);
    try {
      if (encoding == 0) {
        return _cleanString(latin1.decode(data));
      } else if (encoding == 1 || encoding == 2) {
        return _cleanString(_decodeUtf16(data));
      } else if (encoding == 3) {
        return _cleanString(utf8.decode(data, allowMalformed: true));
      }
    } catch (_) {}
    return _cleanString(utf8.decode(data, allowMalformed: true));
  }

  static String _decodeUtf16(Uint8List bytes) {
    if (bytes.length < 2) return '';
    int start = 0;
    bool bigEndian = true;
    if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
      bigEndian = false;
      start = 2;
    } else if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
      bigEndian = true;
      start = 2;
    }
    final codeUnits = <int>[];
    for (int i = start; i + 1 < bytes.length; i += 2) {
      final unit = bigEndian
          ? (bytes[i] << 8) | bytes[i + 1]
          : (bytes[i + 1] << 8) | bytes[i];
      if (unit == 0) break;
      codeUnits.add(unit);
    }
    return String.fromCharCodes(codeUnits);
  }

  static String _cleanString(String input) {
    return input.replaceAll(RegExp(r'[\x00-\x1F]'), '').trim();
  }

  static Uint8List? _extractApic(Uint8List content, bool isV22) {
    try {
      // Search for JPEG (FF D8 FF) or PNG (89 50 4E 47) magic headers inside the APIC frame
      for (int i = 0; i < content.length - 4; i++) {
        if (content[i] == 0xFF && content[i + 1] == 0xD8 && content[i + 2] == 0xFF) {
          return content.sublist(i);
        }
        if (content[i] == 0x89 &&
            content[i + 1] == 0x50 &&
            content[i + 2] == 0x4E &&
            content[i + 3] == 0x47) {
          return content.sublist(i);
        }
      }
    } catch (_) {}
    return null;
  }
}
