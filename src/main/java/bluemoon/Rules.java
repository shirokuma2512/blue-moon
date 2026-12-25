package bluemoon;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.time.LocalDate;
import java.time.YearMonth;
import java.util.Base64;
import java.util.Locale;
import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;

/** Kiểu nghiệp vụ, kiểm tra dữ liệu, tính phí và băm mật khẩu có salt. */
final class Rules {
    static final BigDecimal ZERO = BigDecimal.ZERO;

    enum Role { ADMIN, CASHIER }
    enum Status { PENDING, ACTIVE, LOCKED }
    enum Permission {
        HOUSE_VIEW("Tra cứu căn hộ"), HOUSE_MANAGE("Cập nhật, ngừng hoặc tiếp tục căn hộ"),
        RESIDENT("Quản lý nhân khẩu và biến động"), RESIDENCE_EXPORT("Xuất báo cáo cư trú"),
        FEES("Xem danh mục khoản thu"), FEE_MANAGE("Tạo, sửa, xóa và nhập khoản thu"),
        COLLECTION("Ghi thu, nhập lô và xuất biên lai"), VOID("Hủy biên lai"),
        STATS("Xem thống kê"), ACCOUNTS("Quản lý tài khoản thường"), AUDIT("Xem và xuất nhật ký");

        private final String label;
        Permission(String label) { this.label = label; }
        @Override public String toString() { return label; }
    }
    enum Method {
        CASH("Tiền mặt"), TRANSFER("Chuyển khoản");
        private final String text;
        Method(String text) { this.text = text; }
        public String toString() { return text; }
    }
    enum FeeKind {
        SERVICE("Phí dịch vụ"), MANAGEMENT("Phí quản lý"), VOLUNTARY("Đóng góp tự nguyện");
        private final String text;
        FeeKind(String text) { this.text = text; }
        public String toString() { return text; }
    }
    enum Event {
        BIRTH("Sinh"), ARRIVAL("Chuyển đến"), DEPARTURE("Chuyển đi"), DEATH("Mất"),
        TEMP_STAY("Tạm trú"), TEMP_ABSENCE("Tạm vắng");
        private final String text;
        Event(String text) { this.text = text; }
        public String toString() { return text; }
        boolean temporary() { return this == TEMP_STAY || this == TEMP_ABSENCE; }
    }

    static void require(boolean condition, String message) {
        if (!condition) throw new IllegalArgumentException(message);
    }

    static String text(String value, int max, String label) {
        String cleaned = value.strip();
        require(!cleaned.isEmpty() && cleaned.length() <= max, label + " cần từ 1 đến " + max + " ký tự.");
        return cleaned;
    }

    static String username(String value) {
        String cleaned = value.strip().toLowerCase(Locale.ROOT);
        require(cleaned.matches("[a-z0-9._-]{3,32}"), "Tên đăng nhập cần 3–32 ký tự a–z, 0–9, dấu chấm, gạch dưới hoặc gạch nối.");
        return cleaned;
    }

    static String phone(String value) {
        String cleaned = value.strip();
        require(cleaned.matches("[0-9]{9,15}"), "Số điện thoại cần 9–15 chữ số.");
        return cleaned;
    }

    static BigDecimal decimal(String value, String label) {
        try {
            return new BigDecimal(value.strip().replace(',', '.'));
        } catch (NumberFormatException error) {
            throw new IllegalArgumentException(label + " phải là một số hợp lệ.");
        }
    }

    static BigDecimal area(String value) {
        BigDecimal area = decimal(value, "Diện tích");
        require(area.signum() > 0 && area.scale() <= 2 && area.compareTo(new BigDecimal("9999999.99")) <= 0,
                "Diện tích phải dương, tối đa 9.999.999,99 m² và tối đa 2 chữ số thập phân.");
        return area;
    }

    static BigDecimal rate(FeeKind kind, String value) {
        if (kind == FeeKind.VOLUNTARY) return ZERO;
        BigDecimal rate = decimal(value, "Đơn giá");
        require(rate.scale() <= 2 && rate.compareTo(BigDecimal.valueOf(kind == FeeKind.SERVICE ? 2500 : 7000)) >= 0
                && rate.compareTo(BigDecimal.valueOf(kind == FeeKind.SERVICE ? 16500 : 1000000)) <= 0,
                kind == FeeKind.SERVICE ? "Phí dịch vụ cần từ 2.500 đến 16.500 đ/m²."
                        : "Phí quản lý cần từ 7.000 đến 1.000.000 đ/m² trong bản demo.");
        return rate;
    }

    static BigDecimal expected(BigDecimal area, BigDecimal rate) {
        return area.multiply(rate).setScale(0, RoundingMode.HALF_UP);
    }

    static BigDecimal money(String value) {
        BigDecimal amount = decimal(value, "Số tiền");
        require(amount.signum() > 0 && amount.scale() <= 0 && amount.precision() - amount.scale() <= 16,
                "Số tiền phải là số nguyên dương với tối đa 16 chữ số.");
        return amount;
    }

    static LocalDate due(YearMonth period, LocalDate date) {
        require(!date.isBefore(period.atDay(1)), "Hạn nộp phải từ đầu kỳ trở đi.");
        return date;
    }

    static void obligation(BigDecimal amount, BigDecimal expected, BigDecimal paid, FeeKind kind) {
        if (kind != FeeKind.VOLUNTARY) {
            require(amount.compareTo(expected.subtract(paid)) <= 0,
                    "Khoản bắt buộc đã thu đủ hoặc số tiền vượt công nợ.");
        }
    }

    static String passwordHash(char[] password) {
        require(password.length >= 8 && password.length <= 128, "Mật khẩu cần 8–128 ký tự.");
        byte[] salt = new byte[16];
        new SecureRandom().nextBytes(salt);
        int rounds = 600000;
        return rounds + "$" + Base64.getEncoder().encodeToString(salt) + "$"
                + Base64.getEncoder().encodeToString(derive(password, salt, rounds));
    }

    static boolean matches(char[] password, String stored) {
        if (stored == null || password.length > 128) return false;
        try {
            String[] parts = stored.split("\\$", -1);
            if (parts.length != 3) return false;
            int rounds = Integer.parseInt(parts[0]);
            if (rounds < 10000 || rounds > 2000000) return false;
            byte[] salt = Base64.getDecoder().decode(parts[1]);
            byte[] digest = Base64.getDecoder().decode(parts[2]);
            return salt.length >= 16 && digest.length == 32
                    && MessageDigest.isEqual(digest, derive(password, salt, rounds));
        } catch (IllegalArgumentException invalidHash) {
            return false;
        }
    }

    private static byte[] derive(char[] password, byte[] salt, int rounds) {
        PBEKeySpec spec = new PBEKeySpec(password, salt, rounds, 256);
        try {
            return SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).getEncoded();
        } catch (java.security.GeneralSecurityException error) {
            throw new IllegalStateException(error);
        } finally {
            spec.clearPassword();
        }
    }
}
