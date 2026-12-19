import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/kaza_models.dart';
import 'calculation_service.dart';

class PdfExportService {
  const PdfExportService._();

  static Future<Uint8List> buildPortraitA4Pdf({
    required DebtSettings settings,
    required Map<String, PrayerMark> marks,
    required int startDay,
    required int endDay,
    bool includeFilledMarks = false,
    bool includeDedicationCover = true,
    bool onlyIncompleteDays = false,
    bool largePrint = false,
    bool includeSummaryMetrics = true,
    bool includeSignatureBlock = true,
    Map<int, DayNote>? notes,
    String? customTitle,
    String? customDedicationLine,
  }) async {
    final regularData = await rootBundle.load('assets/fonts/PlusJakartaSans-Regular.ttf');
    final boldData = await rootBundle.load('assets/fonts/PlusJakartaSans-Bold.ttf');
    final extraBoldData = await rootBundle.load('assets/fonts/PlusJakartaSans-ExtraBold.ttf');

    final regularFont = pw.Font.ttf(regularData);
    final boldFont = pw.Font.ttf(boldData);
    final extraBoldFont = pw.Font.ttf(extraBoldData);

    final effectiveTitle = (customTitle ?? '').trim().isNotEmpty
        ? customTitle!.trim()
        : 'Kaza Namazı Takip Çizelgesi';
    final effectiveDedication = (customDedicationLine ?? '').trim().isNotEmpty
        ? customDedicationLine!.trim()
        : (settings.dedicationMessage.trim().isEmpty
            ? 'Nazdar için hazırlandı. Her adımında yanında olmak dileğiyle, Allah kabul etsin.'
            : settings.dedicationMessage.trim());

    final accentPdf = PdfColor.fromInt(settings.customAccentHex ?? 0xFF881337);

    final doc = pw.Document(
      title: '$effectiveTitle ($startDay-$endDay)',
      author: settings.ownerName.isEmpty ? 'Kaza Namazı Takip' : settings.ownerName,
    );

    final prayers = PrayerType.activePrayers(includeVitir: settings.includeVitir);
    final safeStart = startDay < 1 ? 1 : startDay;
    final safeEnd = endDay < safeStart ? safeStart : endDay;

    final summary = CalculationService.calculateSummary(
      settings: settings,
      marks: marks,
    );

    final List<int> dayNumbers = [];
    for (int d = safeStart; d <= safeEnd; d += 1) {
      if (onlyIncompleteDays) {
        final requiredSlots = CalculationService.slotsRequiredForDay(
          dayNumber: d,
          settings: settings,
        );
        int filled = 0;
        for (final prayer in prayers) {
          for (int s = 0; s < requiredSlots; s += 1) {
            if (marks.containsKey(PrayerMark.composeKey(d, prayer, s))) {
              filled += 1;
            }
          }
        }
        if (filled >= requiredSlots * prayers.length) {
          continue;
        }
      }
      dayNumbers.add(d);
    }

    if (dayNumbers.isEmpty) {
      dayNumbers.add(safeStart);
    }

    const int columnsPerPage = 3;
    final int daysPerColumn = largePrint
        ? (settings.includeVitir ? 4 : 5)
        : (settings.includeVitir ? 5 : 6);
    final int daysPerPage = columnsPerPage * daysPerColumn;
    final int totalPages = (dayNumbers.length / daysPerPage).ceil();
    final finishText = summary.estimatedFinishDate == null
        ? '—'
        : '${summary.estimatedFinishDate!.day.toString().padLeft(2, '0')}.${summary.estimatedFinishDate!.month.toString().padLeft(2, '0')}.${summary.estimatedFinishDate!.year}';

    if (includeDedicationCover) {
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(24 * PdfPageFormat.mm),
          theme: pw.ThemeData.withFont(base: regularFont, bold: boldFont),
          build: (_) => pw.Container(
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: accentPdf, width: 1.5),
            ),
            padding: const pw.EdgeInsets.all(28),
            child: pw.Column(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Text(
                  effectiveTitle,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                    font: extraBoldFont,
                    fontSize: 25,
                    color: accentPdf,
                  ),
                ),
                pw.SizedBox(height: 10),
                if (settings.ownerName.trim().isNotEmpty)
                  pw.Text(
                    '${settings.ownerName.trim()} İçin Özel Hazırlandı',
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(font: boldFont, fontSize: 15),
                  ),
                pw.SizedBox(height: 20),
                pw.Container(
                  width: 140,
                  height: 1.2,
                  color: const PdfColor.fromInt(0xFFD6D3D1),
                ),
                pw.SizedBox(height: 20),
                pw.Text(
                  effectiveDedication.length > 320
                      ? '${effectiveDedication.substring(0, 320)}…'
                      : effectiveDedication,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(font: regularFont, fontSize: 12.5, height: 1.6),
                ),
                if (settings.senderName.trim().isNotEmpty) ...[
                  pw.SizedBox(height: 14),
                  pw.Text(
                    '— ${settings.senderName.trim()}',
                    style: pw.TextStyle(
                      font: boldFont,
                      fontSize: 12,
                      color: accentPdf,
                    ),
                  ),
                ],
                pw.SizedBox(height: 28),
                if (includeSummaryMetrics) ...[
                  pw.Container(
                    width: double.infinity,
                    padding: const pw.EdgeInsets.all(14),
                    decoration: pw.BoxDecoration(
                      color: const PdfColor.fromInt(0xFFFAF8F7),
                      border: pw.Border.all(color: const PdfColor.fromInt(0xFFD6D3D1), width: 0.9),
                    ),
                    child: pw.Wrap(
                      alignment: pw.WrapAlignment.spaceBetween,
                      spacing: 12,
                      runSpacing: 10,
                      children: [
                        _metricCell(
                          'Tamamlanan',
                          '${summary.completedPrayerCount} / ${summary.totalPrayerDebt}',
                          boldFont,
                          regularFont,
                        ),
                        _metricCell(
                          'Kalan Vakit',
                          '${summary.remainingPrayerCount}',
                          boldFont,
                          regularFont,
                        ),
                        _metricCell(
                          'Seri',
                          '${summary.currentStreakDays} gün',
                          boldFont,
                          regularFont,
                        ),
                        _metricCell(
                          'Tahmini Bitiş',
                          finishText,
                          boldFont,
                          regularFont,
                        ),
                      ],
                    ),
                  ),
                  pw.SizedBox(height: 18),
                ],
                pw.Text(
                  'Toplam Borç: ${summary.totalDebtDays} gün (${summary.totalPrayerDebt} vakit)',
                  style: pw.TextStyle(font: boldFont, fontSize: 11),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  'Günde ${summary.dailyTarget} kaza · ${summary.fullTrackingDays} tam gün${summary.remainderDebtDays > 0 ? " + ${summary.remainderDebtDays} gün küsurat" : ""}',
                  style: pw.TextStyle(font: regularFont, fontSize: 10),
                ),
                if (onlyIncompleteDays) ...[
                  pw.SizedBox(height: 8),
                  pw.Text(
                    'Sadece eksik günler listelenmiştir (${dayNumbers.length} gün).',
                    style: pw.TextStyle(font: boldFont, fontSize: 9.5, color: accentPdf),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    for (int pageIndex = 0; pageIndex < totalPages; pageIndex += 1) {
      final sliceStart = pageIndex * daysPerPage;
      final sliceEnd = (sliceStart + daysPerPage).clamp(0, dayNumbers.length);
      final pageDays = dayNumbers.sublist(sliceStart, sliceEnd);
      final firstLabel = pageDays.first;
      final lastLabel = pageDays.last;

      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(10 * PdfPageFormat.mm),
          theme: pw.ThemeData.withFont(base: regularFont, bold: boldFont),
          build: (context) {
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Container(
                  padding: const pw.EdgeInsets.only(bottom: 4),
                  decoration: const pw.BoxDecoration(
                    border: pw.Border(
                      bottom: pw.BorderSide(color: PdfColors.black, width: 1.2),
                    ),
                  ),
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            effectiveTitle,
                            style: pw.TextStyle(
                              font: extraBoldFont,
                              fontSize: pageIndex == 0 ? 14 : 10,
                            ),
                          ),
                          if (pageIndex == 0)
                            pw.Padding(
                              padding: const pw.EdgeInsets.only(top: 2),
                              child: pw.Text(
                                onlyIncompleteDays
                                    ? 'Sadece Eksik Günler · Toplam ${dayNumbers.length} gün · Günde ${summary.dailyTarget} kaza'
                                    : 'Toplam Borç: ${summary.totalDebtDays} gün · Günlük ${summary.dailyTarget} kaza = ${summary.fullTrackingDays} tam gün${summary.remainderDebtDays > 0 ? " + ${summary.remainderDebtDays} gün" : ""}',
                                style: pw.TextStyle(font: regularFont, fontSize: 7.5),
                              ),
                            ),
                        ],
                      ),
                      pw.Text(
                        'Gün $firstLabel–$lastLabel · Sayfa ${pageIndex + 1}/$totalPages',
                        style: pw.TextStyle(font: boldFont, fontSize: 8),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(height: 6),
                pw.Expanded(
                  child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: List.generate(columnsPerPage, (colIdx) {
                      return pw.Expanded(
                        child: pw.Padding(
                          padding: pw.EdgeInsets.only(
                            right: colIdx < 2 ? 4 * PdfPageFormat.mm : 0,
                          ),
                          child: pw.Column(
                            children: List.generate(daysPerColumn, (rowIdx) {
                              final itemIndex = colIdx * daysPerColumn + rowIdx;
                              if (itemIndex >= pageDays.length) {
                                return pw.SizedBox.shrink();
                              }
                              final dayNumber = pageDays[itemIndex];

                              final requiredSlots = CalculationService.slotsRequiredForDay(
                                dayNumber: dayNumber,
                                settings: settings,
                              );

                              final boxSizeMm = largePrint ? 5.6 : 4.8;
                              final fontLabel = largePrint ? 9.6 : 8.6;
                              final fontTitle = largePrint ? 10.4 : 9.2;

                              return pw.Container(
                                margin: const pw.EdgeInsets.only(bottom: 6),
                                padding: pw.EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: largePrint ? 6 : 5,
                                ),
                                decoration: pw.BoxDecoration(
                                  border: pw.Border.all(color: PdfColors.black, width: 1.0),
                                ),
                                child: pw.Column(
                                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                                  children: [
                                    pw.Container(
                                      padding: const pw.EdgeInsets.only(bottom: 2),
                                      margin: const pw.EdgeInsets.only(bottom: 3),
                                      decoration: const pw.BoxDecoration(
                                        border: pw.Border(
                                          bottom: pw.BorderSide(
                                            color: PdfColors.black,
                                            width: 0.9,
                                          ),
                                        ),
                                      ),
                                      child: pw.Text(
                                        'Gün $dayNumber',
                                        style: pw.TextStyle(
                                          font: extraBoldFont,
                                          fontSize: fontTitle,
                                        ),
                                      ),
                                    ),
                                    ...prayers.map((prayer) {
                                      return pw.Padding(
                                        padding: const pw.EdgeInsets.symmetric(vertical: 1.8),
                                        child: pw.Row(
                                          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                                          children: [
                                            pw.Text(
                                              '${prayer.label}:',
                                              style: pw.TextStyle(
                                                font: boldFont,
                                                fontSize: fontLabel,
                                              ),
                                            ),
                                            pw.Row(
                                              children: List.generate(requiredSlots, (slotIdx) {
                                                final key = PrayerMark.composeKey(
                                                  dayNumber,
                                                  prayer,
                                                  slotIdx,
                                                );
                                                final mark = marks[key];
                                                final fillColor = includeFilledMarks && mark != null
                                                    ? PdfColor.fromInt(mark.colorHex)
                                                    : PdfColors.white;

                                                return pw.Container(
                                                  width: boxSizeMm * PdfPageFormat.mm,
                                                  height: boxSizeMm * PdfPageFormat.mm,
                                                  margin: pw.EdgeInsets.only(
                                                    left: slotIdx == 0 ? 0 : 2.1 * PdfPageFormat.mm,
                                                  ),
                                                  decoration: pw.BoxDecoration(
                                                    color: fillColor,
                                                    border: pw.Border.all(
                                                      color: PdfColors.black,
                                                      width: 1.25,
                                                    ),
                                                  ),
                                                );
                                              }),
                                            ),
                                          ],
                                        ),
                                      );
                                    }),
                                  ],
                                ),
                              );
                            }),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
                pw.Container(
                  padding: const pw.EdgeInsets.only(top: 4),
                  decoration: const pw.BoxDecoration(
                    border: pw.Border(
                      top: pw.BorderSide(color: PdfColors.black, width: 0.8),
                    ),
                  ),
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Expanded(
                        child: pw.Text(
                          effectiveDedication.length > 70
                              ? '${effectiveDedication.substring(0, 70)}…'
                              : effectiveDedication,
                          maxLines: 1,
                          style: pw.TextStyle(font: regularFont, fontSize: 6.8),
                        ),
                      ),
                      pw.SizedBox(width: 8),
                      pw.Text(
                        'Sayfa ${pageIndex + 1} / $totalPages',
                        style: pw.TextStyle(font: boldFont, fontSize: 7.2),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      );
    }

    if (includeSignatureBlock) {
      final rangeNotes = <DayNote>[];
      if (notes != null && notes.isNotEmpty) {
        for (final entry in notes.entries) {
          if (entry.key >= safeStart && entry.key <= safeEnd && entry.value.note.trim().isNotEmpty) {
            rangeNotes.add(entry.value);
          }
        }
        rangeNotes.sort((a, b) => a.dayNumber.compareTo(b.dayNumber));
      }
      final displayNotes = rangeNotes.take(12).toList();

      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(18 * PdfPageFormat.mm),
          theme: pw.ThemeData.withFont(base: regularFont, bold: boldFont),
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Text(
                'Notlar & Onay Özeti',
                style: pw.TextStyle(font: extraBoldFont, fontSize: 16, color: accentPdf),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                'Gün Aralığı: $safeStart – $safeEnd · Tamamlanan: ${summary.completedPrayerCount}/${summary.totalPrayerDebt} vakit',
                style: pw.TextStyle(font: regularFont, fontSize: 9.5),
              ),
              pw.SizedBox(height: 14),
              pw.Container(
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: const PdfColor.fromInt(0xFFD6D3D1), width: 1.0),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'Seçili Aralıktaki Gün Notları',
                      style: pw.TextStyle(font: boldFont, fontSize: 11),
                    ),
                    pw.SizedBox(height: 8),
                    if (displayNotes.isEmpty)
                      pw.Text(
                        'Bu aralıkta kayıtlı not bulunmuyor.',
                        style: pw.TextStyle(font: regularFont, fontSize: 9.5),
                      )
                    else
                      ...displayNotes.map((n) {
                        final safeNote = n.note.length > 140
                            ? '${n.note.substring(0, 140)}…'
                            : n.note;
                        final tagLabel = n.tags.isEmpty ? '' : ' [${n.tagsCsv}]';
                        return pw.Padding(
                          padding: const pw.EdgeInsets.only(bottom: 5),
                          child: pw.Text(
                            'Gün ${n.dayNumber}$tagLabel: $safeNote',
                            style: pw.TextStyle(font: regularFont, fontSize: 9.0),
                          ),
                        );
                      }),
                    if (rangeNotes.length > displayNotes.length)
                      pw.Text(
                        '+ ${rangeNotes.length - displayNotes.length} not daha uygulama içinde kayıtlıdır.',
                        style: pw.TextStyle(font: regularFont, fontSize: 8.5),
                      ),
                  ],
                ),
              ),
              pw.Spacer(),
              pw.Container(
                padding: const pw.EdgeInsets.all(14),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.black, width: 1.0),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'Tarih: ____ / ____ / 20____',
                          style: pw.TextStyle(font: boldFont, fontSize: 10),
                        ),
                        pw.SizedBox(height: 16),
                        pw.Text(
                          'Kişisel Not / Dua: ______________________________',
                          style: pw.TextStyle(font: regularFont, fontSize: 9),
                        ),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text(
                          'İmza',
                          style: pw.TextStyle(font: boldFont, fontSize: 10),
                        ),
                        pw.SizedBox(height: 22),
                        pw.Container(
                          width: 120,
                          height: 0.9,
                          color: PdfColors.black,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return doc.save();
  }

  static pw.Widget _metricCell(
    String label,
    String value,
    pw.Font boldFont,
    pw.Font regularFont,
  ) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          label,
          style: pw.TextStyle(
            font: regularFont,
            fontSize: 8.5,
            color: const PdfColor.fromInt(0xFF57534E),
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          value,
          style: pw.TextStyle(font: boldFont, fontSize: 11.5),
        ),
      ],
    );
  }
}
