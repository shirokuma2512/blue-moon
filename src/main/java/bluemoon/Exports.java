package bluemoon;

import java.awt.Color;
import java.awt.Font;
import java.awt.Graphics2D;
import java.awt.RenderingHints;
import java.awt.font.LineBreakMeasurer;
import java.awt.font.TextAttribute;
import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.AtomicMoveNotSupportedException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.text.AttributedString;
import java.util.List;
import java.util.Locale;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;
import javax.imageio.ImageIO;

/** Xuất báo cáo XLSX và biên lai PDF độc lập, giữ tiếng Việt và mã định danh dạng chữ. */
final class Exports {
    private Exports() {}

    static void workbook(Path destination, String[] columns, List<String[]> rows) throws IOException {
        var buffer = new ByteArrayOutputStream();
        try (var zip = new ZipOutputStream(buffer, StandardCharsets.UTF_8)) {
            entry(zip, "[Content_Types].xml", """
                <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
                <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
                <Default Extension="xml" ContentType="application/xml"/>
                <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
                <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
                <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
                </Types>
                """);
            entry(zip, "_rels/.rels", """
                <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
                <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
                </Relationships>
                """);
            entry(zip, "xl/workbook.xml", """
                <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
                 xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
                <sheets><sheet name="Báo cáo cư trú" sheetId="1" r:id="rId1"/></sheets></workbook>
                """);
            entry(zip, "xl/_rels/workbook.xml.rels", """
                <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
                <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
                <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
                </Relationships>
                """);
            entry(zip, "xl/styles.xml", """
                <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
                <fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font></fonts>
                <fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF08695C"/></patternFill></fill></fills>
                <borders count="1"><border/></borders>
                <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
                <cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFill="1" applyFont="1"/></cellXfs>
                <cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
                </styleSheet>
                """);
            var sheet = new StringBuilder("""
                <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
                <sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>
                <cols>
                """);
            for (int i = 0; i < columns.length; i++) {
                int j = i;
                int width = Math.min(55, Math.max(columns[i].length() + 2, 3 + rows.stream()
                        .mapToInt(row -> row[j] == null ? 0 : row[j].length()).max().orElse(0)));
                sheet.append("<col min=\"").append(i + 1).append("\" max=\"").append(i + 1)
                        .append("\" width=\"").append(width).append("\" customWidth=\"1\"/>");
            }
            sheet.append("</cols><sheetData>");
            sheetRow(sheet, columns, 1);
            for (int i = 0; i < rows.size(); i++) sheetRow(sheet, rows.get(i), i + 2);
            sheet.append("</sheetData><autoFilter ref=\"A1:").append(column(columns.length - 1))
                    .append(rows.size() + 1).append("\"/></worksheet>");
            entry(zip, "xl/worksheets/sheet1.xml", sheet.toString());
        }
        save(destination, buffer.toByteArray());
    }

    private static void sheetRow(StringBuilder xml, String[] cells, int row) {
        xml.append("<row r=\"").append(row).append("\">");
        for (int i = 0; i < cells.length; i++) {
            xml.append("<c r=\"").append(column(i)).append(row).append("\" t=\"inlineStr\"");
            if (row == 1) xml.append(" s=\"1\"");
            String value = cells[i] == null ? "" : cells[i];
            xml.append("><is><t xml:space=\"preserve\">").append(xml(value)).append("</t></is></c>");
        }
        xml.append("</row>");
    }

    private static String column(int index) {
        var address = new StringBuilder();
        for (int n = index + 1; n > 0; n = (n - 1) / 26) address.append((char) ('A' + (n - 1) % 26));
        return address.reverse().toString();
    }

    private static String xml(String value) {
        return value.replaceAll("[\\p{Cntrl}&&[^\\r\\n\\t]]", "")
                .replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
                .replace("\r", "&#13;");
    }

    private static void entry(ZipOutputStream zip, String name, String xml) throws IOException {
        zip.putNextEntry(new ZipEntry(name));
        zip.write(xml.getBytes(StandardCharsets.UTF_8));
        zip.closeEntry();
    }

    static void receipt(Path destination, Store.Receipt receipt, String amount, String timestamp) throws IOException {
        // A5, dựng chữ từ font máy làm việc để các dấu tiếng Việt luôn hiển thị trong PDF.
        int width = 420, height = 595, scale = 3;
        var image = new BufferedImage(width * scale, height * scale, BufferedImage.TYPE_INT_RGB);
        Graphics2D g = image.createGraphics();
        try {
            g.scale(scale, scale);
            g.setRenderingHint(RenderingHints.KEY_ANTIALIASING, RenderingHints.VALUE_ANTIALIAS_ON);
            g.setColor(Color.WHITE);
            g.fillRect(0, 0, width, height);
            g.setColor(new Color(0x103734));
            g.fillRect(0, 0, width, 112);
            g.setColor(Color.WHITE);
            g.setFont(new Font("SansSerif", Font.BOLD, 12));
            g.drawString("CHUNG CƯ BLUEMOON", 30, 33);
            g.setFont(new Font("SansSerif", Font.BOLD, 22));
            g.drawString("Biên lai thu tiền", 30, 62);
            g.setFont(new Font("SansSerif", Font.PLAIN, 12));
            g.drawString("BM-" + receipt.id() + "  ·  Kỳ " + java.time.YearMonth.from(receipt.period()), 30, 88);
            g.setColor(receipt.voided() ? new Color(0xB3261E) : new Color(0x08695C));
            g.setFont(new Font("SansSerif", Font.BOLD, 24));
            g.drawString(amount, 30, 154);
            g.setFont(new Font("SansSerif", Font.BOLD, 11));
            g.drawString(receipt.voided() ? "ĐÃ HỦY" : "HỢP LỆ", 30, 178);
            float y = 216;
            for (String[] row : new String[][]{{"Căn hộ", receipt.room()}, {"Chủ hộ", receipt.owner()},
                    {"Khoản thu", receipt.fee()}, {"Hình thức", receipt.method().toString()},
                    {"Thời gian", timestamp}, {"Người thu", receipt.collector()}}) {
                g.setColor(new Color(0x425B60));
                g.setFont(new Font("SansSerif", Font.PLAIN, 10));
                g.drawString(row[0], 30, y);
                g.setColor(new Color(0x172B30));
                y = drawWrapped(g, row[1], 120, y, 267) + 20;
            }
            g.setColor(new Color(0xB5CBC8));
            g.drawLine(30, 545, 390, 545);
            g.setColor(new Color(0x425B60));
            g.setFont(new Font("SansSerif", Font.PLAIN, 9));
            g.drawString("Biên lai được xuất từ hệ thống quản lý chung cư BlueMoon.", 30, 563);
        } finally {
            g.dispose();
        }
        var jpeg = new ByteArrayOutputStream();
        if (!ImageIO.write(image, "jpg", jpeg)) throw new IOException("Không tìm thấy bộ mã hóa JPEG.");
        byte[] imageBytes = jpeg.toByteArray();
        var pdf = new ByteArrayOutputStream();
        ascii(pdf, "%PDF-1.4\n");
        int[] offsets = new int[6];
        object(pdf, offsets, 1, "<< /Type /Catalog /Pages 2 0 R >>");
        object(pdf, offsets, 2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>");
        object(pdf, offsets, 3, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 420 595] /Resources << /XObject << /Receipt 4 0 R >> >> /Contents 5 0 R >>");
        stream(pdf, offsets, 4, "/Type /XObject /Subtype /Image /Width " + image.getWidth()
                + " /Height " + image.getHeight() + " /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode", imageBytes);
        stream(pdf, offsets, 5, "", "q 420 0 0 595 0 0 cm /Receipt Do Q\n".getBytes(StandardCharsets.US_ASCII));
        int xref = pdf.size();
        ascii(pdf, "xref\n0 6\n0000000000 65535 f \n");
        for (int i = 1; i < offsets.length; i++) ascii(pdf, String.format(Locale.ROOT, "%010d 00000 n \n", offsets[i]));
        ascii(pdf, "trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n" + xref + "\n%%EOF\n");
        save(destination, pdf.toByteArray());
    }

    private static float drawWrapped(Graphics2D g, String value, float x, float y, float width) {
        var text = new AttributedString(value.isBlank() ? "—" : value);
        text.addAttribute(TextAttribute.FONT, new Font("SansSerif", Font.PLAIN, 12));
        var characters = text.getIterator();
        var measure = new LineBreakMeasurer(characters, g.getFontRenderContext());
        while (measure.getPosition() < characters.getEndIndex()) {
            var line = measure.nextLayout(width);
            if (line == null) break;
            line.draw(g, x, y);
            y += line.getAscent() + line.getDescent() + 3;
        }
        return y;
    }

    private static void ascii(ByteArrayOutputStream out, String text) {
        out.writeBytes(text.getBytes(StandardCharsets.US_ASCII));
    }

    private static void object(ByteArrayOutputStream out, int[] offsets, int id, String body) {
        offsets[id] = out.size();
        ascii(out, id + " 0 obj\n" + body + "\nendobj\n");
    }

    private static void stream(ByteArrayOutputStream out, int[] offsets, int id, String dict, byte[] bytes) {
        offsets[id] = out.size();
        ascii(out, id + " 0 obj\n<< " + dict + " /Length " + bytes.length + " >>\nstream\n");
        out.writeBytes(bytes);
        ascii(out, "\nendstream\nendobj\n");
    }

    private static void save(Path destination, byte[] bytes) throws IOException {
        Path target = destination.toAbsolutePath();
        Path temporary = Files.createTempFile(target.getParent(), ".bluemoon-", ".tmp");
        try {
            Files.write(temporary, bytes);
            try {
                Files.move(temporary, target, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
            } catch (AtomicMoveNotSupportedException unsupported) {
                Files.move(temporary, target, StandardCopyOption.REPLACE_EXISTING);
            }
        } finally {
            Files.deleteIfExists(temporary);
        }
    }
}
