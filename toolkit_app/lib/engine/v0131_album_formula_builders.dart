import '../models/app_models.dart';
import 'formula_evaluator.dart';

/// Parametric formula builders for the v0.1.31 customer LINE album expansion
/// (ALUFRAME Euro Prime, ALUFRAME Modern Prime, MARKET Sliding/Swing/Framed Auto Door,
/// and Cat 5 Frameless Auto Door VVP/RP).
///
/// Every profile code emitted here is verified to exist in `catalog_prices_seed.json`
/// so 100% of patterns resolve complete non-zero pricing out of the box.
class V0131AlbumFormulaBuilders {
  static VerifiedFormulaTable? tryResolve({
    required String key,
    required PatternCardDef pattern,
    required Map<String, String> selectedOptions,
  }) {
    if (key.startsWith('af_euro_ext:')) {
      return _resolveAluframeExt(
        key: key,
        title: pattern.title,
        isEuro: true,
      );
    }
    if (key.startsWith('af_mp_ext:')) {
      return _resolveAluframeExt(
        key: key,
        title: pattern.title,
        isEuro: false,
      );
    }
    if (key.startsWith('mkt_sld_ext:')) {
      return _resolveMarketSlidingExt(key, pattern.title, selectedOptions);
    }
    if (key.startsWith('mkt_swg_ext:')) {
      return _resolveMarketSwingExt(key, pattern.title);
    }
    if (key.startsWith('mkt_auto:')) {
      return _resolveMarketAutoDoor(key, pattern.title);
    }
    if (key.startsWith('c5_auto:')) {
      return _resolveFramelessAutoDoor(key, pattern.title);
    }
    return null;
  }

  // ===========================================================================
  // 1 & 2. ALUFRAME Euro Prime (A1/A2) & Modern Prime (A3/A5) Extended Builder
  // ===========================================================================
  static VerifiedFormulaTable _resolveAluframeExt({
    required String key,
    required String title,
    required bool isEuro,
  }) {
    final parts = key.split(':');
    final kind = parts.length > 1 ? parts[1] : 'awn';
    final seriesLabel =
        isEuro ? 'ALUFRAME Euro Prime' : 'ALUFRAME Modern Prime';

    // --- A. Awning & Casement (1..5 panels x none/top/bot/tb) ---
    if (kind == 'awn' || kind == 'case') {
      final isAwning = kind == 'awn';
      final cols = (parts.length > 2 ? int.tryParse(parts[2]) : null) ?? 1;
      final tb = parts.length > 3 ? parts[3] : 'none'; // none | top | bot | tb
      final hasTop = tb == 'top' || tb == 'tb';
      final hasBot = tb == 'bot' || tb == 'tb';
      final transRows = (hasTop ? 1 : 0) + (hasBot ? 1 : 0);

      final frameHorizCode = isEuro ? 'A2-002-15' : 'A3-001-12';
      final frameVertCode = isEuro ? 'A2-003-15' : 'A3-002-12';
      final mullionCode = isEuro ? 'A2-006-15' : 'A3-009-12';
      final sashCode = isEuro ? 'A2-010-15' : 'A3-013-12';
      final beadCode = 'A2-012-12';
      final fixBeadCode = 'A1-021-12';

      final sashH = transRows > 0 ? 'H1 - 45' : 'H - 56';
      final sashW = cols > 1 ? '(W - ${56 + (cols - 1) * 44}) / $cols' : 'W - 56';
      final beadH = transRows > 0 ? 'H1 - 175' : 'H - 190';
      final beadW = cols > 1
          ? '(W - ${56 + 134 * cols + (cols - 1) * 44}) / $cols'
          : 'W - 190';
      final glsH = transRows > 0 ? 'H1 - 182' : 'H - 196';
      final glsW = cols > 1
          ? '(W - ${56 + 140 * cols + (cols - 1) * 44}) / $cols'
          : 'W - 196';

      final transH = tb == 'tb' ? '((H - H1) / 2) - 42' : '(H - H1) - 45';
      final transW =
          cols > 1 ? '(W - ${60 + (cols - 1) * 44}) / $cols' : 'W - 60';

      final cuts = <CutPieceSpec>[
        CutPieceSpec(
          section: 'วงกบ',
          code: frameHorizCode,
          name: isEuro
              ? 'กล่องก้าน Hollo ยูโร ไพร์ม (บน-ล่าง)'
              : 'กล่องก้าน Hollo โมเดิร์น ไพร์ม (บน-ล่าง)',
          stockMm: 6400,
          qty: 2,
          qtyText: '2 ชิ้น',
          angle: '45° / 45°',
          formula: 'W',
        ),
        CutPieceSpec(
          section: 'วงกบ',
          code: frameVertCode,
          name: isEuro
              ? 'กล่องก้านบน-ข้าง ยูโร ไพร์ม (ซ้าย-ขวา)'
              : 'กล่องก้านบน-ข้าง โมเดิร์น ไพร์ม (ซ้าย-ขวา)',
          stockMm: 6400,
          qty: 2,
          qtyText: '2 ชิ้น',
          angle: '45° / 45°',
          formula: 'H',
        ),
        if (cols > 1)
          CutPieceSpec(
            section: 'เสาแบ่งช่องและขวางช่องแสง',
            code: mullionCode,
            name: isEuro
                ? 'กล่องก้านสองทางคิ้วนอก ยูโร ไพร์ม (เสาแบ่งตั้ง)'
                : 'กล่องก้านสองทางคิ้วนอก โมเดิร์น ไพร์ม (เสาแบ่งตั้ง)',
            stockMm: 6400,
            qty: cols - 1,
            qtyText: '${cols - 1} ชิ้น',
            angle: '90° / 90°',
            formula: 'H - 50',
          ),
        if (transRows > 0)
          CutPieceSpec(
            section: 'เสาแบ่งช่องและขวางช่องแสง',
            code: mullionCode,
            name: isEuro
                ? 'กล่องก้านสองทางคิ้วนอก ยูโร ไพร์ม (ขวางช่องแสง)'
                : 'กล่องก้านสองทางคิ้วนอก โมเดิร์น ไพร์ม (ขวางช่องแสง)',
            stockMm: 6400,
            qty: transRows * cols,
            qtyText: '${transRows * cols} ชิ้น',
            angle: '90° / 90°',
            formula: transW,
          ),
        CutPieceSpec(
          section: 'กรอบบาน',
          code: sashCode,
          name: isEuro
              ? 'กรอบบานเปิด 78 mm. ยูโร ไพร์ม (แนวตั้ง)'
              : 'กรอบบานเปิด โมเดิร์น ไพร์ม (แนวตั้ง)',
          stockMm: 6400,
          qty: cols * 2,
          qtyText: '${cols * 2} ชิ้น',
          angle: '45° / 45°',
          formula: sashH,
        ),
        CutPieceSpec(
          section: 'กรอบบาน',
          code: sashCode,
          name: isEuro
              ? 'กรอบบานเปิด 78 mm. ยูโร ไพร์ม (แนวนอน)'
              : 'กรอบบานเปิด โมเดิร์น ไพร์ม (แนวนอน)',
          stockMm: 6400,
          qty: cols * 2,
          qtyText: '${cols * 2} ชิ้น',
          angle: '45° / 45°',
          formula: sashW,
        ),
        if (!isAwning && cols >= 2)
          CutPieceSpec(
            section: 'ชนกลาง',
            code: 'A2-016-12',
            name: 'ชนกลางบานเปิด ยูโร ไพร์ม',
            stockMm: 6400,
            qty: (cols / 2).floor(),
            qtyText: '${(cols / 2).floor()} ชิ้น',
            angle: '90° / 90°',
            formula: sashH,
          ),
        CutPieceSpec(
          section: 'คิ้วกระจก',
          code: beadCode,
          name: 'คิ้วโมเดิร์นร่อง 13 mm. (กรอบบาน แนวตั้ง)',
          stockMm: 6400,
          qty: cols * 2,
          qtyText: '${cols * 2} ชิ้น',
          angle: '90° / 90°',
          formula: beadH,
        ),
        CutPieceSpec(
          section: 'คิ้วกระจก',
          code: beadCode,
          name: 'คิ้วโมเดิร์นร่อง 13 mm. (กรอบบาน แนวนอน)',
          stockMm: 6400,
          qty: cols * 2,
          qtyText: '${cols * 2} ชิ้น',
          angle: '90° / 90°',
          formula: beadW,
        ),
        if (transRows > 0) ...[
          CutPieceSpec(
            section: 'คิ้วกระจกช่องแสง',
            code: fixBeadCode,
            name: 'คิ้วกระจกร่อง 13 mm. (ช่องแสง แนวตั้ง)',
            stockMm: 6400,
            qty: cols * transRows * 2,
            qtyText: '${cols * transRows * 2} ชิ้น',
            angle: '90° / 90°',
            formula: transH,
          ),
          CutPieceSpec(
            section: 'คิ้วกระจกช่องแสง',
            code: fixBeadCode,
            name: 'คิ้วกระจกร่อง 13 mm. (ช่องแสง แนวนอน)',
            stockMm: 6400,
            qty: cols * transRows * 2,
            qtyText: '${cols * transRows * 2} ชิ้น',
            angle: '90° / 90°',
            formula: transW,
          ),
        ],
      ];

      final glasses = <GlassPieceSpec>[
        GlassPieceSpec(
          name: isAwning
              ? 'กระจกบานกระทุ้ง ($cols บาน)'
              : 'กระจกบานเปิด ($cols บาน)',
          qty: cols,
          qtyText: '$cols แผ่น',
          siteCut: false,
          wFormula: glsW,
          hFormula: glsH,
        ),
        if (hasTop)
          GlassPieceSpec(
            name: 'กระจกช่องแสงบน ($cols ช่อง)',
            qty: cols,
            qtyText: '$cols แผ่น',
            siteCut: false,
            wFormula: transW,
            hFormula: transH,
          ),
        if (hasBot)
          GlassPieceSpec(
            name: 'กระจกช่องแสงล่าง ($cols ช่อง)',
            qty: cols,
            qtyText: '$cols แผ่น',
            siteCut: false,
            wFormula: transW,
            hFormula: transH,
          ),
      ];

      return VerifiedFormulaTable(
        key: key,
        header: '$seriesLabel | $title',
        cuts: cuts,
        glasses: glasses,
        hardware: [
          HardwareItemSpec(
            code: 'AF-WN-HNG',
            name: isAwning
                ? 'บานพับกระทุ้งสแตนเลส Aluframe'
                : 'บานพับบานเปิดสแตนเลส Aluframe',
            qtyText: '$cols คู่',
          ),
          HardwareItemSpec(
            code: 'AF-WN-HDL',
            name: 'มือจับมัลติล็อก Aluframe',
            qtyText: '$cols ชุด',
          ),
          const HardwareItemSpec(
            code: 'GEN-SIL-01',
            name: 'ซิลิโคนยาแนว / PU',
            qtyText: '1 หลอด',
          ),
        ],
      );
    }

    // --- B. Sliding (2, 3, 4, 6 panels + optional top/bot/tb transom + louver) ---
    if (kind == 'sld') {
      final panels = (parts.length > 2 ? int.tryParse(parts[2]) : null) ?? 2;
      final tb = parts.length > 3 ? parts[3] : 'none';
      final isLouver = parts.length > 4 && parts[4] == 'louver';
      final hasTop = tb == 'top' || tb == 'tb';
      final hasBot = tb == 'bot' || tb == 'tb';
      final transRows = (hasTop ? 1 : 0) + (hasBot ? 1 : 0);
      final is3Track = panels == 3 || panels == 6;
      final moving = panels == 6 ? 4 : (panels == 4 ? 2 : panels);
      final hasCenterMeet = panels == 4 || panels == 6;

      final mainH = transRows > 0 ? 'H1' : 'H';
      final sashH = transRows > 0 ? 'H1 - 74' : 'H - 74';
      final wDed = panels == 6
          ? 276
          : (panels == 4 ? 196 : (panels == 3 ? 156 : 116));
      final transCols = panels == 4 ? 3 : (panels == 2 ? 1 : panels);
      final transH = tb == 'tb' ? '((H - H1) / 2) - 42' : '(H - H1) - 45';
      final transW = transCols > 1
          ? '(W - ${60 + (transCols - 1) * 44}) / $transCols'
          : 'W - 60';

      final cuts = <CutPieceSpec>[
        if (isEuro) ...[
          CutPieceSpec(
            section: 'เฟรมและวงกบ',
            code: is3Track ? 'A1-002-15' : 'A1-005-15',
            name: is3Track
                ? 'เฟรมบน 3 ราง ยูโร ไพร์ม'
                : 'เฟรม 2 ราง ยูโร ไพร์ม (บน)',
            stockMm: 6400,
            qty: 1,
            qtyText: '1 ชิ้น',
            angle: '90° / 90°',
            formula: 'W',
          ),
          CutPieceSpec(
            section: 'เฟรมและวงกบ',
            code: is3Track ? 'A1-001-15' : 'A1-006-15',
            name: is3Track
                ? 'เฟรมล่าง 3 ราง ยูโร ไพร์ม'
                : 'เฟรมล่างภายใน ยูโร ไพร์ม',
            stockMm: 6400,
            qty: 1,
            qtyText: '1 ชิ้น',
            angle: '90° / 90°',
            formula: 'W',
          ),
          CutPieceSpec(
            section: 'เฟรมและวงกบ',
            code: is3Track ? 'A1-007-15' : 'A1-008-15',
            name: is3Track
                ? 'เฟรมข้าง 3 ราง ยูโร ไพร์ม'
                : 'เฟรมข้าง 2 ราง ยูโร ไพร์ม',
            stockMm: 6400,
            qty: 2,
            qtyText: '2 ชิ้น',
            angle: '90° / 90°',
            formula: '$mainH - 50',
          ),
          CutPieceSpec(
            section: 'กรอบบาน',
            code: 'A1-009-15',
            name: 'เสากุญแจ 77 ยูโร ไพร์ม (แนวตั้ง)',
            stockMm: 6400,
            qty: panels * 2,
            qtyText: '${panels * 2} ชิ้น',
            angle: '45° / 45°',
            formula: sashH,
          ),
          CutPieceSpec(
            section: 'กรอบบาน',
            code: 'A1-009-15',
            name: 'เสากุญแจ 77 ยูโร ไพร์ม (ขวางบน-ล่าง)',
            stockMm: 6400,
            qty: panels * 2,
            qtyText: '${panels * 2} ชิ้น',
            angle: '45° / 45°',
            formula: '(W - $wDed) / $panels',
          ),
          CutPieceSpec(
            section: 'ตบเกี่ยวและชนกลาง',
            code: is3Track ? 'A1-012-14' : 'A1-011-14R',
            name: is3Track
                ? 'ตบเกี่ยวสองทาง 77 ยูโร ไพร์ม'
                : 'ตบเกี่ยวทางเดียว 77 ยูโร ไพร์ม',
            stockMm: 6400,
            qty: panels == 6 ? 8 : (panels >= 3 ? 4 : 2),
            qtyText: '${panels == 6 ? 8 : (panels >= 3 ? 4 : 2)} ชิ้น',
            angle: '90° / 90°',
            formula: sashH,
          ),
          if (hasCenterMeet)
            CutPieceSpec(
              section: 'ตบเกี่ยวและชนกลาง',
              code: 'A1-015-15R',
              name: 'ชนกลางบานเลื่อน ยูโร ไพร์ม',
              stockMm: 6400,
              qty: 1,
              qtyText: '1 ชิ้น',
              angle: '90° / 90°',
              formula: sashH,
            ),
          CutPieceSpec(
            section: 'รางล้อและอุปกรณ์เส้น',
            code: 'A1-024-17',
            name: 'ตบรางล้อ ยูโร ไพร์ม',
            stockMm: 6400,
            qty: is3Track ? 3 : 2,
            qtyText: '${is3Track ? 3 : 2} ชิ้น',
            angle: '90° / 90°',
            formula: 'W - 40',
          ),
          const CutPieceSpec(
            section: 'รางล้อและอุปกรณ์เส้น',
            code: 'A1-026-15',
            name: 'ตบปิดราง ยูโร ไพร์ม',
            stockMm: 6400,
            qty: 2,
            qtyText: '2 ชิ้น',
            angle: '90° / 90°',
            formula: 'W - 40',
          ),
          const CutPieceSpec(
            section: 'รางล้อและอุปกรณ์เส้น',
            code: 'A1-027-15',
            name: 'คิ้วบังฝน ยูโร ไพร์ม',
            stockMm: 6400,
            qty: 1,
            qtyText: '1 ชิ้น',
            angle: '90° / 90°',
            formula: 'W',
          ),
          CutPieceSpec(
            section: 'รางล้อและอุปกรณ์เส้น',
            code: 'A1-028-15',
            name: 'ยูรับล็อคเฟรมข้าง ยูโร ไพร์ม',
            stockMm: 6400,
            qty: 2,
            qtyText: '2 ชิ้น',
            angle: '90° / 90°',
            formula: sashH,
          ),
          if (isLouver)
            CutPieceSpec(
              section: 'ซอยกลาง / ลูกฟักทึบ',
              code: 'A1-029-15',
              name: 'ซอยกลางบานเลื่อน ยูโร ไพร์ม (แบ่งแผงทึบ)',
              stockMm: 6400,
              qty: panels * 3,
              qtyText: '${panels * 3} ชิ้น',
              angle: '90° / 90°',
              formula: '(W - ${wDed + 120}) / $panels',
            ),
        ] else ...[
          const CutPieceSpec(
            section: 'เฟรมและวงกบ',
            code: 'A5-001-12',
            name: 'เฟรมบน โมเดิร์น ไพร์ม',
            stockMm: 6400,
            qty: 1,
            qtyText: '1 ชิ้น',
            angle: '90° / 90°',
            formula: 'W',
          ),
          const CutPieceSpec(
            section: 'เฟรมและวงกบ',
            code: 'A5-003-12',
            name: 'เฟรมล่าง โมเดิร์น ไพร์ม',
            stockMm: 6400,
            qty: 1,
            qtyText: '1 ชิ้น',
            angle: '90° / 90°',
            formula: 'W',
          ),
          CutPieceSpec(
            section: 'เฟรมและวงกบ',
            code: 'A5-004-12',
            name: 'เฟรมข้าง 101.6 mm. โมเดิร์น ไพร์ม',
            stockMm: 6400,
            qty: 2,
            qtyText: '2 ชิ้น',
            angle: '90° / 90°',
            formula: '$mainH - 50',
          ),
          CutPieceSpec(
            section: 'กรอบบาน',
            code: 'A5-007-12',
            name: 'เสากุญแจ โมเดิร์น ไพร์ม',
            stockMm: 6400,
            qty: panels * 2,
            qtyText: '${panels * 2} ชิ้น',
            angle: '90° / 90°',
            formula: sashH,
          ),
          CutPieceSpec(
            section: 'กรอบบาน',
            code: 'A5-005-12',
            name: 'ขวางบน โมเดิร์น ไพร์ม',
            stockMm: 6400,
            qty: panels,
            qtyText: '$panels ชิ้น',
            angle: '90° / 90°',
            formula: '(W - $wDed) / $panels',
          ),
          CutPieceSpec(
            section: 'กรอบบาน',
            code: 'A5-006-12',
            name: 'ขวางบน-ล่าง โมเดิร์น ไพร์ม',
            stockMm: 6400,
            qty: panels,
            qtyText: '$panels ชิ้น',
            angle: '90° / 90°',
            formula: '(W - $wDed) / $panels',
          ),
          CutPieceSpec(
            section: 'ตบเกี่ยวและชนกลาง',
            code: panels >= 4 ? 'A5-009-11' : 'A5-008-11R',
            name: panels >= 4
                ? 'ตบเกี่ยวสองทาง โมเดิร์น ไพร์ม'
                : 'ตบเกี่ยวทางเดียว โมเดิร์น ไพร์ม',
            stockMm: 6400,
            qty: panels == 6 ? 8 : (panels >= 3 ? 4 : 2),
            qtyText: '${panels == 6 ? 8 : (panels >= 3 ? 4 : 2)} ชิ้น',
            angle: '90° / 90°',
            formula: sashH,
          ),
          if (hasCenterMeet)
            CutPieceSpec(
              section: 'ตบเกี่ยวและชนกลาง',
              code: 'A5-011-12R',
              name: 'ชนกลาง โมเดิร์น ไพร์ม',
              stockMm: 6400,
              qty: 1,
              qtyText: '1 ชิ้น',
              angle: '90° / 90°',
              formula: sashH,
            ),
          CutPieceSpec(
            section: 'ตบปิดและยูรับล็อค',
            code: 'A5-010-10',
            name: 'ยูรับล็อค โมเดิร์น ไพร์ม',
            stockMm: 6400,
            qty: 2,
            qtyText: '2 ชิ้น',
            angle: '90° / 90°',
            formula: sashH,
          ),
          const CutPieceSpec(
            section: 'ตบปิดและยูรับล็อค',
            code: 'A5-012-11',
            name: 'ตบธรณี โมเดิร์น ไพร์ม',
            stockMm: 6400,
            qty: 1,
            qtyText: '1 ชิ้น',
            angle: '90° / 90°',
            formula: 'W - 50',
          ),
          if (isLouver)
            CutPieceSpec(
              section: 'ซอยกลาง / ลูกฟักทึบ',
              code: 'A1-029-15',
              name: 'ซอยกลางบานเลื่อน (แบ่งแผงทึบลายไม้)',
              stockMm: 6400,
              qty: panels * 3,
              qtyText: '${panels * 3} ชิ้น',
              angle: '90° / 90°',
              formula: '(W - ${wDed + 120}) / $panels',
            ),
        ],
        if (transRows > 0) ...[
          CutPieceSpec(
            section: 'กรอบช่องแสงบน/ล่าง',
            code: isEuro ? 'A2-002-15' : 'A3-001-12',
            name: 'กล่องก้าน Hollo ช่องแสง (แนวนอน)',
            stockMm: 6400,
            qty: transRows * 2,
            qtyText: '${transRows * 2} ชิ้น',
            angle: '90° / 90°',
            formula: 'W',
          ),
          CutPieceSpec(
            section: 'กรอบช่องแสงบน/ล่าง',
            code: isEuro ? 'A2-006-15' : 'A3-009-12',
            name: 'กล่องก้านสองทาง เสาข้างและแบ่งช่องแสง',
            stockMm: 6400,
            qty: (transCols + 1) * transRows,
            qtyText: '${(transCols + 1) * transRows} ชิ้น',
            angle: '90° / 90°',
            formula: transH,
          ),
          CutPieceSpec(
            section: 'คิ้วกระจกช่องแสง',
            code: 'A1-030-15',
            name: 'คิ้วเสริมช่องแสง ยูโร/โมเดิร์น (แนวนอน)',
            stockMm: 6400,
            qty: transCols * transRows * 2,
            qtyText: '${transCols * transRows * 2} ชิ้น',
            angle: '90° / 90°',
            formula: transW,
          ),
          CutPieceSpec(
            section: 'คิ้วกระจกช่องแสง',
            code: 'A1-030-15',
            name: 'คิ้วเสริมช่องแสง ยูโร/โมเดิร์น (แนวตั้ง)',
            stockMm: 6400,
            qty: transCols * transRows * 2,
            qtyText: '${transCols * transRows * 2} ชิ้น',
            angle: '90° / 90°',
            formula: transH,
          ),
        ],
      ];

      final glasses = <GlassPieceSpec>[
        if (!isLouver)
          GlassPieceSpec(
            name: 'กระจกบานเลื่อน ($panels บาน)',
            qty: panels,
            qtyText: '$panels แผ่น',
            siteCut: false,
            wFormula: '(W - ${wDed + 24 * panels}) / $panels',
            hFormula: transRows > 0 ? 'H1 - 180' : 'H - 180',
          ),
        if (hasTop)
          GlassPieceSpec(
            name: 'กระจกช่องแสงบน ($transCols ช่อง)',
            qty: transCols,
            qtyText: '$transCols แผ่น',
            siteCut: false,
            wFormula: transW,
            hFormula: transH,
          ),
        if (hasBot)
          GlassPieceSpec(
            name: 'กระจกช่องแสงล่าง ($transCols ช่อง)',
            qty: transCols,
            qtyText: '$transCols แผ่น',
            siteCut: false,
            wFormula: transW,
            hFormula: transH,
          ),
      ];

      return VerifiedFormulaTable(
        key: key,
        header: '$seriesLabel | $title',
        cuts: cuts,
        glasses: glasses,
        hardware: [
          HardwareItemSpec(
            code: 'AF-SL-RLR',
            name: 'ล้อตลับบานเลื่อน Aluframe',
            qtyText: '${moving * 2} ตัว',
          ),
          HardwareItemSpec(
            code: 'AF-SL-MPL',
            name: 'มือจับล็อกมัลติพอยท์ Aluframe',
            qtyText: hasCenterMeet ? '1 ชุด' : '2 ชุด',
          ),
          if (hasCenterMeet)
            const HardwareItemSpec(
              code: 'AF-SL-DMY',
              name: 'มือจับดัมมี่ Aluframe',
              qtyText: '1 ชุด',
            ),
          const HardwareItemSpec(
            code: 'AF-SL-KPR',
            name: 'แป้นรับล็อกบานเลื่อน Aluframe',
            qtyText: '2 ตัว',
          ),
          HardwareItemSpec(
            code: 'AF-SL-BMP',
            name: 'ยางกันชนบานเลื่อน Aluframe',
            qtyText: '${moving * 2} ตัว',
          ),
          if (isLouver)
            HardwareItemSpec(
              code: 'MKT-LOUV-SET',
              name: 'ชุดแผงลูกฟัก/บานเกล็ดทึบลายไม้',
              qtyText: '$panels ชุด',
            ),
        ],
      );
    }

    // --- C. Fixed Windows / Partition Grids (14 patterns: cols 1..5, rows 1|3, optional top H1) ---
    final cols = (parts.length > 2 ? int.tryParse(parts[2]) : null) ?? 1;
    final rows = (parts.length > 3 ? int.tryParse(parts[3]) : null) ?? 1;
    final hasTop = parts.length > 4 && parts[4] == 'top';

    final frameHorizCode = isEuro ? 'A2-002-15' : 'A3-001-12';
    final frameVertCode = isEuro ? 'A2-003-15' : 'A3-002-12';
    final mullionCode = isEuro ? 'A2-006-15' : 'A3-009-12';
    final beadCode = 'A1-021-12';

    final cellW = cols > 1 ? '(W - ${60 + (cols - 1) * 44}) / $cols' : 'W - 60';
    final mainCellH = hasTop
        ? 'H1 - 50'
        : (rows > 1 ? '(H - ${60 + (rows - 1) * 44}) / $rows' : 'H - 60');
    final topCellH = '(H - H1) - 45';
    final horizMullions = hasTop ? 1 : (rows - 1);

    final cuts = <CutPieceSpec>[
      CutPieceSpec(
        section: 'วงกบ',
        code: frameHorizCode,
        name: isEuro
            ? 'กล่องก้าน Hollo ยูโร ไพร์ม (บน-ล่าง)'
            : 'กล่องก้าน Hollo โมเดิร์น ไพร์ม (บน-ล่าง)',
        stockMm: 6400,
        qty: 2,
        qtyText: '2 ชิ้น',
        angle: '45° / 45°',
        formula: 'W',
      ),
      CutPieceSpec(
        section: 'วงกบ',
        code: frameVertCode,
        name: isEuro
            ? 'กล่องก้านบน-ข้าง ยูโร ไพร์ม (ซ้าย-ขวา)'
            : 'กล่องก้านบน-ข้าง โมเดิร์น ไพร์ม (ซ้าย-ขวา)',
        stockMm: 6400,
        qty: 2,
        qtyText: '2 ชิ้น',
        angle: '45° / 45°',
        formula: 'H',
      ),
      if (cols > 1)
        CutPieceSpec(
          section: 'เสาแบ่งช่อง',
          code: mullionCode,
          name: 'กล่องก้านสองทางคิ้วนอก (เสาแบ่งแนวตั้ง)',
          stockMm: 6400,
          qty: cols - 1,
          qtyText: '${cols - 1} ชิ้น',
          angle: '90° / 90°',
          formula: 'H - 50',
        ),
      if (horizMullions > 0)
        CutPieceSpec(
          section: 'ขวางแบ่งช่อง',
          code: mullionCode,
          name: 'กล่องก้านสองทางคิ้วนอก (ขวางแบ่งแนวนอน)',
          stockMm: 6400,
          qty: horizMullions * cols,
          qtyText: '${horizMullions * cols} ชิ้น',
          angle: '90° / 90°',
          formula: cellW,
        ),
      CutPieceSpec(
        section: 'คิ้วกระจก',
        code: beadCode,
        name: 'คิ้วกระจกร่อง 13 mm. (แนวตั้ง)',
        stockMm: 6400,
        qty: cols * rows * 2,
        qtyText: '${cols * rows * 2} ชิ้น',
        angle: '90° / 90°',
        formula: mainCellH,
      ),
      CutPieceSpec(
        section: 'คิ้วกระจก',
        code: beadCode,
        name: 'คิ้วกระจกร่อง 13 mm. (แนวนอน)',
        stockMm: 6400,
        qty: cols * rows * 2,
        qtyText: '${cols * rows * 2} ชิ้น',
        angle: '90° / 90°',
        formula: cellW,
      ),
      if (hasTop) ...[
        CutPieceSpec(
          section: 'คิ้วกระจกช่องแสงบน',
          code: beadCode,
          name: 'คิ้วกระจกร่อง 13 mm. (ช่องแสงบน แนวตั้ง)',
          stockMm: 6400,
          qty: cols * 2,
          qtyText: '${cols * 2} ชิ้น',
          angle: '90° / 90°',
          formula: topCellH,
        ),
        CutPieceSpec(
          section: 'คิ้วกระจกช่องแสงบน',
          code: beadCode,
          name: 'คิ้วกระจกร่อง 13 mm. (ช่องแสงบน แนวนอน)',
          stockMm: 6400,
          qty: cols * 2,
          qtyText: '${cols * 2} ชิ้น',
          angle: '90° / 90°',
          formula: cellW,
        ),
      ],
    ];

    return VerifiedFormulaTable(
      key: key,
      header: '$seriesLabel | $title',
      cuts: cuts,
      glasses: [
        GlassPieceSpec(
          name: rows > 1
              ? 'กระจกบานตายแบ่งตาราง ($cols×$rows ช่อง)'
              : 'กระจกบานตาย ($cols ช่อง)',
          qty: cols * rows,
          qtyText: '${cols * rows} แผ่น',
          siteCut: false,
          wFormula: cellW,
          hFormula: mainCellH,
        ),
        if (hasTop)
          GlassPieceSpec(
            name: 'กระจกช่องแสงบน ($cols ช่อง)',
            qty: cols,
            qtyText: '$cols แผ่น',
            siteCut: false,
            wFormula: cellW,
            hFormula: topCellH,
          ),
      ],
      hardware: const [
        HardwareItemSpec(
          code: 'GEN-SIL-01',
          name: 'ซิลิโคนยาแนว / PU',
          qtyText: '1 หลอด',
        ),
      ],
    );
  }

  // ===========================================================================
  // 3. MARKET Sliding Extended Combos (10 new patterns from Album 04)
  // ===========================================================================
  static VerifiedFormulaTable _resolveMarketSlidingExt(
    String key,
    String title,
    Map<String, String> opts,
  ) {
    final spec = key.split(':').length > 1 ? key.split(':')[1] : 's4_top2';
    final fm = opts['frame_mode'] ?? 'plain';
    final usageType = opts['usage_type'] ?? 'window';
    final isDoorUsage = usageType == 'door' || usageType == 'ext_door';
    final isBox = fm == 'box_frame';
    final isSmoothBox = fm == 'smooth_box';
    final fTop = isBox ? 'เฟรมบนติดกล่อง' : 'เฟรมบนไม่ติดกล่อง';
    final fBot = (isBox && !isDoorUsage) ? 'เฟรมล่างติดกล่อง' : 'เฟรมล่างไม่ติดกล่อง';
    final fSide = isBox ? 'เฟรมข้างติดกล่อง' : 'เฟรมข้างไม่ติดกล่อง';

    int slidePanels = 4;
    int movingSlide = 2;
    int extraUnion = 0; // awning or casement bays
    bool unionIsAwning = false;
    int topBays = 0;
    bool hasLouver = false;
    bool hasGrid = false;
    bool hasSideTopBot = false;

    switch (spec) {
      case '2s_1a':
        slidePanels = 2;
        movingSlide = 2;
        extraUnion = 1;
        unionIsAwning = true;
        break;
      case 's4_top2':
        slidePanels = 4;
        movingSlide = 2;
        topBays = 2;
        break;
      case 's4_louv_top3':
        slidePanels = 4;
        movingSlide = 2;
        topBays = 3;
        hasLouver = true;
        break;
      case 's4_louv':
        slidePanels = 4;
        movingSlide = 2;
        hasLouver = true;
        break;
      case 's3_grid':
        slidePanels = 3;
        movingSlide = 3;
        hasGrid = true;
        break;
      case 's3_top3':
        slidePanels = 3;
        movingSlide = 3;
        topBays = 3;
        break;
      case 's3_1f2s':
        slidePanels = 3;
        movingSlide = 2;
        break;
      case '1c_1f_2s':
        slidePanels = 3;
        movingSlide = 2;
        extraUnion = 1;
        unionIsAwning = false;
        break;
      case '1c_2s_1f_top4':
        slidePanels = 3;
        movingSlide = 2;
        extraUnion = 1;
        unionIsAwning = false;
        topBays = 4;
        break;
      case 's4_2a_tb':
        slidePanels = 4;
        movingSlide = 2;
        extraUnion = 2;
        unionIsAwning = true;
        hasSideTopBot = true;
        break;
    }

    final totalCols = slidePanels + extraUnion;
    final hasTop = topBays > 0;
    final slideH = hasTop ? 'H1' : 'H';
    final is1f2s = slidePanels == 3 && movingSlide == 2;
    final lockStiles = is1f2s ? 1 : 2;
    final interlockStiles = slidePanels >= 3 ? 4 : 2;
    final deadStiles = slidePanels == 4 ? 2 : (is1f2s ? 1 : 0);
    final omitFloorBox = isSmoothBox && isDoorUsage;

    final double frameSideDed = isSmoothBox
        ? (hasTop
            ? (omitFloorBox ? 0.0 : 45.5)
            : (omitFloorBox ? 45.5 : 91.0))
        : 0.0;
    final String mainH = frameSideDed > 0
        ? '($slideH - ${FormulaEvaluator.formatMm(frameSideDed)})'
        : slideH;
    final double stileDed = isBox
        ? (isDoorUsage ? 50.0 : 90.0)
        : (isSmoothBox
            ? (hasTop
                ? (omitFloorBox ? 20.0 : 65.5)
                : (omitFloorBox ? 65.5 : 111.0))
            : 20.0);
    final String stileDedStr = FormulaEvaluator.formatMm(stileDed);
    final String sashH = '$slideH - $stileDedStr';

    final double basePlainDed = slidePanels == 4
        ? 252.8
        : (slidePanels == 3 ? (is1f2s ? 175.0 : 195.0) : 153.0);

    late final String slideFrameWExpr;
    late final String sashW;
    late final String slideGlassW;
    String unionClearW = '0';

    if (extraUnion == 0) {
      final int frameTopDed = isBox ? 77 : (isSmoothBox ? 103 : 13);
      slideFrameWExpr = 'W - $frameTopDed';
      final double sashWDed =
          basePlainDed + (isBox ? 64.0 : (isSmoothBox ? 90.0 : 0.0));
      sashW =
          '(W - ${FormulaEvaluator.formatMm(sashWDed)}) / $slidePanels';
      slideGlassW =
          '(W - ${FormulaEvaluator.formatMm(sashWDed - 15.0 * slidePanels)}) / $slidePanels';
    } else {
      final int postsDed =
          isSmoothBox ? (90 + extraUnion * 45) : (extraUnion * 90);
      final String slideZoneW =
          '((W - $postsDed) * $slidePanels / $totalCols)';
      unionClearW = '((W - $postsDed) / $totalCols)';
      final int innerFrameDed = isBox ? 77 : 13;
      slideFrameWExpr = '$slideZoneW - $innerFrameDed';
      final double innerSashDed = basePlainDed + (isBox ? 64.0 : 0.0);
      sashW =
          '($slideZoneW - ${FormulaEvaluator.formatMm(innerSashDed)}) / $slidePanels';
      slideGlassW =
          '($slideZoneW - ${FormulaEvaluator.formatMm(innerSashDed - 15.0 * slidePanels)}) / $slidePanels';
    }

    final String slideGlassH = hasLouver
        ? '(($sashH) * 0.65) - 60'
        : '$slideH - ${FormulaEvaluator.formatMm(stileDed + 82.0)}';

    final String unionClearH = isSmoothBox
        ? (hasTop ? '(H1 - 45.5)' : '(H - 90)')
        : (hasTop ? '(H1 - 90)' : '(H - 90)');
    final String midAwnH = '(($unionClearH - 90) * 0.56)';
    final String sideLightH = '(($unionClearH - 90) * 0.22)';

    final String topH = '(H - H1) - 90';
    final String topW = topBays > 1
        ? '(W - ${90 + (topBays - 1) * 45}) / $topBays'
        : 'W - 90';
    final int unionHorizBoxesPerBay =
        (isSmoothBox ? (omitFloorBox ? 1 : 0) : 2) + (hasSideTopBot ? 2 : 0);
    final int totalCleats =
        (isSmoothBox ? (omitFloorBox ? 2 : 4) : (isBox ? 2 : 0)) +
            (hasTop ? (isSmoothBox ? 2 : 4) + (topBays - 1) * 2 : 0) +
            extraUnion *
                ((isSmoothBox ? 2 : 4) +
                    (omitFloorBox ? 2 : 0) +
                    (hasSideTopBot ? 4 : 0));

    final cuts = <CutPieceSpec>[
      if (isSmoothBox) ...[
        const CutPieceSpec(
          section: 'วงกบกล่องเรียบ',
          code: 'กล่องเรียบแนวตั้ง',
          name: 'กล่องเรียบแนวตั้ง',
          stockMm: 6400,
          qty: 2,
          qtyText: '2 ชิ้น',
          angle: '90° / 90°',
          formula: 'H',
        ),
        const CutPieceSpec(
          section: 'วงกบกล่องเรียบ',
          code: 'กล่องเรียบแนวขวางบน',
          name: 'กล่องเรียบแนวขวางบน',
          stockMm: 6400,
          qty: 1,
          qtyText: '1 ชิ้น',
          angle: '90° / 90°',
          formula: 'W - 90',
        ),
        if (!omitFloorBox)
          const CutPieceSpec(
            section: 'วงกบกล่องเรียบ',
            code: 'กล่องเรียบแนวขวางล่าง',
            name: 'กล่องเรียบแนวขวางล่าง',
            stockMm: 6400,
            qty: 1,
            qtyText: '1 ชิ้น',
            angle: '90° / 90°',
            formula: 'W - 90',
          ),
      ],
      if (totalCleats > 0)
        CutPieceSpec(
          section: 'อุปกรณ์เสริม',
          code: 'ฉากข้อต่อ',
          name: 'ฉากข้อต่อ',
          stockMm: 6400,
          qty: totalCleats,
          qtyText: '$totalCleats ชิ้น',
          angle: '90° / 90°',
          formula: '95 (ค่าคงที่)',
        ),
      CutPieceSpec(
        section: 'เฟรมบานเลื่อน',
        code: fTop,
        name: '$fTop (บน)',
        stockMm: 6400,
        qty: 1,
        qtyText: '1 ชิ้น',
        angle: '90° / 90°',
        formula: slideFrameWExpr,
      ),
      CutPieceSpec(
        section: 'เฟรมบานเลื่อน',
        code: fBot,
        name: '$fBot (ล่าง)',
        stockMm: 6400,
        qty: 1,
        qtyText: '1 ชิ้น',
        angle: '90° / 90°',
        formula: slideFrameWExpr,
      ),
      CutPieceSpec(
        section: 'เฟรมบานเลื่อน',
        code: fSide,
        name: '$fSide (ซ้าย-ขวา)',
        stockMm: 6400,
        qty: 2,
        qtyText: '2 ชิ้น',
        angle: '90° / 90°',
        formula: mainH,
      ),
      CutPieceSpec(
        section: 'กรอบบานเลื่อน',
        code: 'เสากุญแจ',
        name: 'เสากุญแจบานเลื่อน',
        stockMm: 6400,
        qty: lockStiles,
        qtyText: '$lockStiles ชิ้น',
        angle: '90° / 90°',
        formula: sashH,
      ),
      CutPieceSpec(
        section: 'กรอบบานเลื่อน',
        code: 'เสาเกี่ยว',
        name: 'เสาเกี่ยวบานเลื่อน',
        stockMm: 6400,
        qty: interlockStiles,
        qtyText: '$interlockStiles ชิ้น',
        angle: '90° / 90°',
        formula: sashH,
      ),
      if (deadStiles > 0)
        CutPieceSpec(
          section: 'กรอบบานเลื่อน',
          code: 'เสาตาย',
          name: 'เสาตายบานเลื่อน',
          stockMm: 6400,
          qty: deadStiles,
          qtyText: '$deadStiles ชิ้น',
          angle: '90° / 90°',
          formula: sashH,
        ),
      CutPieceSpec(
        section: 'กรอบบานเลื่อน',
        code: 'กรอบบานขวางบน',
        name: 'ขวางบนบานเลื่อน',
        stockMm: 6400,
        qty: slidePanels,
        qtyText: '$slidePanels ชิ้น',
        angle: '90° / 90°',
        formula: sashW,
      ),
      CutPieceSpec(
        section: 'กรอบบานเลื่อน',
        code: 'กรอบบานขวางล่าง',
        name: 'ขวางล่างบานเลื่อน',
        stockMm: 6400,
        qty: slidePanels,
        qtyText: '$slidePanels ชิ้น',
        angle: '90° / 90°',
        formula: sashW,
      ),
      if (hasLouver)
        CutPieceSpec(
          section: 'อกไก่แบ่งลูกฟักล่าง',
          code: 'กรอบบานขวางบน',
          name: 'ขวางแบ่งลูกฟักล่างบานเลื่อน',
          stockMm: 6400,
          qty: slidePanels,
          qtyText: '$slidePanels ชิ้น',
          angle: '90° / 90°',
          formula: sashW,
        ),
      if (hasGrid) ...[
        CutPieceSpec(
          section: 'เส้นแบ่งตารางลูกฟัก',
          code: 'ฝาแบ็คสั้น',
          name: 'คิ้วแบ่งตารางแนวนอน (3 ชั้น · ซ้าย-ขวา)',
          stockMm: 6400,
          qty: slidePanels * 6,
          qtyText: '${slidePanels * 6} ชิ้น',
          angle: '90° / 90°',
          formula: '(($sashW) - 44) / 2',
        ),
        CutPieceSpec(
          section: 'เส้นแบ่งตารางลูกฟัก',
          code: 'ฝาแบ็คสั้น',
          name: 'คิ้วแบ่งตารางแนวตั้ง',
          stockMm: 6400,
          qty: slidePanels,
          qtyText: '$slidePanels ชิ้น',
          angle: '90° / 90°',
          formula: '$slideH - ${FormulaEvaluator.formatMm(stileDed + 98.0)}',
        ),
      ],
      if (extraUnion > 0) ...[
        CutPieceSpec(
          section: 'วงกบและเสาเชื่อมยูเนี่ยน',
          code: 'กล่องเรียบแนวตั้ง',
          name: isSmoothBox
              ? 'เสากล่องเรียบคั่นกลางบานเลื่อน-ยูเนี่ยน'
              : 'เสาวงกบและเสาเชื่อมช่องยูเนี่ยน (กล่องเรียบ)',
          stockMm: 6400,
          qty: isSmoothBox ? extraUnion : extraUnion * 2,
          qtyText: '${isSmoothBox ? extraUnion : extraUnion * 2} ชิ้น',
          angle: '90° / 90°',
          formula: isSmoothBox ? mainH : slideH,
        ),
        if (unionHorizBoxesPerBay > 0)
          CutPieceSpec(
            section: 'วงกบและเสาเชื่อมยูเนี่ยน',
            code: 'กล่องเรียบแนวขวางบน',
            name: hasSideTopBot
                ? 'ขวางกล่องเรียบวงกบและคั่นช่องแสงยูเนี่ยน'
                : 'ขวางบน-ล่างวงกบช่องยูเนี่ยน (กล่องเรียบ)',
            stockMm: 6400,
            qty: extraUnion * unionHorizBoxesPerBay,
            qtyText: '${extraUnion * unionHorizBoxesPerBay} ชิ้น',
            angle: '90° / 90°',
            formula: unionClearW,
          ),
        if (hasSideTopBot) ...[
          CutPieceSpec(
            section: 'คิ้วกระจกช่องแสงฝั่งบานกระทุ้ง',
            code: 'ฝาแบ็คสั้น',
            name: 'คิ้วกระจกช่องแสงบน-ล่างยูเนี่ยน (แนวตั้ง)',
            stockMm: 6400,
            qty: extraUnion * 4,
            qtyText: '${extraUnion * 4} ชิ้น',
            angle: '90° / 90°',
            formula: sideLightH,
          ),
          CutPieceSpec(
            section: 'คิ้วกระจกช่องแสงฝั่งบานกระทุ้ง',
            code: 'ฝาแบ็คสั้น',
            name: 'คิ้วกระจกช่องแสงบน-ล่างยูเนี่ยน (แนวนอน)',
            stockMm: 6400,
            qty: extraUnion * 4,
            qtyText: '${extraUnion * 4} ชิ้น',
            angle: '90° / 90°',
            formula: unionClearW,
          ),
        ],
        CutPieceSpec(
          section: unionIsAwning
              ? 'บานกระทุ้งข้าง (ยูเนี่ยน)'
              : 'บานเปิดข้าง (ยูเนี่ยน)',
          code: 'กรอบนอกยูเนี่ยน',
          name: 'กรอบนอกยูเนี่ยน (แนวตั้ง)',
          stockMm: 6400,
          qty: extraUnion * 2,
          qtyText: '${extraUnion * 2} ชิ้น',
          angle: '45° / 45°',
          formula: hasSideTopBot ? '$midAwnH - 1' : '$unionClearH - 1',
        ),
        CutPieceSpec(
          section: unionIsAwning
              ? 'บานกระทุ้งข้าง (ยูเนี่ยน)'
              : 'บานเปิดข้าง (ยูเนี่ยน)',
          code: 'กรอบนอกยูเนี่ยน',
          name: 'กรอบนอกยูเนี่ยน (แนวนอน)',
          stockMm: 6400,
          qty: extraUnion * 2,
          qtyText: '${extraUnion * 2} ชิ้น',
          angle: '45° / 45°',
          formula: '$unionClearW - 1',
        ),
        CutPieceSpec(
          section: unionIsAwning
              ? 'บานกระทุ้งข้าง (ยูเนี่ยน)'
              : 'บานเปิดข้าง (ยูเนี่ยน)',
          code: 'กรอบในยูเนี่ยน',
          name: 'กรอบในยูเนี่ยน (แนวตั้ง)',
          stockMm: 6400,
          qty: extraUnion * 2,
          qtyText: '${extraUnion * 2} ชิ้น',
          angle: '45° / 45°',
          formula: hasSideTopBot ? '$midAwnH - 29' : '$unionClearH - 29',
        ),
        CutPieceSpec(
          section: unionIsAwning
              ? 'บานกระทุ้งข้าง (ยูเนี่ยน)'
              : 'บานเปิดข้าง (ยูเนี่ยน)',
          code: 'กรอบในยูเนี่ยน',
          name: 'กรอบในยูเนี่ยน (แนวนอน)',
          stockMm: 6400,
          qty: extraUnion * 2,
          qtyText: '${extraUnion * 2} ชิ้น',
          angle: '45° / 45°',
          formula: '$unionClearW - 29',
        ),
        CutPieceSpec(
          section: 'อลูมิเนียมวัดตัดตามจริง',
          code: 'คิ้วยูเนี่ยน',
          name: 'คิ้วยูเนี่ยน · วัดตามจริง',
          stockMm: 0,
          qty: extraUnion * 4,
          qtyText: '${extraUnion * 4} ชิ้น',
          angle: 'วัดตามจริง',
          formula: 'วัดตามจริง',
        ),
      ],
      if (hasTop) ...[
        if (!isSmoothBox)
          const CutPieceSpec(
            section: 'ช่องแสงบน',
            code: 'กล่องเรียบแนวตั้ง',
            name: 'เสาข้างช่องแสงบน (กล่องเรียบ)',
            stockMm: 6400,
            qty: 2,
            qtyText: '2 ชิ้น',
            angle: '90° / 90°',
            formula: 'H - H1',
          ),
        CutPieceSpec(
          section: 'ช่องแสงบน',
          code: 'กล่องเรียบแนวขวางบน',
          name: isSmoothBox
              ? 'กล่องเรียบขวางแบ่งช่องแสงบน'
              : 'กล่องเรียบวงกบช่องแสงบน (บน-ล่าง)',
          stockMm: 6400,
          qty: isSmoothBox ? 1 : 2,
          qtyText: isSmoothBox ? '1 ชิ้น' : '2 ชิ้น',
          angle: '90° / 90°',
          formula: 'W - 90',
        ),
        if (topBays > 1)
          CutPieceSpec(
            section: 'ช่องแสงบน',
            code: 'กล่อง 1.6 นิ้ว ตั้ง / เสาข้างวงกบ',
            name: 'เสาแบ่งช่องแสงบน',
            stockMm: 6400,
            qty: topBays - 1,
            qtyText: '${topBays - 1} ชิ้น',
            angle: '90° / 90°',
            formula: topH,
          ),
        CutPieceSpec(
          section: 'ช่องแสงบน',
          code: 'ฝาแบ็คสั้น',
          name: 'คิ้วกระจกช่องแสงบน (แนวตั้ง)',
          stockMm: 6400,
          qty: topBays * 2,
          qtyText: '${topBays * 2} ชิ้น',
          angle: '90° / 90°',
          formula: topH,
        ),
        CutPieceSpec(
          section: 'ช่องแสงบน',
          code: 'ฝาแบ็คสั้น',
          name: 'คิ้วกระจกช่องแสงบน (แนวนอน)',
          stockMm: 6400,
          qty: topBays * 2,
          qtyText: '${topBays * 2} ชิ้น',
          angle: '90° / 90°',
          formula: topW,
        ),
      ],
    ];

    final glasses = <GlassPieceSpec>[
      GlassPieceSpec(
        name: hasLouver
            ? 'กระจกบานเลื่อนครึ่งบน ($slidePanels บาน)'
            : 'กระจกบานเลื่อน ($slidePanels บาน)',
        qty: slidePanels,
        qtyText: '$slidePanels แผ่น',
        siteCut: false,
        wFormula: slideGlassW,
        hFormula: slideGlassH,
      ),
      if (extraUnion > 0)
        GlassPieceSpec(
          name: unionIsAwning
              ? 'กระจกบานกระทุ้งข้าง ($extraUnion บาน)'
              : 'กระจกบานเปิดข้าง ($extraUnion บาน)',
          qty: extraUnion,
          qtyText: '$extraUnion แผ่น',
          siteCut: false,
          wFormula: '$unionClearW - 91',
          hFormula: hasSideTopBot ? '$midAwnH - 91' : '$unionClearH - 91',
        ),
      if (hasSideTopBot)
        GlassPieceSpec(
          name: 'กระจกช่องแสงบน-ล่างฝั่งบานกระทุ้ง (4 ช่อง)',
          qty: 4,
          qtyText: '4 แผ่น',
          siteCut: false,
          wFormula: '$unionClearW - 6',
          hFormula: '$sideLightH - 6',
        ),
      if (hasTop)
        GlassPieceSpec(
          name: 'กระจกช่องแสงบน ($topBays ช่อง)',
          qty: topBays,
          qtyText: '$topBays แผ่น',
          siteCut: false,
          wFormula: '$topW - 6',
          hFormula: '(H - H1) - 96',
        ),
    ];

    return VerifiedFormulaTable(
      key: key,
      header: 'ชุดตลาด | $title',
      cuts: cuts,
      glasses: glasses,
      hardware: [
        HardwareItemSpec(
          code: 'MKT-SL-RLR',
          name: 'ล้อบานเลื่อน',
          qtyText: '${movingSlide * 2} ตัว',
        ),
        HardwareItemSpec(
          code: 'MKT-SL-LCK',
          name: 'มือจับฝังล็อก',
          qtyText: '${(is1f2s || slidePanels == 4) ? 1 : 2} ชุด',
        ),
        if (slidePanels == 4)
          const HardwareItemSpec(
            code: 'MKT-SL-DMY',
            name: 'มือจับฝังดัมมี่เรียบมีรู',
            qtyText: '1 ชุด',
          ),
        HardwareItemSpec(
          code: 'MKT-SL-BMP',
          name: 'ยางกันกระแทกบานเลื่อน',
          qtyText: '$movingSlide ตัว',
        ),
        if (extraUnion > 0) ...[
          HardwareItemSpec(
            code: 'MKT-UN-HNG',
            name: unionIsAwning
                ? 'บานพับกระทุ้งยูเนี่ยน 6 นิ้ว'
                : 'บานพับบานเปิดยูเนี่ยน 10 นิ้ว',
            qtyText: '$extraUnion คู่',
          ),
          HardwareItemSpec(
            code: 'MKT-UN-HDL',
            name: unionIsAwning
                ? 'มือจับกระทุ้งยูเนี่ยน'
                : 'มือจับบานเปิดยูเนี่ยน',
            qtyText: '$extraUnion ชุด',
          ),
        ],
        if (hasLouver)
          HardwareItemSpec(
            code: 'MKT-LOUV-SET',
            name: 'ชุดใบเกล็ด / แผ่นลูกฟักอลูมิเนียมชุดตลาด',
            qtyText: '$slidePanels ชุด',
          ),
        const HardwareItemSpec(
          code: 'GEN-SIL-01',
          name: 'ซิลิโคนยาแนว / PU',
          qtyText: '1 หลอด',
        ),
      ],
    );
  }

  // ===========================================================================
  // 4. MARKET Swing Door Extended Builder (22 official patterns from Album 05)
  // ===========================================================================
  static VerifiedFormulaTable _resolveMarketSwingExt(
    String key,
    String title,
  ) {
    final code = key.split(':').length > 1 ? key.split(':')[1] : '01';

    int doors = 1;
    int fixedBays = 0;
    int topBays = 0;
    bool hasMidRail = false;
    bool hasBottomLouver = false;
    bool isFullSlat = false;
    bool isHalfSlat = false;
    bool isGridDoor = false;
    bool fixedHasBottomLouver = false;
    bool topOverDoorOnly = false;

    switch (code) {
      case '01':
        doors = 1;
        fixedBays = 1;
        break;
      case '02':
        doors = 1;
        fixedBays = 2;
        break;
      case '03':
        doors = 1;
        topBays = 1;
        break;
      case '04':
        doors = 1;
        fixedBays = 1;
        topBays = 2;
        break;
      case '05':
        doors = 1;
        fixedBays = 2;
        topBays = 3;
        break;
      case '06':
        doors = 2;
        topBays = 2;
        break;
      case '07':
        doors = 2;
        fixedBays = 2;
        topBays = 4;
        break;
      case '08':
        doors = 2;
        topBays = 1;
        hasMidRail = true;
        break;
      case '09':
        doors = 2;
        fixedBays = 1;
        break;
      case '10':
        doors = 1;
        fixedBays = 2;
        break;
      case '11':
        doors = 1;
        fixedBays = 3;
        break;
      case '12':
        doors = 1;
        fixedBays = 4;
        break;
      case '13':
        doors = 1;
        hasMidRail = true;
        hasBottomLouver = true;
        break;
      case '14':
        doors = 2;
        topBays = 1;
        hasMidRail = true;
        hasBottomLouver = true;
        break;
      case '15':
        doors = 1;
        topBays = 1;
        hasMidRail = true;
        isFullSlat = true;
        break;
      case '16':
        doors = 1;
        hasMidRail = true;
        isFullSlat = true;
        break;
      case '17':
        doors = 1;
        fixedBays = 2;
        fixedHasBottomLouver = true;
        break;
      case '18':
        doors = 1;
        topBays = 1;
        hasMidRail = true;
        isHalfSlat = true;
        break;
      case '19':
        doors = 2;
        fixedBays = 6;
        topBays = 1;
        topOverDoorOnly = true;
        break;
      case '20':
        doors = 1;
        fixedBays = 4;
        topBays = 1;
        topOverDoorOnly = true;
        break;
      case '21':
        doors = 1;
        topBays = 1;
        isGridDoor = true;
        break;
      case '22':
        doors = 2;
        topBays = 1;
        break;
    }

    final totalCols = doors + fixedBays;
    final hasTop = topBays > 0;
    final int netPostsDed = 45 * (fixedBays + 2);
    final String doorClearW = fixedBays > 0
        ? '((W - $netPostsDed) * $doors / $totalCols)'
        : '(W - 90)';
    final String fixedBayW = fixedBays > 0
        ? '((W - $netPostsDed) / $totalCols)'
        : '0';
    final String doorH = hasTop
        ? (doors == 2 ? 'H1 - 60' : 'H1 - 64')
        : (doors == 2 ? 'H - 60' : 'H - 64');
    final String sideH = (hasTop && !topOverDoorOnly) ? 'H1 - 45' : 'H - 45';
    final String doorLeafW = doors == 2
        ? (fixedBays > 0 ? '($doorClearW - 224) / 2' : '(W - 314) / 2')
        : (fixedBays > 0 ? '($doorClearW - 115)' : 'W - 205');
    final String doorGlassW = doors == 2
        ? (fixedBays > 0 ? '($doorClearW - 250) / 2' : '(W - 340) / 2')
        : (fixedBays > 0 ? '($doorClearW - 130)' : 'W - 220');
    final String doorFullGlassH = hasTop ? 'H1 - 200' : 'H - 200';
    final String topH = '(H - H1) - 45';
    final String topTransomBarW = topOverDoorOnly ? doorClearW : 'W - 90';
    final bool isAligned4TopOver2Door2Fix =
        hasTop && !topOverDoorOnly && doors == 2 && fixedBays == 2 && topBays == 4;
    final String topCenterBayW = '($doorClearW - 45) / 2';
    final String topBayW = topOverDoorOnly
        ? (topBays > 1
            ? '($doorClearW - ${(topBays - 1) * 45}) / $topBays'
            : doorClearW)
        : (topBays > 1
            ? '(W - ${90 + (topBays - 1) * 45}) / $topBays'
            : 'W - 90');
    final String fixedUpperClearH = '((($sideH) - 90) * 0.55)';
    final bool isSplitTwoPaneDoor =
        hasMidRail && !hasBottomLouver && !isHalfSlat && !isFullSlat;
    final int swingCleats = 4 +
        fixedBays * 4 +
        (fixedHasBottomLouver ? fixedBays * 2 : 0) +
        (hasTop ? 2 + (topBays - 1) * 2 : 0);
    final int louverSets = (isFullSlat
            ? doors * 2
            : ((hasBottomLouver || isHalfSlat) ? doors : 0)) +
        (fixedHasBottomLouver ? fixedBays : 0);

    final cuts = <CutPieceSpec>[
      const CutPieceSpec(
        section: 'วงกบบานสวิง',
        code: 'เสาวงกบ (กล่องเรียบ)',
        name: 'เสาข้างวงกบกล่องเรียบ',
        stockMm: 6400,
        qty: 2,
        qtyText: '2 ชิ้น',
        angle: '90° / 90°',
        formula: 'H',
      ),
      const CutPieceSpec(
        section: 'วงกบบานสวิง',
        code: 'ขวางวงกบบน',
        name: 'ขวางวงกบบนเต็มชุด',
        stockMm: 6400,
        qty: 1,
        qtyText: '1 ชิ้น',
        angle: '90° / 90°',
        formula: 'W - 90',
      ),
      if (doors == 1)
        CutPieceSpec(
          section: 'วงกบบานสวิง',
          code: 'ธรณีสวิง (วงกบล่าง)',
          name: 'ธรณีสวิง (วงกบล่าง)',
          stockMm: 6400,
          qty: 1,
          qtyText: '1 ชิ้น',
          angle: '90° / 90°',
          formula: fixedBays > 0 ? doorClearW : 'W - 90',
        ),
      CutPieceSpec(
        section: 'วงกบบานสวิง',
        code: 'ฝาแบ็คสั้น',
        name: 'ฝาตบแบ็คสั้นวงกบบน',
        stockMm: 6400,
        qty: 1,
        qtyText: '1 ชิ้น',
        angle: '90° / 90°',
        formula: fixedBays > 0 ? doorClearW : 'W - 90',
      ),
      if (fixedBays > 0) ...[
        CutPieceSpec(
          section: 'วงกบช่องแสงข้าง',
          code: 'กล่องเรียบแนวตั้ง',
          name: 'เสาแบ่งช่องแสงข้าง (กล่องเรียบ)',
          stockMm: 6400,
          qty: fixedBays,
          qtyText: '$fixedBays ชิ้น',
          angle: '90° / 90°',
          formula: sideH,
        ),
        CutPieceSpec(
          section: 'วงกบช่องแสงข้าง',
          code: 'กล่องเรียบแนวขวางล่าง',
          name: 'ขวางล่างช่องแสงข้าง',
          stockMm: 6400,
          qty: fixedBays,
          qtyText: '$fixedBays ชิ้น',
          angle: '90° / 90°',
          formula: fixedBayW,
        ),
        if (fixedHasBottomLouver)
          CutPieceSpec(
            section: 'วงกบช่องแสงข้าง',
            code: 'กล่องเรียบแนวขวางบน',
            name: 'ขวางกลางแบ่งลูกฟักล่างช่องแสงข้าง',
            stockMm: 6400,
            qty: fixedBays,
            qtyText: '$fixedBays ชิ้น',
            angle: '90° / 90°',
            formula: fixedBayW,
          ),
        CutPieceSpec(
          section: 'คิ้วกระจกช่องแสงข้าง',
          code: 'ฝาแบ็คสั้น',
          name: 'คิ้วกระจกช่องแสงข้าง (แนวตั้ง)',
          stockMm: 6400,
          qty: fixedBays * 2,
          qtyText: '${fixedBays * 2} ชิ้น',
          angle: '90° / 90°',
          formula: fixedHasBottomLouver ? fixedUpperClearH : '$sideH - 45',
        ),
        CutPieceSpec(
          section: 'คิ้วกระจกช่องแสงข้าง',
          code: 'ฝาแบ็คสั้น',
          name: 'คิ้วกระจกช่องแสงข้าง (แนวนอน)',
          stockMm: 6400,
          qty: fixedBays * 2,
          qtyText: '${fixedBays * 2} ชิ้น',
          angle: '90° / 90°',
          formula: fixedBayW,
        ),
      ],
      if (hasTop) ...[
        CutPieceSpec(
          section: 'วงกบช่องแสงบน',
          code: 'กล่องแบ็คสั้น (วงกบบน)',
          name: 'ขวางคั่นเหนือประตูบานสวิง',
          stockMm: 6400,
          qty: 1,
          qtyText: '1 ชิ้น',
          angle: '90° / 90°',
          formula: topTransomBarW,
        ),
        if (topBays > 1)
          CutPieceSpec(
            section: 'วงกบช่องแสงบน',
            code: 'กล่อง 1.6 นิ้ว ตั้ง / เสาข้างวงกบ',
            name: 'เสาแบ่งช่องแสงบน',
            stockMm: 6400,
            qty: topBays - 1,
            qtyText: '${topBays - 1} ชิ้น',
            angle: '90° / 90°',
            formula: topH,
          ),
        CutPieceSpec(
          section: 'คิ้วกระจกช่องแสงบน',
          code: 'ฝาแบ็คสั้น',
          name: 'คิ้วกระจกช่องแสงบน (แนวตั้ง)',
          stockMm: 6400,
          qty: topBays * 2,
          qtyText: '${topBays * 2} ชิ้น',
          angle: '90° / 90°',
          formula: topH,
        ),
        if (isAligned4TopOver2Door2Fix) ...[
          CutPieceSpec(
            section: 'คิ้วกระจกช่องแสงบน',
            code: 'ฝาแบ็คสั้น',
            name: 'คิ้วกระจกช่องแสงบนริมซ้าย-ขวา (แนวนอน)',
            stockMm: 6400,
            qty: 4,
            qtyText: '4 ชิ้น',
            angle: '90° / 90°',
            formula: fixedBayW,
          ),
          CutPieceSpec(
            section: 'คิ้วกระจกช่องแสงบน',
            code: 'ฝาแบ็คสั้น',
            name: 'คิ้วกระจกช่องแสงบนกลางเหนือประตูคู่ (แนวนอน)',
            stockMm: 6400,
            qty: 4,
            qtyText: '4 ชิ้น',
            angle: '90° / 90°',
            formula: topCenterBayW,
          ),
        ] else
          CutPieceSpec(
            section: 'คิ้วกระจกช่องแสงบน',
            code: 'ฝาแบ็คสั้น',
            name: 'คิ้วกระจกช่องแสงบน (แนวนอน)',
            stockMm: 6400,
            qty: topBays * 2,
            qtyText: '${topBays * 2} ชิ้น',
            angle: '90° / 90°',
            formula: topBayW,
          ),
      ],
      // Door leaves
      CutPieceSpec(
        section: 'กรอบบานประตูสวิง',
        code: 'เสาบานสวิง (เสาตั้ง)',
        name: 'เสาหลังบานสวิง',
        stockMm: 6400,
        qty: doors,
        qtyText: '$doors ชิ้น',
        angle: '90° / 90°',
        formula: doorH,
      ),
      CutPieceSpec(
        section: 'กรอบบานประตูสวิง',
        code: 'เสากุญแจบานสวิง (เสาตั้ง)',
        name: 'เสาหน้ากุญแจบานสวิง',
        stockMm: 6400,
        qty: doors,
        qtyText: '$doors ชิ้น',
        angle: '90° / 90°',
        formula: doorH,
      ),
      CutPieceSpec(
        section: 'กรอบบานประตูสวิง',
        code: 'ขวางบนบานสวิง',
        name: 'ขวางบนบานสวิง',
        stockMm: 6400,
        qty: doors,
        qtyText: '$doors ชิ้น',
        angle: '90° / 90°',
        formula: doorLeafW,
      ),
      CutPieceSpec(
        section: 'กรอบบานประตูสวิง',
        code: 'ขวางล่างบานสวิง',
        name: 'ขวางล่างบานสวิง',
        stockMm: 6400,
        qty: doors,
        qtyText: '$doors ชิ้น',
        angle: '90° / 90°',
        formula: doorLeafW,
      ),
      if (hasMidRail)
        CutPieceSpec(
          section: 'อกไก่กลางประตูสวิง',
          code: 'ขวางบนบานสวิง',
          name: 'อกไก่คาดกลางประตูสวิง',
          stockMm: 6400,
          qty: doors,
          qtyText: '$doors ชิ้น',
          angle: '90° / 90°',
          formula: doorLeafW,
        ),
      if (isGridDoor) ...[
        CutPieceSpec(
          section: 'เส้นแบ่งตารางลูกฟักประตู',
          code: 'ฝาแบ็คสั้น',
          name: 'คิ้วแบ่งตารางประตู (แนวนอน 4 ชั้น · ซ้าย-ขวา)',
          stockMm: 6400,
          qty: 8,
          qtyText: '8 ชิ้น',
          angle: '90° / 90°',
          formula: '(($doorGlassW) - 44) / 2',
        ),
        CutPieceSpec(
          section: 'เส้นแบ่งตารางลูกฟักประตู',
          code: 'ฝาแบ็คสั้น',
          name: 'คิ้วแบ่งตารางประตู (แนวตั้ง)',
          stockMm: 6400,
          qty: 1,
          qtyText: '1 ชิ้น',
          angle: '90° / 90°',
          formula: '($doorFullGlassH) - 16',
        ),
      ],
      if (!isFullSlat) ...[
        CutPieceSpec(
          section: 'อลูมิเนียมวัดตัดตามจริง',
          code: 'คิ้วสวิง',
          name: 'คิ้วสวิงแนวตั้ง · วัดตามจริง',
          stockMm: 0,
          qty: doors * (isSplitTwoPaneDoor ? 4 : 2),
          qtyText: '${doors * (isSplitTwoPaneDoor ? 4 : 2)} ชิ้น',
          angle: '-',
          formula: 'วัดตามจริง',
        ),
        CutPieceSpec(
          section: 'อลูมิเนียมวัดตัดตามจริง',
          code: 'คิ้วสวิง',
          name: 'คิ้วสวิงแนวนอน · วัดตามจริง',
          stockMm: 0,
          qty: doors * (isSplitTwoPaneDoor ? 4 : 2),
          qtyText: '${doors * (isSplitTwoPaneDoor ? 4 : 2)} ชิ้น',
          angle: '-',
          formula: 'วัดตามจริง',
        ),
      ],
      CutPieceSpec(
        section: 'อุปกรณ์ยึดมุม',
        code: 'ฉากข้อต่อ',
        name: 'ฉากข้อต่อ 1×1 นิ้ว',
        stockMm: 6400,
        qty: swingCleats,
        qtyText: '$swingCleats ชิ้น',
        angle: '90° / 90°',
        formula: '95 (ค่าคงที่)',
      ),
    ];

    final glasses = <GlassPieceSpec>[
      if (!isFullSlat)
        GlassPieceSpec(
          name: (hasBottomLouver || isHalfSlat)
              ? 'กระจกบานประตูสวิง (ครึ่งบน · $doors บาน)'
              : (isSplitTwoPaneDoor
                  ? 'กระจกบานประตูสวิง (แบ่งบน-ล่าง · ${doors * 2} แผ่น)'
                  : 'กระจกบานประตูสวิง ($doors บาน)'),
          qty: isSplitTwoPaneDoor ? doors * 2 : doors,
          qtyText: '${isSplitTwoPaneDoor ? doors * 2 : doors} แผ่น',
          siteCut: false,
          wFormula: doorGlassW,
          hFormula: (hasBottomLouver || isHalfSlat)
              ? '(($doorH) * 0.55) - 70'
              : (isSplitTwoPaneDoor
                  ? '((($doorFullGlassH) - 56) / 2)'
                  : doorFullGlassH),
        ),
      if (fixedBays > 0)
        GlassPieceSpec(
          name: fixedHasBottomLouver
              ? 'กระจกช่องแสงข้างครึ่งบน ($fixedBays ช่อง)'
              : 'กระจกช่องแสงข้าง ($fixedBays ช่อง)',
          qty: fixedBays,
          qtyText: '$fixedBays แผ่น',
          siteCut: false,
          wFormula: '$fixedBayW - 6',
          hFormula: fixedHasBottomLouver
              ? '$fixedUpperClearH - 6'
              : '($sideH) - 51',
        ),
      if (hasTop)
        if (isAligned4TopOver2Door2Fix) ...[
          GlassPieceSpec(
            name: 'กระจกช่องแสงบนริมซ้าย-ขวา (2 ช่อง)',
            qty: 2,
            qtyText: '2 แผ่น',
            siteCut: false,
            wFormula: '$fixedBayW - 6',
            hFormula: '$topH - 6',
          ),
          GlassPieceSpec(
            name: 'กระจกช่องแสงบนกลางเหนือประตูคู่ (2 ช่อง)',
            qty: 2,
            qtyText: '2 แผ่น',
            siteCut: false,
            wFormula: '($topCenterBayW) - 6',
            hFormula: '$topH - 6',
          ),
        ] else
          GlassPieceSpec(
            name: 'กระจกช่องแสงบน ($topBays ช่อง)',
            qty: topBays,
            qtyText: '$topBays แผ่น',
            siteCut: false,
            wFormula: '$topBayW - 6',
            hFormula: '$topH - 6',
          ),
    ];

    return VerifiedFormulaTable(
      key: key,
      header: 'ชุดตลาด | $title',
      cuts: cuts,
      glasses: glasses,
      hardware: [
        HardwareItemSpec(
          code: 'MKT-SW-CLS',
          name: 'โช้คประตูสวิงฝังวงกบ (Diamond)',
          qtyText: '$doors ชุด',
        ),
        HardwareItemSpec(
          code: 'MKT-SW-HDL',
          name: 'มือจับสแตนเลสโค้งบานสวิง (คู่)',
          qtyText: '$doors คู่',
        ),
        if (doors >= 2)
          const HardwareItemSpec(
            code: 'MKT-SW-BLT',
            name: 'กลอนสวิงฝังสันบาน (สีบรอนซ์ SPP)',
            qtyText: '2 ชุด',
          ),
        const HardwareItemSpec(
          code: 'MKT-SW-LCK',
          name: 'ชุดกุญแจคอม้าบานสวิง',
          qtyText: '1 ชุด',
        ),
        if (louverSets > 0)
          HardwareItemSpec(
            code: 'MKT-LOUV-SET',
            name: 'ชุดใบเกล็ด / แผ่นลูกฟักอลูมิเนียมชุดตลาด',
            qtyText: '$louverSets ชุด',
          ),
        const HardwareItemSpec(
          code: 'GEN-SIL-01',
          name: 'ซิลิโคนยาแนว / PU',
          qtyText: '1 หลอด',
        ),
      ],
    );
  }

  // ===========================================================================
  // 5. MARKET Framed Auto Door (7 official patterns from Album 06)
  // ===========================================================================
  static VerifiedFormulaTable _resolveMarketAutoDoor(
    String key,
    String title,
  ) {
    final code = key.split(':').length > 1 ? key.split(':')[1] : '05';
    int movingDoors = 2;
    int fixedBays = 0;
    int topBays = 0;
    bool hasLouver = false;

    switch (code) {
      case '01':
        movingDoors = 2;
        hasLouver = true;
        break;
      case '02':
        movingDoors = 1;
        hasLouver = true;
        break;
      case '03':
        movingDoors = 2;
        fixedBays = 2;
        topBays = 3;
        break;
      case '04':
        movingDoors = 2;
        fixedBays = 2;
        break;
      case '05':
        movingDoors = 2;
        break;
      case '06':
        movingDoors = 1;
        break;
      case '07':
        movingDoors = 1;
        fixedBays = 1;
        break;
    }

    final totalCols = movingDoors + fixedBays;
    final hasTop = topBays > 0;
    final String mainZoneH = hasTop ? 'H1' : 'H';
    final String doorH = '$mainZoneH - 65';
    final String leafRailW = fixedBays > 0
        ? '((W / $totalCols) - 75)'
        : (movingDoors == 2 ? '(W - 120) / 2' : 'W - 100');
    // Glass enters +7.5 mm into left and right vertical stiles (leafRailW + 15 mm)
    final String leafGlassW = fixedBays > 0
        ? '((W / $totalCols) - 60)'
        : (movingDoors == 2 ? '(W - 90) / 2' : 'W - 85');
    final String fixedClearW = fixedBays > 0
        ? '((W / $totalCols) - 90)'
        : '0';
    final String fixedClearH = '$mainZoneH - 90';
    final String topH = '(H - H1) - 90';
    final String topW =
        topBays > 1 ? '(W - ${90 + (topBays - 1) * 45}) / $topBays' : 'W - 90';
    final int autoCleats =
        fixedBays * 4 + (hasTop ? 4 + (topBays - 1) * 2 : 0);
    final int trackPieces = fixedBays > 0 ? 1 : 2;

    final cuts = <CutPieceSpec>[
      CutPieceSpec(
        section: 'รางออโต้ดอร์',
        code: 'รางแขวนบน (รางแขวนใหญ่)',
        name: fixedBays > 0
            ? 'รางแขวนบนประตูออโต้ (รางใหญ่)'
            : 'รางแขวนบนประตูออโต้ (รางใหญ่ · ช่วงเปิด+ระยะเลื่อนรวม 2×W)',
        stockMm: 6400,
        qty: trackPieces,
        qtyText: '$trackPieces ชิ้น',
        angle: '90° / 90°',
        formula: 'W',
      ),
      CutPieceSpec(
        section: 'รางออโต้ดอร์',
        code: 'รางแขวนบน (กล่องรางแขวน)',
        name: fixedBays > 0
            ? 'กล่องครอบรางออโต้ดอร์'
            : 'กล่องครอบรางออโต้ดอร์ (ช่วงเปิด+ระยะเลื่อนรวม 2×W)',
        stockMm: 6400,
        qty: trackPieces,
        qtyText: '$trackPieces ชิ้น',
        angle: '90° / 90°',
        formula: 'W',
      ),
      CutPieceSpec(
        section: 'กรอบบานเลื่อนออโต้',
        code: 'เสากุญแจบานเลื่อน (เสาตั้ง)',
        name: 'เสาตั้งกรอบบานออโต้',
        stockMm: 6400,
        qty: movingDoors * 2,
        qtyText: '${movingDoors * 2} ชิ้น',
        angle: '90° / 90°',
        formula: doorH,
      ),
      CutPieceSpec(
        section: 'กรอบบานเลื่อนออโต้',
        code: 'ขวางบน / ขวางล่าง',
        name: 'ขวางบน-ล่างกรอบบานออโต้',
        stockMm: 6400,
        qty: movingDoors * 2,
        qtyText: '${movingDoors * 2} ชิ้น',
        angle: '90° / 90°',
        formula: leafRailW,
      ),
      if (hasLouver)
        CutPieceSpec(
          section: 'อกไก่แบ่งลูกฟักล่าง',
          code: 'ขวางบน / ขวางล่าง',
          name: 'ขวางแบ่งลูกฟักล่างบานออโต้',
          stockMm: 6400,
          qty: movingDoors,
          qtyText: '$movingDoors ชิ้น',
          angle: '90° / 90°',
          formula: leafRailW,
        ),
      if (fixedBays > 0) ...[
        CutPieceSpec(
          section: 'ช่องแสงข้างติดตาย',
          code: 'กล่องเรียบแนวตั้ง',
          name: 'เสาวงกบช่องแสงข้าง (กล่องเรียบ)',
          stockMm: 6400,
          qty: fixedBays * 2,
          qtyText: '${fixedBays * 2} ชิ้น',
          angle: '90° / 90°',
          formula: mainZoneH,
        ),
        CutPieceSpec(
          section: 'ช่องแสงข้างติดตาย',
          code: 'กล่องเรียบแนวขวางบน',
          name: 'ขวางบนช่องแสงข้าง (กล่องเรียบ)',
          stockMm: 6400,
          qty: fixedBays,
          qtyText: '$fixedBays ชิ้น',
          angle: '90° / 90°',
          formula: fixedClearW,
        ),
        CutPieceSpec(
          section: 'ช่องแสงข้างติดตาย',
          code: 'กล่องเรียบแนวขวางล่าง',
          name: 'ขวางล่างช่องแสงข้าง (กล่องเรียบ)',
          stockMm: 6400,
          qty: fixedBays,
          qtyText: '$fixedBays ชิ้น',
          angle: '90° / 90°',
          formula: fixedClearW,
        ),
        CutPieceSpec(
          section: 'คิ้วกระจกช่องแสงข้าง',
          code: 'ฝาแบ็คสั้น',
          name: 'คิ้วกระจกช่องแสงข้าง (แนวตั้ง)',
          stockMm: 6400,
          qty: fixedBays * 2,
          qtyText: '${fixedBays * 2} ชิ้น',
          angle: '90° / 90°',
          formula: fixedClearH,
        ),
        CutPieceSpec(
          section: 'คิ้วกระจกช่องแสงข้าง',
          code: 'ฝาแบ็คสั้น',
          name: 'คิ้วกระจกช่องแสงข้าง (แนวนอน)',
          stockMm: 6400,
          qty: fixedBays * 2,
          qtyText: '${fixedBays * 2} ชิ้น',
          angle: '90° / 90°',
          formula: fixedClearW,
        ),
      ],
      if (hasTop) ...[
        const CutPieceSpec(
          section: 'ช่องแสงบน',
          code: 'กล่องเรียบแนวตั้ง',
          name: 'เสาข้างช่องแสงบน (กล่องเรียบ)',
          stockMm: 6400,
          qty: 2,
          qtyText: '2 ชิ้น',
          angle: '90° / 90°',
          formula: 'H - H1',
        ),
        const CutPieceSpec(
          section: 'ช่องแสงบน',
          code: 'กล่องเรียบแนวขวางบน',
          name: 'กล่องเรียบวงกบช่องแสงบน (บน-ล่าง)',
          stockMm: 6400,
          qty: 2,
          qtyText: '2 ชิ้น',
          angle: '90° / 90°',
          formula: 'W - 90',
        ),
        if (topBays > 1)
          CutPieceSpec(
            section: 'ช่องแสงบน',
            code: 'กล่อง 1.6 นิ้ว ตั้ง / เสาข้างวงกบ',
            name: 'เสาแบ่งช่องแสงบน',
            stockMm: 6400,
            qty: topBays - 1,
            qtyText: '${topBays - 1} ชิ้น',
            angle: '90° / 90°',
            formula: topH,
          ),
        CutPieceSpec(
          section: 'คิ้วกระจกช่องแสงบน',
          code: 'ฝาแบ็คสั้น',
          name: 'คิ้วกระจกช่องแสงบน (แนวตั้ง)',
          stockMm: 6400,
          qty: topBays * 2,
          qtyText: '${topBays * 2} ชิ้น',
          angle: '90° / 90°',
          formula: topH,
        ),
        CutPieceSpec(
          section: 'คิ้วกระจกช่องแสงบน',
          code: 'ฝาแบ็คสั้น',
          name: 'คิ้วกระจกช่องแสงบน (แนวนอน)',
          stockMm: 6400,
          qty: topBays * 2,
          qtyText: '${topBays * 2} ชิ้น',
          angle: '90° / 90°',
          formula: topW,
        ),
      ],
      if (autoCleats > 0)
        CutPieceSpec(
          section: 'อุปกรณ์ยึดมุม',
          code: 'ฉากข้อต่อ',
          name: 'ฉากข้อต่อ 1×1 นิ้ว',
          stockMm: 6400,
          qty: autoCleats,
          qtyText: '$autoCleats ชิ้น',
          angle: '90° / 90°',
          formula: '95 (ค่าคงที่)',
        ),
    ];

    return VerifiedFormulaTable(
      key: key,
      header: 'ชุดตลาด (ออโต้ดอร์มีเฟรม) | $title',
      cuts: cuts,
      glasses: [
        GlassPieceSpec(
          name: hasLouver
              ? 'กระจกบานเลื่อนออโต้ครึ่งบน ($movingDoors บาน)'
              : 'กระจกบานเลื่อนออโต้ ($movingDoors บาน)',
          qty: movingDoors,
          qtyText: '$movingDoors แผ่น',
          siteCut: false,
          wFormula: leafGlassW,
          hFormula: hasLouver ? '(($doorH) * 0.62) - 70' : '$mainZoneH - 155',
        ),
        if (fixedBays > 0)
          GlassPieceSpec(
            name: 'กระจกช่องแสงข้าง ($fixedBays แผ่น)',
            qty: fixedBays,
            qtyText: '$fixedBays แผ่น',
            siteCut: false,
            wFormula: '$fixedClearW - 6',
            hFormula: '$fixedClearH - 6',
          ),
        if (hasTop)
          GlassPieceSpec(
            name: 'กระจกช่องแสงบน ($topBays ช่อง)',
            qty: topBays,
            qtyText: '$topBays แผ่น',
            siteCut: false,
            wFormula: '$topW - 6',
            hFormula: '$topH - 6',
          ),
      ],
      hardware: [
        HardwareItemSpec(
          code: movingDoors == 2 ? 'AUTO-OP-2' : 'AUTO-OP-1',
          name: movingDoors == 2
              ? 'ชุดรางและมอเตอร์ประตูออโต้ (บานคู่)'
              : 'ชุดรางและมอเตอร์ประตูออโต้ (บานเดี่ยว)',
          qtyText: '1 ชุด',
        ),
        const HardwareItemSpec(
          code: 'AUTO-SNS',
          name: 'เซนเซอร์เปิดประตูอัตโนมัติ (หน้า-หลัง)',
          qtyText: '2 ตัว',
        ),
        HardwareItemSpec(
          code: 'AUTO-GUIDE',
          name: 'ตัวประคองพื้นบานเลื่อนออโต้',
          qtyText: '$movingDoors ตัว',
        ),
        if (hasLouver)
          HardwareItemSpec(
            code: 'MKT-LOUV-SET',
            name: 'ชุดใบเกล็ด / แผ่นลูกฟักอลูมิเนียมชุดตลาด',
            qtyText: '$movingDoors ชุด',
          ),
        const HardwareItemSpec(
          code: 'GEN-SIL-01',
          name: 'ซิลิโคนยาแนว / PU',
          qtyText: '1 หลอด',
        ),
      ],
    );
  }

  // ===========================================================================
  // 6. Cat 5 Frameless Auto Door — VVP & RP (5 official patterns from Album 07)
  // ===========================================================================
  static VerifiedFormulaTable _resolveFramelessAutoDoor(
    String key,
    String title,
  ) {
    final parts = key.split(':'); // c5_auto:<BRAND>:<01..05>
    final brandKey = parts.length > 1 ? parts[1] : 'VVP';
    final code = parts.length > 2 ? parts[2] : '03';
    final isRp = brandKey.toUpperCase() == 'RP';

    int movingDoors = 2;
    int leftFixed = 1;
    int rightFixed = 1;

    switch (code) {
      case '01':
        movingDoors = 2;
        leftFixed = 2;
        rightFixed = 3;
        break;
      case '02':
        movingDoors = 2;
        leftFixed = 2;
        rightFixed = 2;
        break;
      case '03':
        movingDoors = 2;
        leftFixed = 1;
        rightFixed = 1;
        break;
      case '04':
        movingDoors = 1;
        leftFixed = 0;
        rightFixed = 1;
        break;
      case '05':
        movingDoors = 2;
        leftFixed = 1;
        rightFixed = 4;
        break;
    }

    final totalPanels = movingDoors + leftFixed + rightFixed;
    final fixedTotal = leftFixed + rightFixed;
    final clampCode = isRp ? 'BL-201' : 'GC-502';

    return VerifiedFormulaTable(
      key: key,
      header: '$brandKey บานเปลือยออโต้ | $title',
      cuts: const [],
      glasses: [
        GlassPieceSpec(
          name: 'กระจกเทมเปอร์บานเลื่อนออโต้ ($movingDoors บาน)',
          qty: movingDoors,
          qtyText: '$movingDoors แผ่น',
          siteCut: false,
          wFormula: '(W / $totalPanels) + 25',
          hFormula: 'H - 22',
        ),
        GlassPieceSpec(
          name: 'กระจกเทมเปอร์บานติดตายข้าง ($fixedTotal แผ่น)',
          qty: fixedTotal,
          qtyText: '$fixedTotal แผ่น',
          siteCut: false,
          wFormula: '(W / $totalPanels) - 6',
          hFormula: 'H - 12',
        ),
      ],
      hardware: [
        HardwareItemSpec(
          code: movingDoors == 2 ? 'AUTO-OP-2' : 'AUTO-OP-1',
          name: movingDoors == 2
              ? 'ชุดรางและมอเตอร์ประตูออโต้ (บานคู่)'
              : 'ชุดรางและมอเตอร์ประตูออโต้ (บานเดี่ยว)',
          qtyText: '1 ชุด',
        ),
        const HardwareItemSpec(
          code: 'AUTO-SNS',
          name: 'เซนเซอร์เปิดประตูอัตโนมัติ (หน้า-หลัง)',
          qtyText: '2 ตัว',
        ),
        HardwareItemSpec(
          code: 'AUTO-CLMP',
          name: 'ชุดตัวหนีบแขวนกระจกบานเปลือยออโต้',
          qtyText: '$movingDoors ชุด',
        ),
        HardwareItemSpec(
          code: 'AUTO-GUIDE',
          name: 'ตัวประคองพื้นบานเลื่อนออโต้',
          qtyText: '$movingDoors ตัว',
        ),
        HardwareItemSpec(
          code: clampCode,
          name: 'ตัวหนีบกระจกติดตายผนัง-พื้น ($brandKey)',
          qtyText: '${fixedTotal * 4} ตัว',
        ),
        const HardwareItemSpec(
          code: 'GEN-SIL-01',
          name: 'ซิลิโคนใสงานกระจกเทมเปอร์',
          qtyText: '2 หลอด',
        ),
      ],
    );
  }
}
