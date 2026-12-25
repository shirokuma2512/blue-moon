package bluemoon;

import java.math.BigDecimal;
import java.sql.*;
import java.time.LocalDate;
import java.time.YearMonth;
import java.util.ArrayList;
import java.util.EnumSet;
import java.util.List;
import java.util.Set;
import static bluemoon.Rules.*;

/** JDBC, quyền truy cập trực tiếp trên DB và giao dịch cho dữ liệu BlueMoon. */
final class Store {
    record Account(long id, String username, String name, String phone, Role role, Status status,
                   Long customRoleId, String customRoleName, Set<Permission> permissions) {
        boolean admin() { return role == Role.ADMIN && customRoleId == null; }
        boolean has(Permission permission) { return admin() || permissions.contains(permission); }
        String roleLabel() { return customRoleId != null ? customRoleName : admin() ? "Quản trị viên" : "Thủ quỹ"; }
    }
    record RoleChoice(Role base, Long customId, String label) {
        @Override public String toString() { return label; }
    }
    record Home(long id, String room, BigDecimal area, String owner, String phone, boolean active) {
        public String toString() { return room + " · " + owner; }
    }
    record Person(long id, long home, String name, LocalDate birth, String citizenId, String relation, String status) {}
    record Fee(long id, String name, FeeKind kind, LocalDate period, LocalDate due, BigDecimal rate, boolean hasReceipts) {
        public String toString() { return name + " · " + YearMonth.from(period); }
    }
    record Bill(long id, String room, String owner, String fee, FeeKind kind, LocalDate due,
                BigDecimal expected, BigDecimal paid) {
        BigDecimal remaining() { return expected.subtract(paid).max(ZERO); }
        String status() {
            if (kind == FeeKind.VOLUNTARY) return paid.signum() > 0 ? "Đã góp" : "Chưa góp";
            if (remaining().signum() == 0) return "Đã nộp";
            return paid.signum() == 0 ? "Chưa nộp" : "Nộp một phần";
        }
    }
    record Receipt(long id, String room, String owner, String fee, LocalDate period, BigDecimal amount, String collectedAt,
                   String collector, Method method, boolean voided) {}
    record Summary(String fee, FeeKind kind, long households, long contributors,
                   BigDecimal collected, BigDecimal overdue) {}
    record Statistics(List<Summary> summaries, List<String[]> debts, BigDecimal received) {}
    record Payment(long bill, String amount) {}
    record FeeInput(String name, FeeKind kind, YearMonth period, LocalDate due, String rate, Long home) {}

    interface Read<T> { T map(ResultSet rs) throws SQLException; }
    interface Work<T> { T run(Connection c) throws SQLException; }

    private final String url;
    private final String user;
    private final String password;

    Store() {
        url = System.getenv().getOrDefault("BLUEMOON_DB_URL",
                "jdbc:mysql://localhost:3306/bluemoon?characterEncoding=UTF-8&connectTimeout=4000&socketTimeout=5000");
        user = System.getenv().getOrDefault("BLUEMOON_DB_USER", "bluemoon_app");
        password = System.getenv().getOrDefault("BLUEMOON_DB_PASSWORD", "");
    }

    Connection connect() throws SQLException {
        return DriverManager.getConnection(url, user, password);
    }

    <T> T read(Work<T> work) throws SQLException {
        try (Connection c = connect()) { return work.run(c); }
    }

    private <T> T tx(Work<T> work) throws SQLException {
        try (Connection c = connect()) {
            c.setTransactionIsolation(Connection.TRANSACTION_READ_COMMITTED);
            c.setAutoCommit(false);
            try {
                T result = work.run(c);
                c.commit();
                return result;
            } catch (SQLException | RuntimeException error) {
                try { c.rollback(); } catch (SQLException rollback) { error.addSuppressed(rollback); }
                throw error;
            }
        }
    }

    private static PreparedStatement stmt(Connection c, String sql, boolean key, Object... args) throws SQLException {
        PreparedStatement p = key ? c.prepareStatement(sql, Statement.RETURN_GENERATED_KEYS) : c.prepareStatement(sql);
        try {
            for (int i = 0; i < args.length; i++) p.setObject(i + 1, args[i]);
            return p;
        } catch (SQLException error) {
            p.close();
            throw error;
        }
    }

    private static <T> List<T> query(Connection c, Read<T> map, String sql, Object... args) throws SQLException {
        try (PreparedStatement p = stmt(c, sql, false, args); ResultSet rs = p.executeQuery()) {
            var rows = new ArrayList<T>();
            while (rs.next()) rows.add(map.map(rs));
            return rows;
        }
    }

    private static int exec(Connection c, String sql, Object... args) throws SQLException {
        try (PreparedStatement p = stmt(c, sql, false, args)) { return p.executeUpdate(); }
    }

    private static long insert(Connection c, String sql, Object... args) throws SQLException {
        try (PreparedStatement p = stmt(c, sql, true, args)) {
            p.executeUpdate();
            try (ResultSet rs = p.getGeneratedKeys()) {
                if (!rs.next()) throw new SQLException("Thiếu khóa sinh tự động");
                return rs.getLong(1);
            }
        }
    }

    private static <T> T one(List<T> rows, String error) {
        require(!rows.isEmpty(), error);
        return rows.get(0);
    }

    // Tài khoản đã xóa vẫn là chủ thể của biên lai và nhật ký, nhưng không thể đăng nhập.
    private static final String ACCOUNTS = """
        SELECT u.*, ar.id AS custom_id, ar.name AS custom_name
        FROM app_user u LEFT JOIN account_custom_role cr ON cr.user_id=u.id
        LEFT JOIN access_role ar ON ar.id=cr.role_id
        WHERE NOT EXISTS (SELECT 1 FROM account_retirement d WHERE d.user_id=u.id)
        """;
    private static final Set<Permission> CASHIER_PERMISSIONS = Set.of(Permission.HOUSE_VIEW, Permission.FEES,
            Permission.FEE_MANAGE, Permission.COLLECTION);

    private static Account account(ResultSet r) throws SQLException {
        Role base = Role.valueOf(r.getString("role"));
        Long custom = r.getObject("custom_id", Long.class);
        return new Account(r.getLong("id"), r.getString("username"), r.getString("full_name"),
                r.getString("phone"), base, Status.valueOf(r.getString("status")), custom, r.getString("custom_name"),
                custom == null && base == Role.CASHIER ? CASHIER_PERMISSIONS : Set.of());
    }

    private static Account withPermissions(Connection c, Account a) throws SQLException {
        if (a.customRoleId() == null) return a;
        var grants = query(c, r -> Permission.valueOf(r.getString(1)),
                "SELECT permission FROM access_grant WHERE role_id=?", a.customRoleId());
        return new Account(a.id(), a.username(), a.name(), a.phone(), a.role(), a.status(),
                a.customRoleId(), a.customRoleName(), Set.copyOf(grants));
    }

    private static void audit(Connection c, Long by, String action, Object target, String detail) throws SQLException {
        exec(c, "INSERT INTO audit_log(actor_id,action,target,detail) VALUES(?,?,?,?)",
                by, action, target.toString(), detail);
    }

    private static Account allowed(Connection c, Account session, Permission... any) throws SQLException {
        Account live = one(query(c, Store::account, ACCOUNTS + " AND u.id=?", session.id()),
                "Phiên đăng nhập hết hiệu lực.");
        require(live.status() == Status.ACTIVE, "Tài khoản đã mất quyền truy cập.");
        live = withPermissions(c, live);
        if (any.length > 0) require(java.util.Arrays.stream(any).anyMatch(live::has), "Tài khoản không có quyền thực hiện thao tác này.");
        return live;
    }

    Account login(String user, char[] secret) throws SQLException {
        String login = username(user);
        return read(c -> withPermissions(c, one(query(c, r -> {
            require(matches(secret, r.getString("password_hash")), "Sai tên đăng nhập hoặc mật khẩu.");
            Account a = account(r);
            require(a.status() == Status.ACTIVE, a.status() == Status.PENDING ? "Tài khoản đang chờ duyệt." : "Tài khoản đã bị khóa.");
            return a;
        }, ACCOUNTS + " AND u.username=?", login), "Sai tên đăng nhập hoặc mật khẩu.")));
    }

    void register(String user, String name, String phone, char[] secret) throws SQLException {
        String login = username(user);
        String hash = passwordHash(secret);
        tx(c -> {
            long id = insert(c, "INSERT INTO app_user(username,full_name,phone,password_hash) VALUES(?,?,?,?)",
                    login, text(name, 100, "Họ tên"), phone(phone), hash);
            audit(c, id, "REGISTER", "Tài khoản " + id, "Chờ duyệt");
            return id;
        });
    }

    void createAccount(Account session, String user, String name, String phone, Role role, char[] secret) throws SQLException {
        createAccount(session, user, name, phone, new RoleChoice(role, null, role.name()), secret);
    }

    void createAccount(Account session, String user, String name, String phone, RoleChoice role, char[] secret) throws SQLException {
        String login = username(user);
        String hash = passwordHash(secret);
        tx(c -> {
            Account actor = allowed(c, session, Permission.ACCOUNTS);
            require(actor.admin() || role.base() != Role.ADMIN, "Chỉ quản trị viên được gán vai trò quản trị.");
            long id = insert(c, "INSERT INTO app_user(username,full_name,phone,password_hash,role,status) VALUES(?,?,?,?,?,'ACTIVE')",
                    login, text(name, 100, "Họ tên"), phone(phone), hash, role.base().name());
            assignCustomRole(c, id, role);
            audit(c, session.id(), "ACCOUNT_CREATE", id, role.label());
            return null;
        });
    }

    void bootstrap(String user, String name, String phone, char[] secret) throws SQLException {
        String login = username(user);
        String hash = passwordHash(secret);
        read(c -> {
            String lockName = one(query(c, r -> r.getString(1),
                    "SELECT CONCAT('bluemoon:',LEFT(SHA2(DATABASE(),256),40),':bootstrap')"), "Chưa chọn schema BlueMoon.");
            long lock = one(query(c, r -> r.getLong(1), "SELECT GET_LOCK(?,4)", lockName),
                    "Không thể khóa khởi tạo.");
            require(lock == 1, "Đang có phiên khởi tạo khác.");
            try {
                require(query(c, r -> r.getLong(1), "SELECT id FROM app_user WHERE role='ADMIN' LIMIT 1").isEmpty(),
                        "Cơ sở dữ liệu đã có Admin.");
                exec(c, "INSERT INTO app_user(username,full_name,phone,password_hash,role,status) VALUES(?,?,?,?,'ADMIN','ACTIVE')",
                        login, text(name, 100, "Họ tên"), phone(phone), hash);
            } finally {
                exec(c, "DO RELEASE_LOCK(?)", lockName);
            }
            return null;
        });
    }

    List<Account> accounts(Account session) throws SQLException {
        return read(c -> {
            allowed(c, session, Permission.ACCOUNTS);
            return query(c, Store::account, ACCOUNTS + " ORDER BY u.status='PENDING' DESC,u.username");
        });
    }

    void setAccount(Account session, long id, Role role, Status status) throws SQLException {
        setAccount(session, id, new RoleChoice(role, null, role.name()), status);
    }

    void setAccount(Account session, long id, RoleChoice role, Status status) throws SQLException {
        require(id != session.id(), "Dùng mục hồ sơ để thay đổi thông tin của chính bạn.");
        tx(c -> {
            Account actor = accountChangeActor(c, session, id);
            require(actor.admin() || role.base() != Role.ADMIN, "Chỉ quản trị viên được gán vai trò quản trị.");
            require(exec(c, "UPDATE app_user SET role=?,status=? WHERE id=?", role.base().name(), status.name(), id) == 1,
                    "Tài khoản không tồn tại.");
            assignCustomRole(c, id, role);
            audit(c, session.id(), "ACCOUNT_STATUS", id, role.label() + " / " + status.name());
            return null;
        });
    }

    void deleteAccount(Account session, long id) throws SQLException {
        require(id != session.id(), "Không thể xóa tài khoản đang đăng nhập.");
        tx(c -> {
            accountChangeActor(c, session, id);
            exec(c, """
                    UPDATE app_user SET status='LOCKED',
                        password_hash=CONCAT('600000$',TO_BASE64(RANDOM_BYTES(16)),'$',TO_BASE64(RANDOM_BYTES(32)))
                    WHERE id=?
                    """, id);
            exec(c, "INSERT INTO account_retirement(user_id,removed_by) VALUES(?,?)", id, session.id());
            audit(c, session.id(), "ACCOUNT_DELETE", id, "Xóa quyền đăng nhập; giữ lịch sử tham chiếu");
            return null;
        });
    }

    private static Account accountChangeActor(Connection c, Account session, long target) throws SQLException {
        // Tuần tự hóa thay đổi Admin để hai phiên không thể khóa/xóa lẫn nhau.
        query(c, r -> r.getLong(1), "SELECT id FROM app_user WHERE role='ADMIN' ORDER BY id FOR UPDATE");
        Account actor = allowed(c, session, Permission.ACCOUNTS);
        one(query(c, r -> r.getLong(1), "SELECT id FROM app_user WHERE id=? FOR UPDATE", target), "Tài khoản không tồn tại.");
        Account current = one(query(c, Store::account, ACCOUNTS + " AND u.id=?", target),
                "Tài khoản không tồn tại hoặc đã xóa.");
        require(actor.admin() || !current.admin(), "Chỉ quản trị viên được thay đổi tài khoản quản trị.");
        return actor;
    }

    private static void assignCustomRole(Connection c, long id, RoleChoice role) throws SQLException {
        if (role.customId() != null) {
            require(role.base() == Role.CASHIER, "Vai trò tùy chọn phải dùng nhóm tài khoản thường.");
            exec(c, "INSERT INTO account_custom_role(user_id,role_id) VALUES(?,?) "
                    + "ON DUPLICATE KEY UPDATE role_id=?", id, role.customId(), role.customId());
        } else {
            exec(c, "DELETE FROM account_custom_role WHERE user_id=?", id);
        }
    }

    List<RoleChoice> roles(Account session) throws SQLException {
        return read(c -> {
            Account actor = allowed(c, session, Permission.ACCOUNTS);
            List<RoleChoice> result = new ArrayList<>();
            if (actor.admin()) result.add(new RoleChoice(Role.ADMIN, null, "Quản trị viên"));
            result.add(new RoleChoice(Role.CASHIER, null, "Thủ quỹ"));
            result.addAll(query(c, r -> new RoleChoice(Role.CASHIER, r.getLong(1), r.getString(2)),
                    "SELECT id,name FROM access_role ORDER BY name"));
            return result;
        });
    }

    void createRole(Account session, String name, Set<Permission> permissions) throws SQLException {
        String title = text(name, 80, "Tên vai trò");
        require(!title.equalsIgnoreCase("Quản trị viên") && !title.equalsIgnoreCase("Thủ quỹ"), "Tên vai trò đã được dành sẵn.");
        require(!permissions.isEmpty(), "Chọn ít nhất một quyền.");
        require(!permissions.contains(Permission.ACCOUNTS), "Quản lý tài khoản dành cho quản trị viên hệ thống.");
        var grants = EnumSet.copyOf(permissions);
        if (grants.contains(Permission.FEE_MANAGE)) grants.add(Permission.FEES);
        if (grants.contains(Permission.VOID)) grants.add(Permission.COLLECTION);
        if (grants.contains(Permission.HOUSE_MANAGE) || grants.contains(Permission.RESIDENT)
                || grants.contains(Permission.RESIDENCE_EXPORT)) grants.add(Permission.HOUSE_VIEW);
        tx(c -> {
            require(allowed(c, session).admin(), "Chỉ quản trị viên được tạo vai trò.");
            long role = insert(c, "INSERT INTO access_role(name) VALUES(?)", title);
            for (Permission grant : grants) {
                exec(c, "INSERT INTO access_grant(role_id,permission) VALUES(?,?)", role, grant.name());
            }
            audit(c, session.id(), "ROLE_CREATE", role, title + " | " + String.join(", ", grants.stream().map(Enum::name).toList()));
            return null;
        });
    }

    void profile(Account session, String name, String phone, char[] oldPassword, char[] newPassword) throws SQLException {
        String replacement = newPassword.length == 0 ? null : passwordHash(newPassword);
        tx(c -> {
            allowed(c, session);
            String existing = one(query(c, r -> r.getString(1), "SELECT password_hash FROM app_user WHERE id=? FOR UPDATE",
                    session.id()), "Tài khoản không tồn tại.");
            require(matches(oldPassword, existing), "Sai mật khẩu hiện tại.");
            exec(c, "UPDATE app_user SET full_name=?,phone=?,password_hash=? WHERE id=?",
                    text(name, 100, "Họ tên"), phone(phone), replacement == null ? existing : replacement, session.id());
            audit(c, session.id(), "PROFILE_UPDATE", session.id(), replacement == null ? "Thông tin cá nhân" : "Đổi mật khẩu");
            return null;
        });
    }

    private static Home home(ResultSet r) throws SQLException {
        return new Home(r.getLong("id"), r.getString("room"), r.getBigDecimal("area"),
                r.getString("owner"), r.getString("phone"), r.getBoolean("active"));
    }

    List<Home> homes(Account session, String term) throws SQLException {
        String filter = "%" + term.strip().replace("!", "!!").replace("%", "!%").replace("_", "!_") + "%";
        return read(c -> {
            Account a = allowed(c, session, Permission.HOUSE_VIEW);
            return query(c, Store::home, """
                SELECT * FROM household WHERE (active OR ?)
                AND (room LIKE ? ESCAPE '!' OR owner LIKE ? ESCAPE '!' OR phone LIKE ? ESCAPE '!')
                ORDER BY active DESC,room
                """, a.has(Permission.HOUSE_MANAGE), filter, filter, filter);
        });
    }

    List<Home> feeTargets(Account session) throws SQLException {
        return read(c -> {
            allowed(c, session, Permission.FEE_MANAGE);
            return query(c, Store::home, "SELECT * FROM household WHERE active ORDER BY room");
        });
    }

    // Danh mục căn hộ đã được DBA nạp. Tại đây chỉ cập nhật thông tin liên hệ và trạng thái.
    void saveHome(Account session, Home existing, String owner, String phone) throws SQLException {
        String contact = text(owner, 100, "Chủ hộ");
        String tel = phone(phone);
        tx(c -> {
            allowed(c, session, Permission.HOUSE_MANAGE);
            Home old = one(query(c, Store::home, "SELECT * FROM household WHERE id=? FOR UPDATE", existing.id()),
                    "Hộ không tồn tại.");
            require(old.active(), "Hộ đã ngừng hoạt động.");
            exec(c, "UPDATE household SET owner=?,phone=? WHERE id=?", contact, tel, old.id());
            audit(c, session.id(), "HOME_EDIT", old.id(), old.room() + " | " + old.owner() + " → " + contact);
            return null;
        });
    }

    void setHomeActive(Account session, Home home, boolean active) throws SQLException {
        tx(c -> {
            allowed(c, session, Permission.HOUSE_MANAGE);
            require(exec(c, "UPDATE household SET active=? WHERE id=? AND active<>?", active, home.id(), active) == 1,
                    "Trạng thái hộ đã thay đổi. Tải lại danh sách.");
            audit(c, session.id(), active ? "HOME_RESUME" : "HOME_ARCHIVE", home.id(), home.room());
            return null;
        });
    }

    static final String PERSON_COLUMNS = "id,household_id,full_name,birth,citizen_id,relation,status";

    private static Person person(ResultSet r) throws SQLException {
        return new Person(r.getLong("id"), r.getLong("household_id"), r.getString("full_name"),
                r.getObject("birth", LocalDate.class), r.getString("citizen_id"), r.getString("relation"),
                r.getString("status"));
    }

    List<Person> people(Account session, Home home) throws SQLException {
        return read(c -> {
            allowed(c, session, Permission.RESIDENT);
            return query(c, Store::person, "SELECT " + PERSON_COLUMNS + " FROM resident WHERE household_id=? ORDER BY id", home.id());
        });
    }

    void savePerson(Account session, Home home, Person existing, String name, LocalDate birth, String citizen, String relation) throws SQLException {
        String fullName = text(name, 100, "Họ tên");
        String relationName = text(relation, 40, "Quan hệ");
        String id = citizen.strip();
        require(id.isEmpty() || id.matches("[0-9]{12}"), "CCCD cần 12 chữ số hoặc bỏ trống nếu chưa được cấp.");
        require(!birth.isAfter(LocalDate.now()), "Ngày sinh không được ở tương lai.");
        tx(c -> {
            allowed(c, session, Permission.RESIDENT);
            Home current = one(query(c, Store::home, "SELECT * FROM household WHERE id=? FOR UPDATE", home.id()), "Hộ không tồn tại.");
            require(current.active(), "Hộ đã ngừng hoạt động.");
            if (existing == null) {
                long person = insert(c, "INSERT INTO resident(household_id,full_name,birth,citizen_id,relation) VALUES(?,?,?,?,?)",
                        home.id(), fullName, birth, id.isEmpty() ? null : id, relationName);
                audit(c, session.id(), "RESIDENT_ADD", person, home.room());
            } else {
                require(exec(c, "UPDATE resident SET full_name=?,birth=?,citizen_id=?,relation=? WHERE id=? AND household_id=?",
                        fullName, birth, id.isEmpty() ? null : id, relationName, existing.id(), home.id()) == 1, "Nhân khẩu không tồn tại.");
                audit(c, session.id(), "RESIDENT_EDIT", existing.id(), home.room());
            }
            return null;
        });
    }

    void recordEvent(Account session, Person person, Event event, LocalDate from, LocalDate to, String note) throws SQLException {
        require(event.temporary() ? to != null && !to.isBefore(from) : to == null && !from.isAfter(LocalDate.now()),
                "Kiểm tra ngày kết thúc hoặc ngày phát sinh biến động.");
        require(!from.isBefore(person.birth()), "Biến động phải từ ngày sinh trở đi.");
        require(note.strip().length() <= 300, "Ghi chú tối đa 300 ký tự.");
        tx(c -> {
            allowed(c, session, Permission.RESIDENT);
            Home home = one(query(c, Store::home, "SELECT * FROM household WHERE id=? FOR UPDATE", person.home()), "Hộ không tồn tại.");
            require(home.active(), "Hộ đã ngừng hoạt động.");
            Person current = one(query(c, Store::person, "SELECT " + PERSON_COLUMNS + " FROM resident WHERE id=? FOR UPDATE", person.id()),
                    "Nhân khẩu không tồn tại.");
            require(!from.isBefore(current.birth()), "Biến động phải từ ngày sinh trở đi.");
            require(!current.status().equals("DECEASED"), "Hồ sơ đã ghi nhận mất.");
            if (event != Event.ARRIVAL) require(current.status().equals("LIVING"), "Nhân khẩu đã chuyển đi.");
            if (!event.temporary()) {
                List<LocalDate> history = query(c, r -> r.getObject(1, LocalDate.class),
                        "SELECT start_on FROM resident_event WHERE resident_id=? AND end_on IS NULL ORDER BY start_on DESC LIMIT 1", person.id());
                require(history.isEmpty() || !from.isBefore(history.get(0)), "Ngày biến động phải theo thứ tự thời gian.");
                String next = switch (event) {
                    case DEATH -> "DECEASED";
                    case DEPARTURE -> "MOVED";
                    default -> "LIVING";
                };
                exec(c, "UPDATE resident SET status=? WHERE id=?", next, person.id());
            }
            insert(c, "INSERT INTO resident_event(resident_id,kind,start_on,end_on,note,actor_id) VALUES(?,?,?,?,?,?)",
                    person.id(), event.name(), from, to, note.strip(), session.id());
            audit(c, session.id(), "RESIDENT_EVENT", person.id(), event.name() + " " + from);
            return null;
        });
    }

    List<String[]> residentReport(Account session, Event filter, LocalDate on) throws SQLException {
        return residentReport(session, filter, on, on, "", false);
    }

    List<String[]> residentReport(Account session, Event filter, LocalDate from, LocalDate to,
                                  String room, boolean includeCitizenId) throws SQLException {
        // Kỳ tạm trú/vắng giao nhau với khoảng lọc. Danh sách hiện tại dựa trên trạng thái hộ và nhân khẩu.
        require(!to.isBefore(from), "Ngày kết thúc phải từ ngày bắt đầu trở đi.");
        String apartment = room.strip();
        return read(c -> {
            allowed(c, session, Permission.RESIDENCE_EXPORT);
            if (filter == null) {
                return query(c, Store::residenceRow,
                        """
                        SELECT h.room,p.full_name,p.birth,p.relation,NULL,NULL,IF(?,p.citizen_id,NULL),'',p.status
                        FROM resident p JOIN household h ON h.id=p.household_id
                        WHERE h.active AND p.status='LIVING' AND (?='' OR h.room=?) ORDER BY h.room,p.full_name,p.id
                        """, includeCitizenId, apartment, apartment);
            }
            require(filter.temporary(), "Chọn loại báo cáo tạm trú hoặc tạm vắng.");
            return query(c, Store::residenceRow,
                    """
                    SELECT h.room,p.full_name,p.birth,p.relation,e.start_on,e.end_on,IF(?,p.citizen_id,NULL),e.note,p.status
                    FROM resident_event e JOIN resident p ON p.id=e.resident_id JOIN household h ON h.id=p.household_id
                    WHERE e.kind=? AND e.start_on<=? AND e.end_on>=? AND (?='' OR h.room=?)
                    ORDER BY h.room,p.full_name,e.start_on,e.id
                    """, includeCitizenId, filter.name(), to, from, apartment, apartment);
        });
    }

    private static String[] residenceRow(ResultSet r) throws SQLException {
        return new String[]{r.getString(1), r.getString(2), r.getString(3), r.getString(4),
                r.getString(5), r.getString(6), r.getString(7), r.getString(8), r.getString(9)};
    }

    void recordResidenceExport(Account session, String detail) throws SQLException {
        tx(c -> {
            allowed(c, session, Permission.RESIDENCE_EXPORT);
            audit(c, session.id(), "RESIDENCE_EXPORT", "Báo cáo cư trú", text(detail, 300, "Thông tin xuất"));
            return null;
        });
    }

    List<String[]> history(Account session, Person person) throws SQLException {
        return read(c -> {
            allowed(c, session, Permission.RESIDENT);
            return query(c, r -> new String[]{Event.valueOf(r.getString(1)).toString(), r.getString(2), r.getString(3), r.getString(4), r.getString(5)},
                    """
                    SELECT e.kind,e.start_on,e.end_on,e.note,u.username FROM resident_event e JOIN app_user u ON u.id=e.actor_id
                    WHERE e.resident_id=? ORDER BY e.start_on DESC,e.id DESC
                    """, person.id());
        });
    }

    private static final String FEE_VIEW = """
        SELECT f.*,EXISTS(SELECT 1 FROM assessment a JOIN receipt r ON r.assessment_id=a.id WHERE a.fee_id=f.id) has_receipts
        FROM fee f
        """;

    private static Fee fee(ResultSet r) throws SQLException {
        return new Fee(r.getLong("id"), r.getString("name"), FeeKind.valueOf(r.getString("kind")),
                r.getObject("period_start", LocalDate.class), r.getObject("due_on", LocalDate.class),
                r.getBigDecimal("rate"), r.getBoolean("has_receipts"));
    }

    List<Fee> fees(Account session, YearMonth period) throws SQLException {
        return read(c -> {
            allowed(c, session, Permission.FEES, Permission.COLLECTION);
            return query(c, Store::fee, FEE_VIEW + " WHERE f.period_start=? ORDER BY f.kind,f.name", period.atDay(1));
        });
    }

    int createFee(Account session, String name, FeeKind kind, YearMonth period, LocalDate due, String unitRate, Long home) throws SQLException {
        return createFees(session, List.of(new FeeInput(name, kind, period, due, unitRate, home)));
    }

    // Lô khoản thu cùng phát sinh công nợ hoặc cùng rollback nếu bất kỳ dòng nào lỗi.
    int createFees(Account session, List<FeeInput> inputs) throws SQLException {
        require(!inputs.isEmpty() && inputs.size() <= 500, "Mỗi lô cần từ 1 đến 500 khoản thu.");
        return tx(c -> {
            allowed(c, session, Permission.FEE_MANAGE);
            int assessments = 0;
            for (int i = 0; i < inputs.size(); i++) {
                try {
                    assessments += createFee(c, session, inputs.get(i));
                } catch (IllegalArgumentException error) {
                    throw new IllegalArgumentException("Khoản thu " + (i + 1) + ": " + error.getMessage(), error);
                } catch (SQLException error) {
                    if (error.getErrorCode() == 1062) {
                        throw new SQLException("Khoản thu " + (i + 1) + " trùng tên hoặc loại phí bắt buộc trong kỳ.",
                                error.getSQLState(), error.getErrorCode(), error);
                    }
                    throw error;
                }
            }
            return assessments;
        });
    }

    private int createFee(Connection c, Account session, FeeInput input) throws SQLException {
        String title = text(input.name(), 120, "Tên khoản thu");
        LocalDate deadline = due(input.period(), input.due());
        BigDecimal unit = rate(input.kind(), input.rate());
        Long home = input.home();
        require(home == null || input.kind() == FeeKind.VOLUNTARY, "Phí bắt buộc áp dụng cho tất cả hộ đang hoạt động.");
        long id = insert(c, "INSERT INTO fee(name,kind,period_start,due_on,rate) VALUES(?,?,?,?,?)",
                title, input.kind().name(), input.period().atDay(1), deadline, unit);
        int count = home == null
                ? exec(c, "INSERT INTO assessment(fee_id,household_id,area_at_issue,expected) SELECT ?,id,area,ROUND(area*?,0) FROM household WHERE active", id, unit)
                : exec(c, "INSERT INTO assessment(fee_id,household_id,area_at_issue,expected) SELECT ?,id,area,0 FROM household WHERE active AND id=?", id, home);
        require(count > 0, "Chưa có hộ đang hoạt động trong đối tượng áp dụng.");
        audit(c, session.id(), "FEE_CREATE", id, title + " | " + input.period() + " | Số hộ: " + count);
        return count;
    }

    private static void lockFee(Connection c, long id, boolean exclusive) throws SQLException {
        String lock = exclusive ? " FOR UPDATE" : " FOR SHARE";
        one(query(c, r -> r.getLong(1), "SELECT id FROM fee WHERE id=?" + lock, id), "Khoản thu không tồn tại.");
    }

    private static Fee editableFee(Connection c, Account session, long id) throws SQLException {
        allowed(c, session, Permission.FEE_MANAGE);
        lockFee(c, id, true);
        Fee fee = one(query(c, Store::fee, FEE_VIEW + " WHERE f.id=?", id), "Khoản thu không tồn tại.");
        require(!fee.hasReceipts(), "Khoản thu đã có biên lai nên không thể sửa hoặc xóa, kể cả biên lai đã hủy.");
        return fee;
    }

    void editFee(Account session, long id, String name, LocalDate deadline, String unitRate) throws SQLException {
        String title = text(name, 120, "Tên khoản thu");
        tx(c -> {
            Fee current = editableFee(c, session, id);
            LocalDate dueOn = due(YearMonth.from(current.period()), deadline);
            BigDecimal unit = rate(current.kind(), unitRate);
            exec(c, "UPDATE fee SET name=?,due_on=?,rate=? WHERE id=?", title, dueOn, unit, id);
            exec(c, "UPDATE assessment SET expected=ROUND(area_at_issue*?,0) WHERE fee_id=?", unit, id);
            audit(c, session.id(), "FEE_EDIT", id, current.name() + " → " + title + " | " + current.rate() + " → " + unit);
            return null;
        });
    }

    void deleteFee(Account session, long id) throws SQLException {
        tx(c -> {
            Fee current = editableFee(c, session, id);
            exec(c, "DELETE FROM assessment WHERE fee_id=?", id);
            exec(c, "DELETE FROM fee WHERE id=?", id);
            audit(c, session.id(), "FEE_DELETE", id, current.name());
            return null;
        });
    }

    private static final String BILL_VIEW = """
        SELECT a.id,h.room,h.owner,f.name,f.kind,f.due_on,a.expected,COALESCE(p.paid,0)
        FROM assessment a JOIN fee f ON f.id=a.fee_id JOIN household h ON h.id=a.household_id
        LEFT JOIN (SELECT assessment_id,SUM(amount) AS paid FROM receipt WHERE voided_at IS NULL GROUP BY assessment_id) p
            ON p.assessment_id=a.id
        """;

    List<Bill> bills(Account session, YearMonth period, Long fee, String room) throws SQLException {
        return read(c -> {
            allowed(c, session, Permission.COLLECTION);
            return query(c, r -> new Bill(r.getLong(1), r.getString(2), r.getString(3), r.getString(4),
                            FeeKind.valueOf(r.getString(5)), r.getObject(6, LocalDate.class), r.getBigDecimal(7), r.getBigDecimal(8)),
                    BILL_VIEW + " WHERE f.period_start=? AND (? IS NULL OR f.id=?) AND (?='' OR h.room=?) ORDER BY h.room,f.kind,f.name",
                    period.atDay(1), fee, fee, room.strip(), room.strip());
        });
    }

    private void lockBill(Connection c, long bill) throws SQLException {
        // Thu/huỷ cùng giữ khoá chia sẻ trên khoản thu trước khi khoá một dòng công nợ.
        long fee = one(query(c, r -> r.getLong(1), "SELECT fee_id FROM assessment WHERE id=?", bill),
                "Khoản phải thu không tồn tại.");
        lockFee(c, fee, false);
        one(query(c, r -> r.getLong(1), "SELECT id FROM assessment WHERE id=? FOR UPDATE", bill), "Khoản phải thu không tồn tại.");
    }

    private long receive(Connection c, Account session, long bill, BigDecimal amount, Method method) throws SQLException {
        lockBill(c, bill);
        String kind = one(query(c, r -> r.getString(1),
                "SELECT f.kind FROM assessment a JOIN fee f ON f.id=a.fee_id WHERE a.id=?", bill), "Khoản thu không tồn tại.");
        BigDecimal expected = one(query(c, r -> r.getBigDecimal(1), "SELECT expected FROM assessment WHERE id=?", bill), "Khoản thu không tồn tại.");
        BigDecimal paid = one(query(c, r -> r.getBigDecimal(1),
                "SELECT COALESCE(SUM(amount),0) FROM receipt WHERE assessment_id=? AND voided_at IS NULL", bill), "Không đọc được số dư.");
        obligation(amount, expected, paid, FeeKind.valueOf(kind));
        long id = insert(c, """
                INSERT INTO receipt(assessment_id,amount,actor_id,method,room_at_issue,owner_at_issue,collector_at_issue)
                SELECT a.id,?,?,?,h.room,h.owner,u.full_name
                FROM assessment a JOIN household h ON a.household_id=h.id JOIN app_user u ON u.id=?
                WHERE a.id=?
                """, amount, session.id(), method.name(), session.id(), bill);
        audit(c, session.id(), "RECEIPT_ISSUE", id, amount.toPlainString() + " VND");
        return id;
    }

    long pay(Account session, long bill, String amount, Method method) throws SQLException {
        BigDecimal valid = money(amount);
        return tx(c -> {
            allowed(c, session, Permission.COLLECTION);
            return receive(c, session, bill, valid, method);
        });
    }

    int batch(Account session, long fee, List<Payment> payments, Method method) throws SQLException {
        require(!payments.isEmpty() && payments.size() <= 2000, "Mỗi lô cần từ 1 đến 2.000 hộ.");
        var ordered = payments.stream().sorted(java.util.Comparator.comparingLong(Payment::bill)).toList();
        require(ordered.stream().map(Payment::bill).distinct().count() == ordered.size(), "Có hộ bị lặp trong lô.");
        List<BigDecimal> amounts = ordered.stream().map(p -> money(p.amount())).toList();
        return tx(c -> {
            allowed(c, session, Permission.COLLECTION);
            lockFee(c, fee, false);
            for (int i = 0; i < ordered.size(); i++) {
                long bill = ordered.get(i).bill();
                one(query(c, r -> r.getLong(1), """
                    SELECT a.id FROM assessment a JOIN fee f ON f.id=a.fee_id
                    WHERE a.id=? AND f.id=?
                    """, bill, fee), "Một dòng không thuộc khoản thu đã chọn.");
                receive(c, session, bill, amounts.get(i), method);
            }
            return ordered.size();
        });
    }

    private static final String RECEIPT_VIEW = """
        SELECT r.id,r.room_at_issue,r.owner_at_issue,f.name,f.period_start,r.amount,r.collected_on,r.collector_at_issue,r.method,r.voided_at
        FROM receipt r JOIN assessment a ON a.id=r.assessment_id JOIN fee f ON f.id=a.fee_id
        """;

    private static Receipt receipt(ResultSet r) throws SQLException {
        return new Receipt(r.getLong(1), r.getString(2), r.getString(3), r.getString(4), r.getObject(5, LocalDate.class),
                r.getBigDecimal(6), r.getString(7), r.getString(8), Method.valueOf(r.getString(9)), r.getTimestamp(10) != null);
    }

    List<Receipt> receipts(Account session, long bill) throws SQLException {
        return read(c -> {
            allowed(c, session, Permission.COLLECTION);
            return query(c, Store::receipt, RECEIPT_VIEW + " WHERE r.assessment_id=? ORDER BY r.id DESC", bill);
        });
    }

    Receipt receiptForExport(Account session, long id) throws SQLException {
        return read(c -> {
            allowed(c, session, Permission.COLLECTION);
            return one(query(c, Store::receipt, RECEIPT_VIEW + " WHERE r.id=?", id), "Biên lai không tồn tại.");
        });
    }

    void voidReceipt(Account session, long id, String reason) throws SQLException {
        String explanation = text(reason, 300, "Lý do hủy");
        tx(c -> {
            allowed(c, session, Permission.VOID);
            long bill = one(query(c, r -> r.getLong(1), "SELECT assessment_id FROM receipt WHERE id=?", id), "Biên lai không tồn tại.");
            lockBill(c, bill);
            require(exec(c, "UPDATE receipt SET voided_at=CURRENT_TIMESTAMP,voided_by=?,void_reason=? WHERE id=? AND voided_at IS NULL",
                    session.id(), explanation, id) == 1, "Biên lai đã hủy.");
            audit(c, session.id(), "RECEIPT_VOID", id, explanation);
            return null;
        });
    }

    Statistics statistics(Account session, LocalDate start, LocalDate end) throws SQLException {
        // Tổng hợp công nợ và thực thu từ cùng một ảnh chụp giao dịch, kể cả khi thủ quỹ vừa ghi thu.
        try (Connection c = connect()) {
            c.setTransactionIsolation(Connection.TRANSACTION_REPEATABLE_READ);
            c.setReadOnly(true);
            c.setAutoCommit(false);
            allowed(c, session, Permission.STATS);
            LocalDate asOf = one(query(c, r -> r.getObject(1, LocalDate.class), "SELECT CURRENT_DATE"), "Không đọc được ngày báo cáo.");
            Statistics values = new Statistics(summaries(c, start, end, asOf), debts(c, start, end, asOf), cashReceived(c, start, end));
            c.commit();
            return values;
        }
    }

    private List<Summary> summaries(Connection c, LocalDate start, LocalDate end, LocalDate asOf) throws SQLException {
            return query(c, r -> new Summary(r.getString(1), FeeKind.valueOf(r.getString(2)), r.getLong(3),
                            r.getLong(4), r.getBigDecimal(5), r.getBigDecimal(6)),
                    """
                    SELECT f.name,f.kind,COUNT(a.id),SUM(CASE WHEN COALESCE(p.paid,0)>0 THEN 1 ELSE 0 END),
                           SUM(COALESCE(p.paid,0)),
                           SUM(CASE WHEN f.kind<>'VOLUNTARY' AND f.due_on<?
                                    THEN GREATEST(a.expected-COALESCE(p.paid,0),0) ELSE 0 END)
                    FROM fee f JOIN assessment a ON a.fee_id=f.id
                    LEFT JOIN (SELECT assessment_id,SUM(amount) AS paid FROM receipt WHERE voided_at IS NULL GROUP BY assessment_id) p
                        ON p.assessment_id=a.id
                    WHERE f.period_start>=? AND f.period_start<?
                    GROUP BY f.kind,f.name ORDER BY f.kind,f.name
                    """, asOf, start, end);
    }

    private BigDecimal cashReceived(Connection c, LocalDate start, LocalDate end) throws SQLException {
        return one(query(c, r -> r.getBigDecimal(1),
                "SELECT COALESCE(SUM(amount),0) FROM receipt WHERE voided_at IS NULL AND collected_on>=? AND collected_on<?",
                start.atStartOfDay(), end.atStartOfDay()), "Không đọc được tổng thực thu.");
    }

    private List<String[]> debts(Connection c, LocalDate start, LocalDate end, LocalDate asOf) throws SQLException {
            return query(c, r -> new String[]{r.getString(2),r.getString(3),r.getString(4),r.getString(6),
                            r.getBigDecimal(7).subtract(r.getBigDecimal(8)).toPlainString()},
                    BILL_VIEW + """
                    WHERE f.period_start>=? AND f.period_start<? AND f.kind<>'VOLUNTARY'
                      AND f.due_on<? AND a.expected>COALESCE(p.paid,0) ORDER BY f.due_on,h.room
                    """, start, end, asOf);
    }

    List<String[]> logs(Account session) throws SQLException {
        return logs(session, null, null, "");
    }

    List<String> logActions(Account session) throws SQLException {
        return read(c -> {
            allowed(c, session, Permission.AUDIT);
            return query(c, r -> r.getString(1), "SELECT DISTINCT action FROM audit_log ORDER BY action");
        });
    }

    List<String[]> logs(Account session, LocalDate from, LocalDate to, String action) throws SQLException {
        // Khoảng nửa mở giữ cả các bản ghi cuối ngày và tận dụng được chỉ mục thời gian.
        require(from == null || to == null || !to.isBefore(from), "Ngày đến phải từ ngày bắt đầu trở đi.");
        var start = from == null ? null : from.atStartOfDay();
        var end = to == null ? null : to.plusDays(1).atStartOfDay();
        return read(c -> {
            allowed(c, session, Permission.AUDIT);
            return query(c, r -> new String[]{r.getString(1),r.getString(2),r.getString(3),r.getString(4),r.getString(5)}, """
                SELECT a.created_on,COALESCE(u.username,'Hệ thống'),a.action,a.target,a.detail
                FROM audit_log a LEFT JOIN app_user u ON u.id=a.actor_id
                WHERE (? IS NULL OR a.created_on>=?) AND (? IS NULL OR a.created_on<?) AND (?='' OR a.action=?)
                ORDER BY a.created_on DESC,a.id DESC LIMIT 500
                """, start, start, end, end, action.strip(), action.strip());
        });
    }
}
