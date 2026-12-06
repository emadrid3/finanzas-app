import 'dart:convert';
import 'dart:io';

/// Datos de ejemplo (no reales) para las pruebas que corren en CI.
Map<String, dynamic> sampleSeed() =>
    jsonDecode(File('test/fixtures/sample_seed.json').readAsStringSync()) as Map<String, dynamic>;
