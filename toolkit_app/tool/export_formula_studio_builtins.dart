import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:toolkit_app/data/catalog_definitions.dart';
import 'package:toolkit_app/data/seed_repository.dart';
import 'package:toolkit_app/engine/parametric_system_resolver.dart';
import 'package:toolkit_app/models/app_models.dart';

String _resolveDimMode(PatternCardDef pat) {
  if (pat.tableMode == InputTableMode.cornerW1W2 ||
      pat.auxType == AuxDimensionType.secondWidthW2) {
    return 'CORNER_W1W2';
  }
  if (pat.tableMode == InputTableMode.smartPlus90FourCol ||
      pat.auxType == AuxDimensionType.refHeightH1 ||
      pat.auxType == AuxDimensionType.transomHeightHt) {
    return 'WH_H1';
  }
  return 'WH';
}

Map<String, dynamic> _serializeTable(VerifiedFormulaTable tbl) {
  return {
    'cuts': tbl.cuts.map((c) {
      final m = <String, dynamic>{
        'section': c.section,
        'code': c.code,
        'name': c.name,
        'stockMm': c.stockMm,
        'qty': c.qty,
        'qtyText': c.qtyText,
        if (c.qtyFormula != null && c.qtyFormula!.trim().isNotEmpty)
          'qtyFormula': c.qtyFormula!.trim(),
        'angle': c.angle,
        'formula': c.formula,
        if (c.imageUrl != null && c.imageUrl!.trim().isNotEmpty)
          'imageUrl': c.imageUrl!.trim(),
      };
      return m;
    }).toList(),
    'glasses': tbl.glasses.map((g) {
      return <String, dynamic>{
        'name': g.name,
        'qty': g.qty,
        'qtyText': g.qtyText,
        if (g.qtyFormula != null && g.qtyFormula!.trim().isNotEmpty)
          'qtyFormula': g.qtyFormula!.trim(),
        'siteCut': g.siteCut,
        'wFormula': g.wFormula,
        'hFormula': g.hFormula,
      };
    }).toList(),
    'hardware': tbl.hardware.map((h) {
      return <String, dynamic>{
        'code': h.code,
        'name': h.name,
        'qtyText': h.qtyText,
        if (h.imageUrl != null && h.imageUrl!.trim().isNotEmpty)
          'imageUrl': h.imageUrl!.trim(),
      };
    }).toList(),
  };
}

void main() {
  test('Export synced formula-studio-builtins.json from ParametricSystemResolver', () async {
    await SeedRepository.instance.ensureLoaded(testAssetsDir: 'assets/data');

    final patternsOut = <Map<String, dynamic>>[];
    final tablesOut = <String, Map<String, dynamic>>{};
    final tableRefBySignature = <String, String>{};

    void emitPattern({
      required CategoryDef cat,
      required String brandId,
      required String brandTitle,
      required String priceBrandKey,
      required String systemTitle,
      required PatternCardDef pat,
    }) {
      if (!pat.enabled) return;
      final defaultOpts = <String, String>{
        for (final g in pat.optionGroups) g.id: g.defaultValue,
      };
      final resolved = ParametricSystemResolver.resolveFormulaTable(
        pattern: pat,
        selectedOptions: defaultOpts,
        seed: SeedRepository.instance,
      );
      final serialized = _serializeTable(resolved);
      final sig = jsonEncode(serialized);
      final ref = tableRefBySignature.putIfAbsent(sig, () {
        final nextRef = 't${tablesOut.length}';
        tablesOut[nextRef] = serialized;
        return nextRef;
      });

      patternsOut.add({
        'id': pat.id,
        'categoryId': cat.id,
        'categoryTitle': cat.title,
        'brandId': brandId,
        'brandTitle': brandTitle,
        'priceBrandKey': priceBrandKey,
        'systemTitle': systemTitle,
        'title': pat.title,
        'subtitle': pat.subtitle,
        'dimMode': _resolveDimMode(pat),
        'tableRef': ref,
        'tableKey': resolved.key,
        'tableHeader': resolved.header,
      });
    }

    void walkSubSystem({
      required CategoryDef cat,
      required String brandId,
      required String brandTitle,
      required String priceBrandKey,
      required SubSystemDef sys,
      required String prefixTitle,
    }) {
      if (!sys.enabled) return;
      for (final p in sys.patterns) {
        emitPattern(
          cat: cat,
          brandId: brandId,
          brandTitle: brandTitle,
          priceBrandKey: priceBrandKey,
          systemTitle: prefixTitle,
          pat: p,
        );
      }
      for (final sub in sys.subTabs) {
        walkSubSystem(
          cat: cat,
          brandId: brandId,
          brandTitle: brandTitle,
          priceBrandKey: priceBrandKey,
          sys: sub,
          prefixTitle: '$prefixTitle · ${sub.title}',
        );
      }
    }

    for (final cat in CatalogDefinitions.categories) {
      if (!cat.enabled) continue;
      for (final sys in cat.directSystems) {
        walkSubSystem(
          cat: cat,
          brandId: cat.id,
          brandTitle: cat.title,
          priceBrandKey: cat.id == 'cat1_market' ? 'MARKET' : cat.id.toUpperCase(),
          sys: sys,
          prefixTitle: sys.title,
        );
      }
      for (final b in cat.brands) {
        if (!b.enabled) continue;
        for (final p in b.directPatterns) {
          emitPattern(
            cat: cat,
            brandId: b.id,
            brandTitle: b.title,
            priceBrandKey: b.priceBrandKey,
            systemTitle: b.title,
            pat: p,
          );
        }
        for (final sys in b.systems) {
          walkSubSystem(
            cat: cat,
            brandId: b.id,
            brandTitle: b.title,
            priceBrandKey: b.priceBrandKey,
            sys: sys,
            prefixTitle: sys.title,
          );
        }
      }
    }

    final payload = <String, dynamic>{
      'patternCount': patternsOut.length,
      'uniqueTableCount': tablesOut.length,
      'patterns': patternsOut,
      'tables': tablesOut,
    };

    final outFile = File('../public/data/formula-studio-builtins.json');
    outFile.writeAsBytesSync(utf8.encode(jsonEncode(payload)));
    stdout.writeln(
      'Exported ${patternsOut.length} patterns (${tablesOut.length} unique tables) -> ${outFile.path}',
    );
    expect(patternsOut.length, greaterThanOrEqualTo(700));
  });
}
