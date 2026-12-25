package bluemoon;

import java.util.ArrayList;
import java.util.List;

/** Đọc CSV UTF-8 hoặc các cột tab dán từ Excel, giữ nguyên mã phòng và số chữ số. */
final class Delimited {
    private Delimited() {}

    static List<List<String>> rows(String input) {
        Rules.require(input.length() <= 2_000_000, "Dữ liệu nhập vượt quá giới hạn 2 triệu ký tự.");
        String source = input.startsWith("\ufeff") ? input.substring(1) : input;
        char separator = separator(source);
        var rows = new ArrayList<List<String>>();
        var row = new ArrayList<String>();
        var value = new StringBuilder();
        boolean quoted = false, closed = false;
        for (int i = 0; i < source.length(); i++) {
            char ch = source.charAt(i);
            if (quoted) {
                if (ch != '"') {
                    value.append(ch);
                } else if (i + 1 < source.length() && source.charAt(i + 1) == '"') {
                    value.append('"');
                    i++;
                } else {
                    quoted = false;
                    closed = true;
                }
            } else if (ch == separator || ch == '\n' || ch == '\r') {
                row.add(value.toString().strip());
                value.setLength(0);
                closed = false;
                if (ch != separator) {
                    addRow(rows, row);
                    row = new ArrayList<>();
                    if (ch == '\r' && i + 1 < source.length() && source.charAt(i + 1) == '\n') i++;
                }
            } else if (ch == '"' && value.isEmpty() && !closed) {
                quoted = true;
            } else {
                Rules.require(!closed && ch != '"', "Dấu ngoặc kép không hợp lệ ở dòng dữ liệu " + (rows.size() + 1) + ".");
                value.append(ch);
            }
        }
        Rules.require(!quoted, "Dữ liệu kết thúc khi ô đang mở dấu ngoặc kép.");
        row.add(value.toString().strip());
        addRow(rows, row);
        return rows;
    }

    private static char separator(String source) {
        boolean quoted = false;
        for (int i = 0; i < source.length(); i++) {
            char ch = source.charAt(i);
            if (ch == '"') quoted = !quoted;
            if (!quoted && (ch == '\t' || ch == ',' || ch == ';')) return ch;
            if (!quoted && (ch == '\n' || ch == '\r')) break;
        }
        return ',';
    }

    private static void addRow(List<List<String>> rows, List<String> row) {
        if (row.stream().anyMatch(s -> !s.isEmpty())) rows.add(List.copyOf(row));
    }
}
