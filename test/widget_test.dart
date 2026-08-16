import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ttsg/main.dart';

void main() {
  test('splits text into sentence chunks', () {
    final chunks = splitIntoChunks(
      'Hello world. سلام دنیا؟',
      ChunkMode.sentence,
    );

    expect(chunks.map((chunk) => chunk.text), ['Hello world.', 'سلام دنیا؟']);
  });

  test('falls back to default voice when language changes', () {
    final settings = const ReaderSettings().copyWith(
      language: ReaderLanguage.persian,
    );

    expect(settings.voice, 'fa-IR-FaridNeural');
  });

  test('detects text direction from first strong character', () {
    expect(detectTextDirection('سلام دنیا'), TextDirection.rtl);
    expect(detectTextDirection('Hello world'), TextDirection.ltr);
    expect(detectTextDirection('123 سلام'), TextDirection.rtl);
  });
}
