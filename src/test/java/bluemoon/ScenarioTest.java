package bluemoon;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.YearMonth;
import java.util.List;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Set;
import java.util.UUID;
import static bluemoon.Rules.*;
import static bluemoon.Store.*;

public final class ScenarioTest {
    interface Case { void execute() throws Exception; }

    private static void check(boolean ok, String message) {
        if (!ok) throw new AssertionError(message);
    }

    private static void rejected(Case test) throws Exception {
        try { test.execute(); }
        catch (IllegalArgumentException expected) { return; }
        throw new AssertionError("Thao tác lẽ ra phải bị từ chối.");
    }

    private static void duplicate(Case test) throws Exception {
        try { test.execute(); }
        catch (java.sql.SQLException expected) {
            check(expected.getErrorCode() == 1062, "Lỗi không phải trùng khóa: " + expected.getMessage());
            return;
        }
        throw new AssertionError("Khóa duy nhất chưa chặn dữ liệu trùng.");
    }

    private static void businessRules() throws Exception {
        check(expected(area("65,50"), rate(FeeKind.SERVICE,"5000")).compareTo(new BigDecimal("327500")) == 0, "Phí dịch vụ");
        check(expected(area("65.51"), rate(FeeKind.MANAGEMENT,"7000.5")).compareTo(new BigDecimal("458603")) == 0,
                "Làm tròn VNĐ");
        rejected(() -> area("0"));
        rejected(() -> rate(FeeKind.SERVICE, "2499"));
        rejected(() -> rate(FeeKind.SERVICE, "16501"));
        rejected(() -> money("-100"));
        rejected(() -> money("1.50"));
        rejected(() -> obligation(money("600"), money("800"), money("201"), FeeKind.SERVICE));
        obligation(money("600"), ZERO, money("900"), FeeKind.VOLUNTARY);
        char[] sample = "DemoOnly-123".toCharArray();
        String hash = passwordHash(sample);
        check(matches(sample, hash) && !matches("wrong".toCharArray(), hash), "Xác minh mật khẩu");
        check(!matches(sample, "!") && !matches(sample, "123$broken$broken"), "Băm lỗi hoặc tài khoản đã xóa");
        check(!hash.equals(passwordHash(sample)), "Salt riêng");
        var csv = Delimited.rows("\ufefften,loai\r\n\"Quỹ, học bổng\",VOLUNTARY\r\n");
        check(csv.size() == 2 && csv.get(1).equals(List.of("Quỹ, học bổng", "VOLUNTARY")), "CSV Unicode và trích dẫn");
        check(Delimited.rows("phong\tsotien\nQA-A01\t10000").get(1).equals(List.of("QA-A01", "10000")), "Dán từ Excel");
        rejected(() -> Delimited.rows("\"thiếu dấu kết thúc"));
        System.out.println("PASS: tính phí, làm tròn, kiểm tra đầu vào, công nợ và mật khẩu.");
    }

    private static void database() throws Exception {
        String url = System.getenv("BLUEMOON_DB_URL");
        check(url != null && url.matches("jdbc:mysql://[^/]+/bluemoon_test(?:\\?.*)?"),
                "Dùng riêng CSDL bluemoon_test cho kiểm thử tích hợp.");
        Store store = new Store();
        String suffix = UUID.randomUUID().toString().substring(0, 8);
        char[] pin = "TestOnly-456".toCharArray();
        store.bootstrap("testadmin", "Quản trị kiểm thử", "0900001234", pin);
        Account admin = store.login("testadmin", pin);
        if (store.accounts(admin).stream().anyMatch(a -> a.username().equals("legacy.user"))) {
            check(store.login("legacy.user", pin).has(Permission.COLLECTION), "Tương thích băm mật khẩu và vai trò cũ");
        }
        String username = "cash." + suffix;
        store.register(username, "Thủ quỹ kiểm thử", "0900000005", pin);
        rejected(() -> store.login(username, pin));
        Account pending = store.accounts(admin).stream().filter(a -> a.username().equals(username)).findFirst().orElseThrow();
        store.setAccount(admin, pending.id(), Role.CASHIER, Status.ACTIVE);
        Account cashier = store.login(username, pin);
        rejected(() -> store.accounts(cashier));

        Home home = store.homes(cashier, "QA-A01").get(0);
        Home second = store.homes(cashier, "QA-B01").get(0);
        store.saveHome(admin, home, "Hộ kiểm thử", "0900000004");
        check(store.homes(admin, home.room()).get(0).area().compareTo(new BigDecimal("80")) == 0, "Diện tích cố định");
        store.setHomeActive(admin, second, false);
        check(store.homes(cashier, second.room()).isEmpty() && !store.homes(admin, second.room()).get(0).active(), "Ngừng hộ");
        rejected(() -> store.setHomeActive(cashier, second, true));
        store.savePerson(admin, home, null, "Nguyễn Kiểm Thử", LocalDate.of(1995, 1, 5), "000000000012", "Chủ hộ");
        Person resident = store.people(admin, home).get(0);
        LocalDate today = LocalDate.now();
        store.recordEvent(admin, resident, Event.TEMP_ABSENCE, today, today.plusDays(2), "Công tác");
        check(store.residentReport(admin, Event.TEMP_ABSENCE, today).size() == 1, "Báo cáo tạm vắng");
        check(store.residentReport(admin, Event.TEMP_ABSENCE, today.minusDays(2), today.plusDays(1),
                home.room(), true).get(0)[6].equals("000000000012"), "Khoảng lọc và CCCD tùy chọn");
        check(store.residentReport(admin, Event.TEMP_ABSENCE, today, today.plusDays(1),
                home.room(), false).get(0)[6] == null, "Ẩn CCCD");
        check(store.residentReport(admin, Event.TEMP_ABSENCE, today.plusDays(3), today.plusDays(4),
                home.room(), true).isEmpty(), "Báo cáo ngoài khoảng");
        store.recordResidenceExport(admin, "QA báo cáo tạm vắng");

        YearMonth month = YearMonth.now();
        check(store.createFee(cashier, "Dịch vụ", FeeKind.SERVICE, month, month.atEndOfMonth(), "5000", null) == 1, "Phát sinh đúng hộ");
        duplicate(() -> store.createFee(cashier, "Dịch vụ khác", FeeKind.SERVICE, month, month.atEndOfMonth(), "6250", null));
        long serviceFee = store.fees(admin, month).get(0).id();
        store.editFee(cashier, serviceFee, "Dịch vụ điều chỉnh", month.atEndOfMonth(), "5500");
        check(store.bills(admin, month, serviceFee, home.room()).get(0).expected().compareTo(money("440000")) == 0, "Tính lại theo diện tích đã chốt");
        store.editFee(cashier, serviceFee, "Dịch vụ", month.atEndOfMonth(), "5000");
        store.setHomeActive(admin, second, true);
        check(store.homes(cashier, second.room()).get(0).active(), "Tiếp tục hộ");
        check(store.bills(admin, month, serviceFee, second.room()).isEmpty(), "Tiếp tục không truy thu khoản cũ");

        var sampleFund = new FeeInput("Quỹ nhập lô", FeeKind.VOLUNTARY, month, month.atEndOfMonth(), "", null);
        var duplicateService = new FeeInput("Phí dịch vụ lặp", FeeKind.SERVICE, month, month.atEndOfMonth(), "4500", null);
        duplicate(() -> store.createFees(cashier, List.of(sampleFund, duplicateService)));
        check(store.fees(cashier, month).size() == 1, "Rollback danh mục nhập lô");
        var management = new FeeInput("Phí quản lý lô", FeeKind.MANAGEMENT, month, month.atEndOfMonth(), "7000", null);
        check(store.createFees(cashier, List.of(sampleFund, management)) == 4, "Nhập hai khoản cho hai hộ");
        Fee managed = store.fees(admin, month).stream().filter(f -> f.kind() == FeeKind.MANAGEMENT).findFirst().orElseThrow();
        var bills = store.bills(cashier, month, managed.id(), "");
        rejected(() -> store.batch(cashier, managed.id(), List.of(new Payment(bills.get(0).id(), "1000"),
                new Payment(bills.get(1).id(), "99999999")), Method.CASH));
        check(store.receipts(admin, bills.get(0).id()).isEmpty(), "Rollback thu phí bắt buộc");
        check(store.batch(cashier, managed.id(), List.of(new Payment(bills.get(0).id(), "1000"),
                new Payment(bills.get(1).id(), "2000")), Method.TRANSFER) == 2, "Thu hàng loạt phí bắt buộc");
        Fee emptyFund = store.fees(admin, month).stream().filter(f -> f.name().equals(sampleFund.name())).findFirst().orElseThrow();
        store.deleteFee(cashier, emptyFund.id());
        check(store.bills(cashier, month, emptyFund.id(), "").isEmpty(), "Xóa khoản chưa thu và công nợ");
        Bill service = store.bills(cashier, month, null, home.room()).get(0);
        check(service.expected().compareTo(money("400000")) == 0, "Tính phí theo diện tích");
        long first = store.pay(cashier, service.id(), "150000", Method.CASH);
        rejected(() -> store.editFee(cashier, serviceFee, "Không được sửa", month.atEndOfMonth(), "5000"));
        rejected(() -> store.deleteFee(cashier, serviceFee));
        rejected(() -> store.pay(cashier, service.id(), "250001", Method.CASH));
        store.pay(cashier, service.id(), "250000", Method.TRANSFER);
        check(store.bills(cashier, month, null, home.room()).get(0).status().equals("Đã nộp"), "Thu đủ");
        rejected(() -> store.voidReceipt(cashier, first, "Thử quyền"));
        store.voidReceipt(admin, first, "Phiếu ghi nhầm");
        check(store.bills(cashier, month, null, home.room()).get(0).remaining().compareTo(money("150000")) == 0, "Khôi phục số dư");

        store.createFee(cashier, "Quỹ kiểm thử", FeeKind.VOLUNTARY, month, month.atEndOfMonth(), "", home.id());
        Fee fund = store.fees(cashier, month).stream().filter(f -> f.kind() == FeeKind.VOLUNTARY).findFirst().orElseThrow();
        Bill donation = store.bills(cashier, month, fund.id(), "").get(0);
        rejected(() -> store.batch(cashier, fund.id(), List.of(new Payment(donation.id(), "30000"),
                new Payment(service.id(), "10000")), Method.CASH));
        check(store.receipts(cashier, donation.id()).isEmpty(), "Lô lỗi không được ghi thu");
        check(store.batch(cashier, fund.id(), List.of(new Payment(donation.id(), "90000")), Method.CASH) == 1, "Nhập quỹ");
        long canceled = store.pay(cashier, donation.id(), "10000", Method.CASH);
        store.voidReceipt(admin, canceled, "Không tính trong báo cáo");
        Summary totals = store.statistics(admin, month.atDay(1), month.plusMonths(1).atDay(1)).summaries().stream()
                .filter(s -> s.kind() == FeeKind.VOLUNTARY).findFirst().orElseThrow();
        check(totals.contributors() == 1 && totals.collected().compareTo(money("90000")) == 0
                && totals.overdue().signum() == 0, "Tỷ lệ đóng góp và công nợ");
        check(store.statistics(admin, today, today.plusDays(1)).received().compareTo(money("343000")) == 0, "Tổng thực thu");
        check(store.logs(admin, today, today, "RECEIPT_VOID").size() == 2, "Nhật ký lọc ngày và thao tác");
        check(store.logs(admin, today.plusDays(1), today.plusDays(1), "RECEIPT_VOID").isEmpty(), "Lọc nhật ký rỗng");

        store.createFee(cashier, "Quỹ chỉ có phiếu hủy", FeeKind.VOLUNTARY, month, month.atEndOfMonth(), "", home.id());
        Fee voidOnly = store.fees(admin, month).stream().filter(f -> f.name().equals("Quỹ chỉ có phiếu hủy")).findFirst().orElseThrow();
        long only = store.pay(cashier, store.bills(cashier, month, voidOnly.id(), home.room()).get(0).id(), "10000", Method.CASH);
        store.voidReceipt(admin, only, "Giữ lịch sử");
        rejected(() -> store.editFee(admin, voidOnly.id(), "Không sửa phiếu hủy", month.atEndOfMonth(), ""));
        rejected(() -> store.deleteFee(admin, voidOnly.id()));

        store.createRole(admin, "Chỉ tra cứu", Set.of(Permission.HOUSE_VIEW));
        var role = store.roles(admin).stream().filter(r -> r.label().equals("Chỉ tra cứu")).findFirst().orElseThrow();
        store.createAccount(admin, "view." + suffix, "Người xem thử", "0900000090", role, pin);
        var viewer = store.login("view." + suffix, pin);
        check(viewer.has(Permission.HOUSE_VIEW) && !viewer.has(Permission.FEES), "Quyền tùy chọn");
        check(store.homes(viewer, "QA-").size() == 2, "Đọc theo vai trò tùy chọn");
        rejected(() -> store.fees(viewer, month));
        rejected(() -> store.createRole(viewer, "Vai trò trái quyền", Set.of(Permission.HOUSE_VIEW)));
        rejected(() -> store.createRole(admin, "Tự quản trị", Set.of(Permission.ACCOUNTS)));
        store.setAccount(admin, viewer.id(), Role.CASHIER, Status.ACTIVE);
        check(store.fees(viewer, month).size() >= 2, "Phiên cũ dùng quyền đã cập nhật từ DB");
        rejected(() -> store.deleteAccount(admin, admin.id()));
        store.deleteAccount(admin, cashier.id());
        rejected(() -> store.login(username, pin));
        check(store.accounts(admin).stream().noneMatch(a -> a.id() == cashier.id()), "Ẩn tài khoản đã xóa");
        rejected(() -> store.bills(cashier, month, null, home.room()));
        Receipt archived = store.receiptForExport(admin, first);
        check(archived.voided() && archived.collector().equals("Thủ quỹ kiểm thử"), "Giữ biên lai sau khi xóa tài khoản");
        check(store.logs(admin, today, today, "ACCOUNT_DELETE").size() == 1, "Ghi nhật ký xóa tài khoản");
        if (!System.getenv().getOrDefault("BLUEMOON_TEST_OUTPUT", "").isBlank()) {
            Path out = Path.of(System.getenv("BLUEMOON_TEST_OUTPUT"));
            Files.createDirectories(out);
            Exports.receipt(out.resolve("receipt.pdf"), archived, "150.000 ₫", "25/12/2026 10:00:00");
            Exports.workbook(out.resolve("residence.xlsx"), new String[]{"Phòng", "Họ tên", "CCCD"},
                    java.util.Collections.singletonList(new String[]{home.room(), "Nguyễn Kiểm Thử", "000000000012"}));
        }
        System.out.println("PASS: kịch bản tích hợp MySQL.");
    }

    public static void main(String[] args) throws Exception {
        businessRules();
        if (args.length == 1 && args[0].equals("--mysql")) database();
        if (args.length == 1 && args[0].equals("--isolation")) {
            String url = System.getenv("BLUEMOON_DB_URL");
            check(url != null && url.matches("jdbc:mysql://[^/]+/bluemoon_test_alt(?:\\?.*)?"), "Schema thử thứ hai");
            Store store = new Store();
            char[] pin = "TestOnly-456".toCharArray();
            store.bootstrap("testadmin", "Admin schema khác", "0900001234", pin);
            Account admin = store.login("testadmin", pin);
            var homes = store.homes(admin, "");
            check(homes.size() == 1 && homes.get(0).room().equals("ALT-ONLY"), "Dữ liệu không giao nhau");
            check(store.fees(admin, YearMonth.now()).isEmpty(), "Khoản thu thuộc schema được chọn");
            System.out.println("PASS: hai schema có tài khoản và dữ liệu độc lập.");
        }
    }
}
