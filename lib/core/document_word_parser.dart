import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../models/word.dart';

class DocumentParseResult {
  final List<Word> words;
  final int skippedLines;
  final String detectedFormat;

  const DocumentParseResult({
    required this.words,
    required this.skippedLines,
    required this.detectedFormat,
  });
}

/// 离线多格式词表解析器：
/// 原生支持 Word (.docx / .doc)、Excel (.xlsx)、Markdown (.md)、TXT/TSV (.txt/.tsv) 与 CSV (.csv)
class DocumentWordParser {
  static final RegExp _leadingIndexRegex = RegExp(
    r'^\s*(?:\(\d+\)|（\d+）|\[\d+\]|【\d+】|\d+[\.\、\)\）\s]+|[•·\-—\*]\s+)',
  );

  static final RegExp _phoneticRegex = RegExp(
    r'(\/[^\/\r\n]{1,45}\/|\[[^\]\r\n]{1,45}\])',
  );

  static final RegExp _posPrefixRegex = RegExp(
    r'^((?:n|v|vt|vi|adj|adv|prep|conj|pron|num|art|int|aux|modal|pl|abbr)\.(?:\/(?:n|v|vt|vi|adj|adv|prep|conj)\.)*)\s*',
    caseSensitive: false,
  );

  static final RegExp _purePosRegex = RegExp(
    r'^(?:n|v|vt|vi|adj|adv|prep|conj|pron|num|art|int|aux|n\.\/v)\.?$',
    caseSensitive: false,
  );

  static final RegExp _englishWordRegex = RegExp(
    r"^[A-Za-z][A-Za-z0-9\-'’\s]{0,48}$",
  );

  static final RegExp _hasChineseRegex = RegExp(r'[\u4e00-\u9fff]');

  static final RegExp _inlineWordLineRegex = RegExp(
    r"^([A-Za-z][A-Za-z\-']*(?:\s+[A-Za-z][A-Za-z\-']*){0,3})\s+(.+)$",
  );

  /// 根据文件名与二进制字节流自动识别格式并提取词条列表
  static DocumentParseResult parseBytes({
    required Uint8List bytes,
    required String fileName,
  }) {
    final lowerName = fileName.toLowerCase().trim();
    final ext = lowerName.contains('.') ? lowerName.split('.').last : '';

    // 检查是否为 ZIP 容器（.docx / .xlsx 均以 PK\x03\x04 开头）
    final isZip = bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        bytes[2] == 0x03 &&
        bytes[3] == 0x04;

    if (ext == 'docx' || (isZip && ext != 'xlsx')) {
      final archive = ZipDecoder().decodeBytes(bytes, verify: false);
      if (archive.findFile('word/document.xml') != null) {
        return _parseDocxArchive(archive);
      }
      if (archive.findFile('xl/workbook.xml') != null) {
        return _parseXlsxArchive(archive);
      }
    }

    if (ext == 'xlsx' || isZip) {
      final archive = ZipDecoder().decodeBytes(bytes, verify: false);
      if (archive.findFile('xl/workbook.xml') != null) {
        return _parseXlsxArchive(archive);
      }
      if (archive.findFile('word/document.xml') != null) {
        return _parseDocxArchive(archive);
      }
    }

    if (ext == 'doc') {
      return _parseLegacyDocBytes(bytes);
    }

    final text = _decodeTextBytes(bytes);
    if (ext == 'csv') {
      return _parseCsvText(text);
    }
    if (ext == 'md') {
      return _parseTextOrMarkdown(text, formatLabel: 'Markdown');
    }
    if (ext == 'tsv') {
      return _parseTextOrMarkdown(text, formatLabel: 'TSV');
    }
    return _parseTextOrMarkdown(text, formatLabel: 'TXT');
  }

  /// 解析 Word (.docx) 文档：同时支持 Word 表格词表与自由段落/双行词表
  static DocumentParseResult _parseDocxArchive(Archive archive) {
    final docFile = archive.findFile('word/document.xml');
    if (docFile == null) {
      throw const FormatException('无效的 Word (.docx) 文件：缺少 word/document.xml');
    }

    final xmlString = utf8.decode(
      docFile.readBytes() ?? Uint8List(0),
      allowMalformed: true,
    );
    final document = XmlDocument.parse(xmlString);

    final List<Word> extracted = [];
    final Set<String> seenSpellings = {};
    int skipped = 0;

    final body = document.findAllElements('w:body').firstOrNull ??
        document.rootElement;

    final List<String> freeParagraphs = [];

    for (final node in body.children.whereType<XmlElement>()) {
      if (node.name.qualified == 'w:tbl' || node.name.local == 'tbl') {
        // 先处理已积累的段落
        if (freeParagraphs.isNotEmpty) {
          final paraRes = _parseFreeParagraphList(
            freeParagraphs,
            sourceTag: 'Word导入',
          );
          for (final w in paraRes.words) {
            if (seenSpellings.add(w.spelling.toLowerCase())) {
              extracted.add(w);
            }
          }
          skipped += paraRes.skippedLines;
          freeParagraphs.clear();
        }

        // 解析整个 Word 表格
        final List<List<String>> tableRows = [];
        for (final tr in node.children
            .whereType<XmlElement>()
            .where((e) => e.name.local == 'tr')) {
          final List<String> cells = [];
          for (final tc in tr.children
              .whereType<XmlElement>()
              .where((e) => e.name.local == 'tc')) {
            cells.add(_extractDocxElementText(tc).trim());
          }
          if (cells.any((c) => c.isNotEmpty)) {
            tableRows.add(cells);
          }
        }

        final tblRes = _parseStructuredRows(tableRows, sourceTag: 'Word导入');
        for (final w in tblRes.words) {
          if (seenSpellings.add(w.spelling.toLowerCase())) {
            extracted.add(w);
          }
        }
        skipped += tblRes.skippedLines;
      } else if (node.name.local == 'p') {
        final line = _extractDocxParagraphText(node).trim();
        if (line.isNotEmpty) {
          freeParagraphs.add(line);
        }
      }
    }

    if (freeParagraphs.isNotEmpty) {
      final paraRes = _parseFreeParagraphList(
        freeParagraphs,
        sourceTag: 'Word导入',
      );
      for (final w in paraRes.words) {
        if (seenSpellings.add(w.spelling.toLowerCase())) {
          extracted.add(w);
        }
      }
      skipped += paraRes.skippedLines;
    }

    return DocumentParseResult(
      words: extracted,
      skippedLines: skipped,
      detectedFormat: 'Word (.docx)',
    );
  }

  static String _extractDocxElementText(XmlElement element) {
    final paragraphs = element
        .findAllElements('w:p')
        .toList();
    if (paragraphs.isEmpty) {
      final fallback = element
          .descendants
          .whereType<XmlElement>()
          .where((e) => e.name.local == 't')
          .map((e) => e.innerText)
          .join();
      return fallback;
    }
    return paragraphs
        .map(_extractDocxParagraphText)
        .where((s) => s.trim().isNotEmpty)
        .join(' ');
  }

  static String _extractDocxParagraphText(XmlElement pElement) {
    final StringBuffer buffer = StringBuffer();
    for (final desc in pElement.descendants.whereType<XmlElement>()) {
      final local = desc.name.local;
      if (local == 't') {
        buffer.write(desc.innerText);
      } else if (local == 'tab') {
        buffer.write('\t');
      } else if (local == 'br' || local == 'cr') {
        buffer.write('\n');
      }
    }
    return buffer.toString();
  }

  /// 解析 Excel (.xlsx) 工作簿
  static DocumentParseResult _parseXlsxArchive(Archive archive) {
    // 1. 读取 xl/sharedStrings.xml
    final List<String> sharedStrings = [];
    final sharedFile = archive.findFile('xl/sharedStrings.xml');
    if (sharedFile != null) {
      final xmlStr = utf8.decode(
        sharedFile.readBytes() ?? Uint8List(0),
        allowMalformed: true,
      );
      final doc = XmlDocument.parse(xmlStr);
      for (final si in doc.rootElement.children
          .whereType<XmlElement>()
          .where((e) => e.name.local == 'si')) {
        final text = si
            .descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 't')
            .map((e) => e.innerText)
            .join();
        sharedStrings.add(text);
      }
    }

    // 2. 遍历所有 sheet
    final sheetFiles = archive.files
        .where(
          (f) =>
              f.isFile &&
              f.name.startsWith('xl/worksheets/sheet') &&
              f.name.endsWith('.xml'),
        )
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));

    final List<Word> extracted = [];
    final Set<String> seenSpellings = {};
    int skipped = 0;

    for (final sheet in sheetFiles) {
      final xmlStr = utf8.decode(
        sheet.readBytes() ?? Uint8List(0),
        allowMalformed: true,
      );
      final doc = XmlDocument.parse(xmlStr);
      final List<List<String>> rows = [];

      for (final rowEl in doc
          .descendants
          .whereType<XmlElement>()
          .where((e) => e.name.local == 'row')) {
        final Map<int, String> colMap = {};
        int maxCol = -1;
        int sequentialCol = 0;

        for (final cEl in rowEl.children
            .whereType<XmlElement>()
            .where((e) => e.name.local == 'c')) {
          final refAttr = cEl.getAttribute('r');
          final colIdx = refAttr != null
              ? _excelColToIndex(refAttr)
              : sequentialCol;
          sequentialCol = colIdx + 1;
          if (colIdx > maxCol) maxCol = colIdx;

          final typeAttr = cEl.getAttribute('t');
          String cellValue = '';
          if (typeAttr == 's') {
            final vText = cEl.children
                .whereType<XmlElement>()
                .where((e) => e.name.local == 'v')
                .map((e) => e.innerText)
                .firstOrNull;
            final idx = int.tryParse(vText ?? '');
            if (idx != null && idx >= 0 && idx < sharedStrings.length) {
              cellValue = sharedStrings[idx];
            }
          } else if (typeAttr == 'inlineStr') {
            cellValue = cEl
                .descendants
                .whereType<XmlElement>()
                .where((e) => e.name.local == 't')
                .map((e) => e.innerText)
                .join();
          } else {
            cellValue = cEl.children
                    .whereType<XmlElement>()
                    .where((e) => e.name.local == 'v')
                    .map((e) => e.innerText)
                    .firstOrNull ??
                '';
          }
          colMap[colIdx] = cellValue.trim();
        }

        if (maxCol >= 0) {
          final rowCells = List<String>.generate(
            maxCol + 1,
            (index) => colMap[index] ?? '',
          );
          if (rowCells.any((c) => c.isNotEmpty)) {
            rows.add(rowCells);
          }
        }
      }

      final sheetRes = _parseStructuredRows(rows, sourceTag: 'Excel导入');
      for (final w in sheetRes.words) {
        if (seenSpellings.add(w.spelling.toLowerCase())) {
          extracted.add(w);
        }
      }
      skipped += sheetRes.skippedLines;
    }

    return DocumentParseResult(
      words: extracted,
      skippedLines: skipped,
      detectedFormat: 'Excel (.xlsx)',
    );
  }

  static int _excelColToIndex(String cellRef) {
    int col = 0;
    for (int i = 0; i < cellRef.length; i++) {
      final code = cellRef.codeUnitAt(i);
      if (code >= 65 && code <= 90) {
        col = col * 26 + (code - 64);
      } else if (code >= 97 && code <= 122) {
        col = col * 26 + (code - 96);
      } else {
        break;
      }
    }
    return col > 0 ? col - 1 : 0;
  }

  /// 尽力解析旧版 .doc（兼容伪装为 .doc 的 XML / HTML / 纯文本，以及 OLE2 UTF-16LE 文本提取）
  static DocumentParseResult _parseLegacyDocBytes(Uint8List bytes) {
    // 1. 检查是否为文本/HTML/XML 伪装的 .doc
    final headStr = utf8.decode(
      bytes.sublist(0, bytes.length < 256 ? bytes.length : 256),
      allowMalformed: true,
    );
    if (headStr.contains('<?xml') ||
        headStr.contains('<html') ||
        headStr.contains('<w:wordDocument')) {
      final fullXmlOrHtml = _decodeTextBytes(bytes);
      final stripped = fullXmlOrHtml
          .replaceAll(RegExp(r'<\/(?:p|tr|div|li|br)\s*>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'<\/(?:td|th)\s*>', caseSensitive: false), '\t')
          .replaceAll(RegExp(r'<[^>]+>'), ' ');
      final res = _parseTextOrMarkdown(stripped, formatLabel: 'Word (.doc)');
      if (res.words.isNotEmpty) return res;
    }

    // 2. OLE2 二进制 .doc (D0 CF 11 E0)：提取连续的 UTF-16LE 可打印段落
    final StringBuffer utf16Buf = StringBuffer();
    int consecutivePrintable = 0;
    final StringBuffer currentChunk = StringBuffer();

    for (int i = 0; i + 1 < bytes.length; i += 2) {
      final code = bytes[i] | (bytes[i + 1] << 8);
      final isAsciiPrintable =
          (code >= 0x20 && code <= 0x7E) || code == 0x09 || code == 0x0A || code == 0x0D;
      final isCjkOrIpa = (code >= 0x0250 && code <= 0x02AF) ||
          (code >= 0x2000 && code <= 0x206F) ||
          (code >= 0x3000 && code <= 0x303F) ||
          (code >= 0x4E00 && code <= 0x9FFF) ||
          (code >= 0xFF00 && code <= 0xFFEF);

      if (isAsciiPrintable || isCjkOrIpa) {
        currentChunk.writeCharCode(code);
        consecutivePrintable++;
      } else {
        if (consecutivePrintable >= 6) {
          utf16Buf.writeln(currentChunk.toString());
        }
        currentChunk.clear();
        consecutivePrintable = 0;
      }
    }
    if (consecutivePrintable >= 6) {
      utf16Buf.writeln(currentChunk.toString());
    }

    final extractedText = utf16Buf.toString().replaceAll('\r', '\n');
    final res = _parseTextOrMarkdown(extractedText, formatLabel: 'Word (.doc)');
    if (res.words.isEmpty) {
      throw const FormatException(
        '未能从旧版二进制 .doc 中提取出有效词条，建议在 Word 或 WPS 中另存为 .docx 格式后再导入',
      );
    }
    return res;
  }

  /// 解析 CSV 文本
  static DocumentParseResult _parseCsvText(String csvContent) {
    final lines = const LineSplitter()
        .convert(csvContent)
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    final rows = lines.map(_parseCsvLine).toList();
    final res = _parseStructuredRows(rows, sourceTag: 'CSV导入');
    return DocumentParseResult(
      words: res.words,
      skippedLines: res.skippedLines,
      detectedFormat: 'CSV',
    );
  }

  /// 解析 TXT / TSV / Markdown 词表（兼容 Markdown 表格、Tab 分隔、自由排版行与双行词表）
  static DocumentParseResult _parseTextOrMarkdown(
    String content, {
    required String formatLabel,
  }) {
    final rawLines = const LineSplitter()
        .convert(content)
        .map((l) => l.replaceAll('\ufeff', '').trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final List<List<String>> mdTableRows = [];
    final List<String> freeLines = [];

    for (final line in rawLines) {
      if (line.startsWith('|') && line.endsWith('|') && line.length > 2) {
        final inner = line.substring(1, line.length - 1);
        final cells = inner.split('|').map((c) => c.trim()).toList();
        // 跳过 Markdown 表格分隔线 |---|---|
        final isDivider = cells.every(
          (c) => c.isEmpty || RegExp(r'^:?-{2,}:?$').hasMatch(c),
        );
        if (!isDivider) {
          mdTableRows.add(cells);
        }
      } else {
        freeLines.add(line);
      }
    }

    final List<Word> allWords = [];
    final Set<String> seen = {};
    int skipped = 0;

    if (mdTableRows.isNotEmpty) {
      final tblRes =
          _parseStructuredRows(mdTableRows, sourceTag: '$formatLabel导入');
      for (final w in tblRes.words) {
        if (seen.add(w.spelling.toLowerCase())) allWords.add(w);
      }
      skipped += tblRes.skippedLines;
    }

    if (freeLines.isNotEmpty) {
      // 如果大部分行包含制表符 \t，优先尝试按多列表格解析
      final tabLinesCount = freeLines.where((l) => l.contains('\t')).length;
      if (tabLinesCount >= (freeLines.length * 0.6).ceil() &&
          tabLinesCount >= 2) {
        final rows = freeLines
            .map((l) => l.split('\t').map((c) => c.trim()).toList())
            .toList();
        final tabRes =
            _parseStructuredRows(rows, sourceTag: '$formatLabel导入');
        for (final w in tabRes.words) {
          if (seen.add(w.spelling.toLowerCase())) allWords.add(w);
        }
        skipped += tabRes.skippedLines;
      } else {
        final freeRes = _parseFreeParagraphList(
          freeLines,
          sourceTag: '$formatLabel导入',
        );
        for (final w in freeRes.words) {
          if (seen.add(w.spelling.toLowerCase())) allWords.add(w);
        }
        skipped += freeRes.skippedLines;
      }
    }

    return DocumentParseResult(
      words: allWords,
      skippedLines: skipped,
      detectedFormat: formatLabel,
    );
  }

  /// 智能表格列映射解析（适用于 Word 表格、Excel 表格、Markdown 表格、CSV、TSV）
  static DocumentParseResult _parseStructuredRows(
    List<List<String>> rows, {
    required String sourceTag,
  }) {
    if (rows.isEmpty) {
      return const DocumentParseResult(
        words: [],
        skippedLines: 0,
        detectedFormat: 'Table',
      );
    }

    int startRow = 0;
    int? wordCol;
    int? phoneticCol;
    int? phoneticUkCol;
    int? posCol;
    int? meaningCol;
    int? exEnCol;
    int? exZhCol;
    int? tagsCol;
    int? etymologyCol;
    int? derivativesCol;
    int? exchangesCol;
    int? synAntCol;
    int? synonymsCol;
    int? antonymsCol;
    int? freqCol;
    int? cefrCol;
    int? collinsCol;

    // 1. 尝试识别首行表头
    final firstRow =
        rows.first.map((c) => c.replaceAll('\ufeff', '').trim().toLowerCase()).toList();
    bool hasHeader = false;
    for (int i = 0; i < firstRow.length; i++) {
      final h = firstRow[i];
      if (const [
        'spelling',
        'word',
        'english',
        'vocab',
        '单词',
        '英文',
        '词汇',
        '词条',
      ].contains(h)) {
        wordCol = i;
        hasHeader = true;
      } else if (const ['phonetic', 'ipa', 'pronunciation', '音标', '发音', '美音', '美式音标']
          .contains(h)) {
        phoneticCol = i;
        hasHeader = true;
      } else if (const ['phonetic_uk', 'uk', '英音', '英式音标'].contains(h)) {
        phoneticUkCol = i;
      } else if (const ['part_of_speech', 'pos', '词性'].contains(h)) {
        posCol = i;
        hasHeader = true;
      } else if (const [
        'meaning',
        'definition',
        'translation',
        'chinese',
        '释义',
        '中文',
        '意思',
        '含义',
        '中文释义',
        '翻译',
      ].contains(h)) {
        meaningCol = i;
        hasHeader = true;
      } else if (const ['example_en', 'example', 'sentence', '例句', '英文例句']
          .contains(h)) {
        exEnCol = i;
      } else if (const ['example_zh', '例句翻译', '例句译文'].contains(h)) {
        exZhCol = i;
      } else if (const ['tags', 'tag', '标签', '分类'].contains(h)) {
        tagsCol = i;
      } else if (const [
        'etymology',
        'mnemonic',
        '词根',
        '词根词缀',
        '词根助记',
        '词源',
        '助记',
        '记忆法',
      ].contains(h)) {
        etymologyCol = i;
      } else if (const ['derivatives', 'derivative', '派生词', '同根词', '衍生词']
          .contains(h)) {
        derivativesCol = i;
      } else if (const ['exchanges', 'exchange', '词态变化', '词形变化', '变形']
          .contains(h)) {
        exchangesCol = i;
      } else if (const ['同反义词', '近反义词', 'synonyms_antonyms']
          .contains(h)) {
        synAntCol = i;
      } else if (const ['synonyms', 'synonym', '同义词', '近义词'].contains(h)) {
        synonymsCol = i;
      } else if (const ['antonyms', 'antonym', '反义词'].contains(h)) {
        antonymsCol = i;
      } else if (const ['freq', 'frequency', '词频', '频次', '词频排名']
          .contains(h)) {
        freqCol = i;
      } else if (const ['cefr', 'cefr等级', '等级'].contains(h)) {
        cefrCol = i;
      } else if (const ['collins', '柯林斯', '柯林斯星级'].contains(h)) {
        collinsCol = i;
      }
    }

    if (hasHeader) {
      startRow = 1;
    }

    final List<Word> words = [];
    int skipped = 0;

    for (int r = startRow; r < rows.length; r++) {
      final row = rows[r].map((c) => c.replaceAll('\ufeff', '').trim()).toList();
      if (row.every((c) => c.isEmpty)) continue;

      Word? parsed;
      if (hasHeader && wordCol != null && meaningCol != null) {
        if (wordCol < row.length && meaningCol < row.length) {
          final rawSpelling = _cleanWordCandidate(row[wordCol]);
          final rawMeaning = row[meaningCol].trim();
          if (_isValidEnglishWord(rawSpelling) && rawMeaning.isNotEmpty) {
            String phonetic = (phoneticCol != null && phoneticCol < row.length)
                ? row[phoneticCol].trim()
                : '';
            String pos = (posCol != null && posCol < row.length)
                ? row[posCol].trim()
                : '';
            String meaning = rawMeaning;

            // 如果释义里内嵌了词性（例如 "adj. 无处不在的"），自动提取词性
            if (pos.isEmpty) {
              final (extractedPos, restMeaning) = _splitPosFromMeaning(meaning);
              if (extractedPos != null) {
                pos = extractedPos;
                meaning = restMeaning;
              }
            }

            final List<WordExample> examples = [];
            if (exEnCol != null &&
                exEnCol < row.length &&
                row[exEnCol].isNotEmpty) {
              final zh = (exZhCol != null && exZhCol < row.length)
                  ? row[exZhCol]
                  : '';
              examples.add(WordExample(en: row[exEnCol], zh: zh));
            }

            List<String> tags = [sourceTag];
            if (tagsCol != null &&
                tagsCol < row.length &&
                row[tagsCol].isNotEmpty) {
              tags = row[tagsCol]
                  .split(RegExp(r'[;|/,，、]'))
                  .map((e) => e.trim())
                  .where((e) => e.isNotEmpty)
                  .toList();
            }

            final rawEtym = (etymologyCol != null && etymologyCol < row.length)
                ? row[etymologyCol].trim()
                : '';
            final etym = _isMeaningfulCell(rawEtym) ? rawEtym : null;

            final rawPhoneticUk =
                (phoneticUkCol != null && phoneticUkCol < row.length)
                    ? row[phoneticUkCol].trim()
                    : '';
            final phoneticUk =
                _isMeaningfulCell(rawPhoneticUk) ? rawPhoneticUk : null;

            final derivatives =
                (derivativesCol != null && derivativesCol < row.length)
                    ? _parseDerivativesCell(row[derivativesCol])
                    : const <String>[];

            final exchanges =
                (exchangesCol != null && exchangesCol < row.length)
                    ? _parseExchangesCell(row[exchangesCol])
                    : const <String, String>{};

            List<String> synonyms =
                (synonymsCol != null && synonymsCol < row.length)
                    ? _parseWordItemList(row[synonymsCol])
                    : <String>[];
            List<String> antonyms =
                (antonymsCol != null && antonymsCol < row.length)
                    ? _parseWordItemList(row[antonymsCol])
                    : <String>[];
            if (synAntCol != null && synAntCol < row.length) {
              final (parsedSyn, parsedAnt) = _parseSynAntCell(row[synAntCol]);
              if (synonyms.isEmpty && parsedSyn.isNotEmpty) {
                synonyms = parsedSyn;
              }
              if (antonyms.isEmpty && parsedAnt.isNotEmpty) {
                antonyms = parsedAnt;
              }
            }

            final int? freq = (freqCol != null && freqCol < row.length)
                ? int.tryParse(
                    row[freqCol].replaceAll(RegExp(r'[^0-9]'), ''),
                  )
                : null;
            final rawCefr = (cefrCol != null && cefrCol < row.length)
                ? row[cefrCol].trim().toUpperCase()
                : '';
            final String? cefr = _isMeaningfulCell(rawCefr) ? rawCefr : null;
            final int? collins = (collinsCol != null && collinsCol < row.length)
                ? int.tryParse(
                    row[collinsCol].replaceAll(RegExp(r'[^0-9]'), ''),
                  )
                : null;

            parsed = Word(
              spelling: rawSpelling,
              phonetic: phonetic.isEmpty ? '/-/' : phonetic,
              phoneticUk: phoneticUk,
              meaning: meaning,
              partOfSpeech: pos.isEmpty ? 'n./v.' : pos,
              examples: examples,
              etymology: etym,
              tags: tags.isEmpty ? [sourceTag] : tags,
              freq: freq,
              cefr: cefr,
              collins: collins,
              derivatives: derivatives,
              exchanges: exchanges,
              synonyms: synonyms,
              antonyms: antonyms,
            );
          }
        }
      } else {
        // 无表头智能列推断（兼容 [序号, 单词, 音标, 词性, 释义] 或 [单词, 释义] 等任意排列）
        parsed = _inferWordFromUnlabeledCells(row, sourceTag: sourceTag);
      }

      if (parsed != null) {
        words.add(parsed);
      } else {
        skipped++;
      }
    }

    return DocumentParseResult(
      words: words,
      skippedLines: skipped,
      detectedFormat: 'Table',
    );
  }

  /// 对无表头的表格行进行启发式特征识别
  static Word? _inferWordFromUnlabeledCells(
    List<String> rawCells, {
    required String sourceTag,
  }) {
    final cells = rawCells.map((c) => c.trim()).where((c) => c.isNotEmpty).toList();
    if (cells.isEmpty) return null;

    // 若整行只有一个非空单元格，按自由文本行尝试解析
    if (cells.length == 1) {
      return parseSingleLine(cells.first, sourceTag: sourceTag);
    }

    // 若首列是纯数字序号（如 "1", "02."），自动跳过序号列
    int idx = 0;
    if (RegExp(r'^\d+[\.\、\)]?$').hasMatch(cells[0]) && cells.length >= 3) {
      idx = 1;
    }

    final candidateWord = _cleanWordCandidate(cells[idx]);
    if (!_isValidEnglishWord(candidateWord)) {
      return null;
    }

    String phonetic = '';
    String pos = '';
    final List<String> meaningParts = [];
    String? exampleEn;
    String? exampleZh;

    for (int i = idx + 1; i < cells.length; i++) {
      final val = cells[i];
      if (phonetic.isEmpty &&
          ((val.startsWith('/') && val.endsWith('/')) ||
              (val.startsWith('[') && val.endsWith(']'))) &&
          val.length <= 48) {
        phonetic = val;
      } else if (pos.isEmpty && _purePosRegex.hasMatch(val)) {
        pos = val.endsWith('.') ? val : '$val.';
      } else if (meaningParts.isEmpty) {
        meaningParts.add(val);
      } else if (exampleEn == null &&
          !_hasChineseRegex.hasMatch(val) &&
          val.contains(' ')) {
        exampleEn = val;
      } else if (exampleEn != null &&
          exampleZh == null &&
          _hasChineseRegex.hasMatch(val)) {
        exampleZh = val;
      } else {
        meaningParts.add(val);
      }
    }

    if (meaningParts.isEmpty) return null;
    String combinedMeaning = meaningParts.join('；');

    // 从释义文本中提取可能内嵌的音标与词性
    if (phonetic.isEmpty) {
      final phMatch = _phoneticRegex.firstMatch(combinedMeaning);
      if (phMatch != null) {
        phonetic = phMatch.group(0)!;
        combinedMeaning =
            combinedMeaning.replaceFirst(phMatch.group(0)!, '').trim();
      }
    }
    if (pos.isEmpty) {
      final (extractedPos, rest) = _splitPosFromMeaning(combinedMeaning);
      if (extractedPos != null && rest.isNotEmpty) {
        pos = extractedPos;
        combinedMeaning = rest;
      }
    }

    if (combinedMeaning.isEmpty) return null;

    return Word(
      spelling: candidateWord,
      phonetic: phonetic.isEmpty ? '/-/' : phonetic,
      meaning: combinedMeaning,
      partOfSpeech: pos.isEmpty ? 'n./v.' : pos,
      examples: exampleEn != null
          ? [WordExample(en: exampleEn, zh: exampleZh ?? '')]
          : const [],
      tags: [sourceTag],
    );
  }

  /// 解析自由段落列表：既支持单行 "1. ubiquitous /.../ adj. 无处不在的"，也支持跨行 "英文行 + 下一行中文释义 (+ 例句行)"
  static DocumentParseResult _parseFreeParagraphList(
    List<String> rawParagraphs, {
    required String sourceTag,
  }) {
    final List<String> lines = [];
    for (final p in rawParagraphs) {
      for (final sub in const LineSplitter().convert(p)) {
        final t = sub.trim();
        if (t.isNotEmpty) lines.add(t);
      }
    }

    final List<Word> words = [];
    int skipped = 0;

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];

      // 优先尝试单行完整词条解析
      final single = parseSingleLine(line, sourceTag: sourceTag);
      if (single != null) {
        // 检查紧随其后的行是否为独立例句行（如 "例：..." 或 "e.g. ..."）
        if (i + 1 < lines.length) {
          final ex = _tryParseExampleLine(lines[i + 1]);
          if (ex != null) {
            words.add(single.copyWith(examples: [ex]));
            i++;
            continue;
          }
        }
        words.add(single);
        continue;
      }

      // 尝试双行排版：当前行仅含 "单词 [音标] [词性]"，下一行含中文释义
      final headOnly = _tryParseWordHeaderOnly(line);
      if (headOnly != null && i + 1 < lines.length) {
        final nextLine = lines[i + 1].trim();
        if (_hasChineseRegex.hasMatch(nextLine) &&
            parseSingleLine(nextLine, sourceTag: sourceTag) == null) {
          var (pos, meaning) = _splitPosFromMeaning(nextLine);
          pos ??= headOnly.$3;
          if (meaning.isNotEmpty) {
            words.add(
              Word(
                spelling: headOnly.$1,
                phonetic: headOnly.$2.isEmpty ? '/-/' : headOnly.$2,
                meaning: meaning,
                partOfSpeech: pos == null || pos.isEmpty ? 'n./v.' : pos,
                examples: const [],
                tags: [sourceTag],
              ),
            );
            i++;
            continue;
          }
        }
      }

      skipped++;
    }

    return DocumentParseResult(
      words: words,
      skippedLines: skipped,
      detectedFormat: 'Text',
    );
  }

  /// 解析单行自由格式词条，支持：
  /// - `1. ubiquitous /juːˈbɪkwɪtəs/ adj. 无处不在的`
  /// - `ubiquitous [juːˈbɪkwɪtəs] adj.无处不在的`
  /// - `ubiquitous\t无处不在的`
  /// - `ubiquitous - 无处不在的` / `ubiquitous：无处不在的`
  static Word? parseSingleLine(String rawLine, {String sourceTag = '文档导入'}) {
    String line = rawLine.replaceAll('\ufeff', '').trim();
    if (line.isEmpty) return null;

    // 剥离行首序号 (如 "1. ", "(12) ", "05、")
    line = line.replaceFirst(_leadingIndexRegex, '').trim();
    if (line.isEmpty) return null;

    // 情况 1: 含 Tab 分隔
    if (line.contains('\t')) {
      final parts = line.split('\t').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
      if (parts.length >= 2) {
        final viaTab = _inferWordFromUnlabeledCells(parts, sourceTag: sourceTag);
        if (viaTab != null) return viaTab;
      }
    }

    // 情况 2: 含明显分隔符 " — ", " - ", " : ", " ："
    final sepMatch = RegExp(
      r"^([A-Za-z][A-Za-z\-']*(?:\s+[A-Za-z][A-Za-z\-']*){0,3})\s*(?:[:：]|[\-—–]{1,2})\s*(.+)$",
    ).firstMatch(line);
    if (sepMatch != null) {
      final wordStr = sepMatch.group(1)!.trim();
      final rest = sepMatch.group(2)!.trim();
      return _buildWordFromSpellingAndTail(wordStr, rest, sourceTag);
    }

    // 情况 3: 单词紧贴音标，例如 "ubiquitous/juːˈbɪkwɪtəs/ adj. 无处不在的"
    final tightPhoneticMatch = RegExp(
      r"^([A-Za-z][A-Za-z\-']*)\s*(\/[^\/]+\/|\[[^\]]+\])\s*(.+)$",
    ).firstMatch(line);
    if (tightPhoneticMatch != null) {
      final wordStr = tightPhoneticMatch.group(1)!.trim();
      final ph = tightPhoneticMatch.group(2)!.trim();
      final rest = tightPhoneticMatch.group(3)!.trim();
      return _buildWordFromSpellingAndTail(
        wordStr,
        '$ph $rest',
        sourceTag,
      );
    }

    // 情况 4: 标准空格分隔 "ubiquitous /.../ adj. 无处不在的" 或 "ubiquitous 无处不在的"
    final inlineMatch = _inlineWordLineRegex.firstMatch(line);
    if (inlineMatch != null) {
      final wordStr = inlineMatch.group(1)!.trim();
      final rest = inlineMatch.group(2)!.trim();
      // 防止把整句纯英文例句误判为词条（要求尾部包含中文、或包含音标、或以词性开头）
      final looksLikeVocabTail = _hasChineseRegex.hasMatch(rest) ||
          _phoneticRegex.hasMatch(rest) ||
          _posPrefixRegex.hasMatch(rest);
      if (looksLikeVocabTail) {
        return _buildWordFromSpellingAndTail(wordStr, rest, sourceTag);
      }
    }

    // 情况 5: 英文与中文直接紧贴无空格，例如 "ubiquitous无处不在的"
    final noSpaceCjkMatch = RegExp(
      r"^([A-Za-z][A-Za-z\-']*)([\u4e00-\u9fff].+)$",
    ).firstMatch(line);
    if (noSpaceCjkMatch != null) {
      return _buildWordFromSpellingAndTail(
        noSpaceCjkMatch.group(1)!.trim(),
        noSpaceCjkMatch.group(2)!.trim(),
        sourceTag,
      );
    }

    return null;
  }

  static Word? _buildWordFromSpellingAndTail(
    String spelling,
    String rawTail,
    String sourceTag,
  ) {
    final cleanSpelling = _cleanWordCandidate(spelling);
    if (!_isValidEnglishWord(cleanSpelling)) return null;

    String tail = rawTail.trim();
    String phonetic = '/-/';

    final phMatch = _phoneticRegex.firstMatch(tail);
    if (phMatch != null) {
      phonetic = phMatch.group(0)!.trim();
      tail = tail.replaceFirst(phMatch.group(0)!, ' ').trim();
    }

    final (pos, meaning) = _splitPosFromMeaning(tail);
    if (meaning.isEmpty) return null;

    // 过滤章节标题行如 "Unit 1 核心词汇" / "Chapter 2 高频词" / "List 03" / "Day 1"
    final lowerWord = cleanSpelling.toLowerCase();
    const sectionKeywords = {
      'unit',
      'chapter',
      'list',
      'day',
      'part',
      'lesson',
      'section',
      'module',
      'week',
      'group',
      'page',
    };
    final firstToken = lowerWord.split(' ').first;
    if (sectionKeywords.contains(firstToken) &&
        (RegExp(r'\d').hasMatch(lowerWord) ||
            RegExp(r'^(?:\d+|[IVXLCDM]+\b)', caseSensitive: false)
                .hasMatch(rawTail.trim()))) {
      return null;
    }

    return Word(
      spelling: cleanSpelling,
      phonetic: phonetic,
      meaning: meaning,
      partOfSpeech: pos ?? 'n./v.',
      examples: const [],
      tags: [sourceTag],
    );
  }

  static (String, String, String?)? _tryParseWordHeaderOnly(String rawLine) {
    String line = rawLine.replaceFirst(_leadingIndexRegex, '').trim();
    if (line.isEmpty || _hasChineseRegex.hasMatch(line)) return null;

    String phonetic = '';
    final phMatch = _phoneticRegex.firstMatch(line);
    if (phMatch != null) {
      phonetic = phMatch.group(0)!.trim();
      line = line.replaceFirst(phMatch.group(0)!, ' ').trim();
    }

    String? pos;
    final parts = line.split(RegExp(r'\s+'));
    if (parts.length >= 2 && _purePosRegex.hasMatch(parts.last)) {
      final rawPos = parts.removeLast();
      pos = rawPos.endsWith('.') ? rawPos : '$rawPos.';
      line = parts.join(' ').trim();
    }

    final clean = _cleanWordCandidate(line);
    if (!_isValidEnglishWord(clean) || clean.split(' ').length > 3) {
      return null;
    }
    return (clean, phonetic, pos);
  }

  static WordExample? _tryParseExampleLine(String rawLine) {
    final trimmed = rawLine.trim();
    final match = RegExp(
      r'^(?:例句?|e\.g\.|ex[:\.])[\s：:]*(.+)$',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (match == null) return null;

    final body = match.group(1)!.trim();
    final cjkIdx = body.indexOf(_hasChineseRegex);
    if (cjkIdx > 0) {
      return WordExample(
        en: body.substring(0, cjkIdx).trim(),
        zh: body.substring(cjkIdx).trim(),
      );
    }
    return WordExample(en: body, zh: '');
  }

  static (String?, String) _splitPosFromMeaning(String text) {
    final trimmed = text.trim();
    final match = _posPrefixRegex.firstMatch(trimmed);
    if (match != null) {
      final pos = match.group(1)!.trim();
      final rest = trimmed.substring(match.end).trim();
      if (rest.isNotEmpty) {
        return (pos, rest);
      }
    }
    return (null, trimmed);
  }

  static String _cleanWordCandidate(String raw) {
    return raw
        .replaceAll('\ufeff', '')
        .replaceFirst(_leadingIndexRegex, '')
        .replaceAll(RegExp(r'^[\*\`_~]+|[\*\`_~]+$'), '')
        .trim();
  }

  static bool _isValidEnglishWord(String candidate) {
    if (candidate.length < 2 || candidate.length > 48) return false;
    if (!_englishWordRegex.hasMatch(candidate)) return false;
    final lower = candidate.toLowerCase();
    if (const {'word', 'spelling', 'english', 'meaning', 'phonetic'}
        .contains(lower)) {
      return false;
    }
    return true;
  }

  static String _decodeTextBytes(Uint8List bytes) {
    if (bytes.length >= 2) {
      // UTF-16LE BOM
      if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
        final codes = <int>[];
        for (int i = 2; i + 1 < bytes.length; i += 2) {
          codes.add(bytes[i] | (bytes[i + 1] << 8));
        }
        return String.fromCharCodes(codes);
      }
      // UTF-16BE BOM
      if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
        final codes = <int>[];
        for (int i = 2; i + 1 < bytes.length; i += 2) {
          codes.add((bytes[i] << 8) | bytes[i + 1]);
        }
        return String.fromCharCodes(codes);
      }
    }

    try {
      return utf8.decode(bytes);
    } on FormatException {
      // 若包含非 UTF-8 字节，尝试容错解码
      return utf8.decode(bytes, allowMalformed: true);
    }
  }

  static bool _isMeaningfulCell(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    final lower = trimmed.toLowerCase();
    return lower != '无' &&
        lower != 'none' &&
        lower != 'n/a' &&
        lower != 'null' &&
        lower != '-' &&
        lower != '—' &&
        lower != '/';
  }

  /// 解析「派生词」列，如：`abandonment (n. 放弃); abandoned (adj. 被遗弃的)`
  static List<String> _parseDerivativesCell(String raw) {
    if (!_isMeaningfulCell(raw)) return const [];
    return raw
        .split(RegExp(r'[;；\n]+'))
        .map((e) => e.trim())
        .where(_isMeaningfulCell)
        .toList();
  }

  /// 解析「词态变化」列，如：`过去式: abandoned; 过去分词: abandoned; 第三人称单数: abandons`
  static Map<String, String> _parseExchangesCell(String raw) {
    if (!_isMeaningfulCell(raw)) return const {};
    final Map<String, String> result = {};
    final parts = raw.split(RegExp(r'[;；\n]+'));
    for (final part in parts) {
      final item = part.trim();
      if (!_isMeaningfulCell(item)) continue;
      final sepIdx = item.indexOf(RegExp(r'[:：]'));
      if (sepIdx > 0) {
        final key = item.substring(0, sepIdx).trim();
        final value = item.substring(sepIdx + 1).trim();
        if (_isMeaningfulCell(key) && _isMeaningfulCell(value)) {
          result[key] = value;
        }
      }
    }
    return result;
  }

  /// 解析「同反义词」合并列，如：`同义词: desert, forsake, give up | 反义词: keep, retain, maintain`
  static (List<String>, List<String>) _parseSynAntCell(String raw) {
    if (!_isMeaningfulCell(raw)) return (const [], const []);
    final List<String> synonyms = [];
    final List<String> antonyms = [];

    final sections = raw.split(RegExp(r'[|｜\n]+'));
    for (final sec in sections) {
      final trimmed = sec.trim();
      if (!_isMeaningfulCell(trimmed)) continue;

      final synMatch = RegExp(
        r'^(?:同义词|近义词|synonyms?)\s*[:：]\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(trimmed);
      if (synMatch != null) {
        synonyms.addAll(_parseWordItemList(synMatch.group(1)!));
        continue;
      }

      final antMatch = RegExp(
        r'^(?:反义词|antonyms?)\s*[:：]\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(trimmed);
      if (antMatch != null) {
        antonyms.addAll(_parseWordItemList(antMatch.group(1)!));
        continue;
      }

      // 若未带标签前缀但按 "|" 分为两段，第一段视为同义词、第二段视为反义词
      if (sections.length == 2) {
        if (sec == sections.first) {
          synonyms.addAll(_parseWordItemList(trimmed));
        } else {
          antonyms.addAll(_parseWordItemList(trimmed));
        }
      }
    }
    return (synonyms, antonyms);
  }

  static List<String> _parseWordItemList(String raw) {
    if (!_isMeaningfulCell(raw)) return const [];
    return raw
        .split(RegExp(r'[,，;；/]+'))
        .map((e) => e.trim())
        .where(_isMeaningfulCell)
        .toList();
  }

  static List<String> _parseCsvLine(String line) {
    final List<String> result = [];
    final StringBuffer current = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < line.length; i++) {
      final char = line[i];
      if (char == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          current.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (char == ',' && !inQuotes) {
        result.add(current.toString());
        current.clear();
      } else {
        current.write(char);
      }
    }
    result.add(current.toString());
    return result;
  }
}
