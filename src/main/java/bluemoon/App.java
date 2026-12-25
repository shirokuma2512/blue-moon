package bluemoon;

import java.awt.BorderLayout;
import java.awt.CardLayout;
import java.awt.Color;
import java.awt.Component;
import java.awt.Cursor;
import java.awt.Dimension;
import java.awt.FlowLayout;
import java.awt.Font;
import java.awt.GridBagConstraints;
import java.awt.GridBagLayout;
import java.awt.GridLayout;
import java.awt.Insets;
import java.io.Console;
import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.SQLException;
import java.text.NumberFormat;
import java.time.LocalDate;
import java.time.YearMonth;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.time.format.ResolverStyle;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutionException;
import java.util.function.Consumer;
import javax.swing.*;
import javax.swing.table.DefaultTableCellRenderer;
import javax.swing.table.DefaultTableModel;
import static bluemoon.Rules.*;
import static bluemoon.Store.*;
import static bluemoon.Ui.*;

/** Giao diện Swing theo quyền, tác vụ JDBC chạy nền và các luồng xuất/nhập tệp. */
public final class App {
    private static final DateTimeFormatter DATE = DateTimeFormatter.ofPattern("dd/MM/uuuu").withResolverStyle(ResolverStyle.STRICT);
    private final Store store = new Store();
    private final JFrame frame;
    private final JLabel status = text(" ", 12, false, MUTED);
    private final JProgressBar progress = new JProgressBar();
    private JTextArea loginError;
    private Account session;
    private boolean busy;

    private record LoginView(JPanel panel, JTextField username, JButton submit) {}
    private record Screen(String title, String description, Glyph icon, JPanel content, Runnable load) {}
    private record WorkspaceView(JPanel panel, Runnable openFirst) {}

    private App(JFrame frame) { this.frame = frame; }

    public static void main(String[] args) throws Exception {
        if (args.length == 1 && args[0].equals("--init-admin")) {
            Console console = System.console();
            if (console == null) throw new IllegalStateException("Chạy trực tiếp trong terminal bằng lệnh java.");
            String username = console.readLine("Tên đăng nhập Admin: ");
            String name = console.readLine("Họ và tên: ");
            String phone = console.readLine("Số điện thoại: ");
            char[] password = console.readPassword("Mật khẩu (ít nhất 8 ký tự): ");
            if (username == null || name == null || phone == null || password == null) return;
            try {
                new Store().bootstrap(username, name, phone, password);
                console.printf("Đã tạo tài khoản Admin.%n");
            } finally {
                Arrays.fill(password, '\0');
            }
            return;
        }
        SwingUtilities.invokeLater(() -> {
            Ui.install();
            new App(new JFrame("BlueMoon · Quản lý chung cư")).show();
        });
    }

    private void show() {
        frame.setDefaultCloseOperation(WindowConstants.EXIT_ON_CLOSE);
        frame.setMinimumSize(new Dimension(1040, 660));
        frame.setSize(1220, 760);
        frame.setLocationRelativeTo(null);
        login();
        frame.setVisible(true);
    }

    private static JPanel bar(Component... children) {
        JPanel panel = new JPanel(new FlowLayout(FlowLayout.LEFT, 8, 4));
        panel.setOpaque(false);
        for (Component child : children) panel.add(child);
        return panel;
    }

    private static JButton button(String label, Runnable action) {
        return Ui.button(label, ButtonStyle.SECONDARY, action);
    }

    private static JButton primary(String label, Runnable action) {
        return Ui.button(label, ButtonStyle.PRIMARY, action);
    }

    private static JTextField field(String value, int width) {
        JTextField field = new JTextField(value, width);
        input(field);
        return field;
    }

    private static JPasswordField passwordField(int columns) {
        JPasswordField field = new JPasswordField(columns);
        input(field);
        return field;
    }
    private static LocalDate date(JTextField input) { return LocalDate.parse(input.getText().strip(), DATE); }
    private static YearMonth period(JTextField input) { return YearMonth.parse(input.getText().strip()); }
    private static String day(LocalDate date) { return DATE.format(date); }
    private static String displayDate(String value) {
        if (value == null || value.isBlank()) return "";
        return day(LocalDate.parse(value.substring(0, 10))) + (value.length() > 10 ? value.substring(10) : "");
    }
    private static String vnd(BigDecimal amount) { return NumberFormat.getIntegerInstance(new Locale("vi", "VN")).format(amount) + " ₫"; }
    private static JPanel stack() {
        JPanel panel = new JPanel();
        panel.setOpaque(false);
        panel.setLayout(new BoxLayout(panel, BoxLayout.Y_AXIS));
        return panel;
    }

    private static void addLine(JPanel stack, JComponent component, int gapAfter) {
        component.setAlignmentX(Component.LEFT_ALIGNMENT);
        stack.add(component);
        if (gapAfter > 0) stack.add(Box.createVerticalStrut(gapAfter));
    }

    private JPanel feedback() {
        JPanel footer = new JPanel(new BorderLayout(12, 0));
        footer.setOpaque(false);
        footer.setBorder(space(4, 2, 0, 2));
        progress.setPreferredSize(new Dimension(80, 6));
        progress.setVisible(false);
        progress.setBorderPainted(false);
        progress.setForeground(ACCENT);
        footer.add(status, BorderLayout.CENTER);
        footer.add(progress, BorderLayout.EAST);
        return footer;
    }

    private boolean form(String name, Object... fields) {
        JPanel form = new JPanel(new GridBagLayout());
        form.setBorder(space(8, 4, 8, 4));
        var g = new GridBagConstraints();
        g.insets = new Insets(6, 5, 6, 10);
        g.anchor = GridBagConstraints.WEST;
        for (int row = 0; row < fields.length / 2; row++) {
            g.gridy = row;
            g.gridx = 0;
            g.weightx = 0;
            g.fill = GridBagConstraints.NONE;
            JLabel label = text((String) fields[row * 2], 13, true, INK);
            label.setLabelFor((Component) fields[row * 2 + 1]);
            form.add(label, g);
            g.gridx = 1;
            g.weightx = 1;
            g.fill = GridBagConstraints.HORIZONTAL;
            form.add((Component) fields[row * 2 + 1], g);
        }
        Object[] choices = {"Xác nhận", "Hủy"};
        return JOptionPane.showOptionDialog(frame, form, name, JOptionPane.OK_CANCEL_OPTION,
                JOptionPane.PLAIN_MESSAGE, null, choices, choices[0]) == 0;
    }

    private void message(String content) { JOptionPane.showMessageDialog(frame, content, "BlueMoon", JOptionPane.INFORMATION_MESSAGE); }

    private void fail(Throwable error) {
        String content;
        if (error instanceof DateTimeParseException) {
            content = "Kiểm tra kỳ theo yyyy-MM và ngày theo dd/MM/yyyy.";
        } else if (error instanceof SQLException sql) {
            if (sql.getErrorCode() == 1045) {
                String detail = sql.getMessage();
                content = detail != null && detail.contains("using password: NO")
                        ? "BlueMoon chưa nhận được mật khẩu MySQL. Đặt BLUEMOON_DB_PASSWORD trong PowerShell rồi mở lại ứng dụng."
                        : "MySQL từ chối tài khoản kết nối. Kiểm tra BLUEMOON_DB_USER và mật khẩu MySQL, rồi mở lại ứng dụng từ cùng cửa sổ PowerShell.";
            } else if (sql.getErrorCode() == 1062) {
                String detail = sql.getMessage();
                content = detail != null && detail.startsWith("Khoản thu ") ? detail
                        : "Dữ liệu đã tồn tại. Kiểm tra tên đăng nhập, CCCD, vai trò hoặc tên khoản thu.";
            } else if (sql.getErrorCode() == 1146) {
                content = "MySQL thiếu bảng BlueMoon. Kiểm tra schema rồi chạy db/upgrade_v2.sql trên schema đã cài.";
            } else if (sql.getErrorCode() == 1142) {
                content = "Tài khoản MySQL thiếu quyền thao tác. Đối chiếu quyền trong hướng dẫn nâng cấp.";
            } else if (sql.getSQLState() != null && sql.getSQLState().startsWith("08")) {
                content = "Không kết nối được MySQL hoặc kết nối bị gián đoạn. Kiểm tra máy chủ và tải lại dữ liệu trước khi thử lại.";
            } else if ("45000".equals(sql.getSQLState())) {
                content = sql.getMessage();
            } else {
                content = "Không thể xử lý dữ liệu. Kiểm tra cấu hình MySQL và quyền kết nối. Mã lỗi: " + sql.getErrorCode();
            }
        } else {
            content = error instanceof IllegalArgumentException ? error.getMessage() : "Thao tác gặp lỗi. Hãy kiểm tra cấu hình và thử lại.";
        }
        if (session == null && loginError != null) {
            loginError.setText(content);
            loginError.setVisible(true);
        } else {
            JOptionPane.showMessageDialog(frame, content, "BlueMoon", JOptionPane.ERROR_MESSAGE);
        }
    }

    private <T> void work(Callable<T> action, Consumer<T> result) {
        if (busy) return;
        busy = true;
        Component glass = frame.getGlassPane();
        glass.setCursor(Cursor.getPredefinedCursor(Cursor.WAIT_CURSOR));
        glass.addMouseListener(new java.awt.event.MouseAdapter() {});
        glass.setVisible(true);
        status.setText("Đang xử lý…");
        progress.setVisible(true);
        progress.setIndeterminate(true);
        new SwingWorker<T, Void>() {
            protected T doInBackground() throws Exception { return action.call(); }
            protected void done() {
                glass.setVisible(false);
                for (var listener : glass.getMouseListeners()) glass.removeMouseListener(listener);
                busy = false;
                progress.setIndeterminate(false);
                progress.setVisible(false);
                status.setText(" ");
                try {
                    result.accept(get());
                } catch (ExecutionException ex) {
                    fail(ex.getCause());
                } catch (InterruptedException ex) {
                    Thread.currentThread().interrupt();
                    fail(ex);
                } catch (RuntimeException ex) {
                    fail(ex);
                }
            }
        }.execute();
    }

    private void login() {
        session = null;
        LoginView view = loginView();
        frame.setContentPane(view.panel());
        frame.getRootPane().setDefaultButton(view.submit());
        frame.revalidate();
        frame.repaint();
        SwingUtilities.invokeLater(view.username()::requestFocusInWindow);
    }

    private LoginView loginView() {
        JTextField username = field("", 26);
        JPasswordField password = passwordField(26);
        JButton signIn = primary("Đăng nhập", () -> {
            if (busy) return;
            loginError.setVisible(false);
            String name = username.getText();
            char[] secret = password.getPassword();
            if (name.isBlank() || secret.length == 0) {
                fail(new IllegalArgumentException("Nhập tên đăng nhập và mật khẩu để tiếp tục."));
                Arrays.fill(secret, '\0');
                return;
            }
            password.setText("");
            work(() -> {
                try { return store.login(name, secret); }
                finally { Arrays.fill(secret, '\0'); }
            }, this::workspace);
        });

        JPanel brand = brandPanel();
        brand.setLayout(new BorderLayout());
        JPanel identity = stack();
        identity.setBorder(space(72, 48, 30, 40));
        JLabel wordmark = text("BlueMoon", 25, true, WHITE);
        wordmark.setIcon(icon(Glyph.MOON, MINT, 33));
        wordmark.setIconTextGap(12);
        addLine(identity, wordmark, 72);
        addLine(identity, text("<html>Quản lý<br>chung cư</html>", 49, true, WHITE), 20);
        addLine(identity, text("<html>Tra cứu hộ gia đình,<br>ghi thu và quản lý biên lai.</html>",
                17, false, NAV_LIGHT), 0);
        brand.add(identity, BorderLayout.NORTH);

        JPanel fields = stack();
        JLabel userLabel = text("Tên đăng nhập", 13, true, INK);
        userLabel.setLabelFor(username);
        JLabel passwordLabel = text("Mật khẩu", 13, true, INK);
        passwordLabel.setLabelFor(password);
        loginError = new JTextArea(3, 26);
        loginError.setEditable(false);
        loginError.setFont(font(13, false));
        loginError.setForeground(ERROR);
        loginError.setBackground(ERROR_LIGHT);
        loginError.setBorder(space(9, 11, 9, 11));
        loginError.setLineWrap(true);
        loginError.setWrapStyleWord(true);
        loginError.setVisible(false);
        addLine(fields, text("Đăng nhập", 33, true, INK), 10);
        addLine(fields, text("Dùng tài khoản Ban quản trị hoặc Thủ quỹ.", 14, false, MUTED), 30);
        addLine(fields, userLabel, 7);
        addLine(fields, username, 17);
        addLine(fields, passwordLabel, 7);
        addLine(fields, password, 18);
        addLine(fields, loginError, 12);
        JPanel submit = new JPanel(new BorderLayout());
        submit.setOpaque(false);
        submit.add(signIn);
        addLine(fields, submit, 12);
        JPanel register = new JPanel(new BorderLayout());
        register.setOpaque(false);
        register.add(button("Đăng ký tài khoản", this::register));
        addLine(fields, register, 18);
        addLine(fields, feedback(), 0);

        JPanel form = new JPanel(new GridBagLayout());
        form.setBackground(WHITE);
        var formPosition = new GridBagConstraints();
        formPosition.insets = new Insets(28, 38, 28, 38);
        form.add(fields, formPosition);

        JPanel layout = new JPanel(new GridBagLayout());
        var position = new GridBagConstraints();
        position.fill = GridBagConstraints.BOTH;
        position.weighty = 1;
        position.weightx = .46;
        brand.setPreferredSize(new Dimension(460, 0));
        form.setPreferredSize(new Dimension(570, 0));
        layout.add(brand, position);
        position.gridx = 1;
        position.weightx = .54;
        layout.add(form, position);
        return new LoginView(layout, username, signIn);
    }

    private void register() {
        if (busy) return;
        JTextField name = field("", 22), user = field("", 22), phone = field("", 22);
        JPasswordField password = passwordField(22);
        if (!form("Đăng ký tài khoản", "Họ tên", name, "Số điện thoại", phone, "Tên đăng nhập", user, "Mật khẩu", password)) return;
        loginError.setVisible(false);
        char[] secret = password.getPassword();
        password.setText("");
        work(() -> {
            try { store.register(user.getText(), name.getText(), phone.getText(), secret); return null; }
            finally { Arrays.fill(secret, '\0'); }
        }, ignored -> message("Đã gửi đăng ký. Tài khoản cần được quản trị viên duyệt trước khi đăng nhập."));
    }

    private void workspace(Account account) {
        WorkspaceView view = workspaceView(account);
        frame.getRootPane().setDefaultButton(null);
        frame.setContentPane(view.panel());
        frame.revalidate();
        frame.repaint();
        view.openFirst().run();
    }

    private WorkspaceView workspaceView(Account account) {
        session = account;
        loginError = null;
        List<Screen> screens = new ArrayList<>();
        if (account.has(Permission.HOUSE_VIEW)) screens.add(homes());
        if (account.has(Permission.FEES)) screens.add(fees());
        if (account.has(Permission.COLLECTION)) screens.add(collection());
        if (account.has(Permission.STATS)) screens.add(statistics());
        if (account.has(Permission.ACCOUNTS)) screens.add(accounts());
        if (account.has(Permission.AUDIT)) screens.add(audit());
        if (screens.isEmpty()) screens.add(new Screen("Tài khoản", "Quản trị viên chưa cấp quyền cho màn hình nào.",
                Glyph.PEOPLE, new JPanel(), () -> {}));

        JLabel title = text(screens.get(0).title(), 32, true, INK);
        JLabel description = text(screens.get(0).description(), 14, false, MUTED);
        JPanel header = stack();
        addLine(header, title, 5);
        addLine(header, description, 0);

        JPanel sidebar = new JPanel(new BorderLayout(0, 22));
        sidebar.setBackground(NAVY);
        sidebar.setBorder(space(25, 16, 20, 16));
        sidebar.setPreferredSize(new Dimension(220, 0));
        JPanel brand = stack();
        brand.setBorder(space(0, 8, 0, 8));
        JLabel wordmark = text("BlueMoon", 23, true, WHITE);
        wordmark.setIcon(icon(Glyph.MOON, MINT, 28));
        wordmark.setIconTextGap(10);
        addLine(brand, wordmark, 6);
        addLine(brand, text("Quản lý chung cư", 13, false, NAV_LIGHT), 0);
        sidebar.add(brand, BorderLayout.NORTH);

        JPanel navigation = stack();
        ButtonGroup items = new ButtonGroup();
        var cards = new CardLayout();
        JPanel content = new JPanel(cards);
        Screen first = screens.get(0);
        Runnable openFirst = first.load();
        for (Screen screen : screens) {
            content.add(screen.content(), screen.title());
            JToggleButton item = Ui.navigation(screen.title(), screen.icon(), () -> guarded(() -> {
                title.setText(screen.title());
                description.setText(screen.description());
                cards.show(content, screen.title());
                screen.load().run();
            }));
            item.setMaximumSize(new Dimension(Integer.MAX_VALUE, 43));
            items.add(item);
            item.setSelected(screen == first);
            addLine(navigation, item, 5);
        }
        sidebar.add(navigation, BorderLayout.CENTER);

        JPanel identity = stack();
        identity.setBorder(space(10, 8, 0, 8));
        JLabel name = text(account.name(), 14, true, WHITE);
        name.setToolTipText(account.name());
        name.setMaximumSize(new Dimension(172, 25));
        name.setPreferredSize(new Dimension(172, 25));
        addLine(identity, name, 3);
        JLabel role = text(account.roleLabel(), 13, false, NAV_LIGHT);
        role.setToolTipText(account.roleLabel());
        role.setMaximumSize(new Dimension(172, 24));
        role.setPreferredSize(new Dimension(172, 24));
        addLine(identity, role, 14);
        JPanel accountActions = bar(button("Hồ sơ", this::profile), button("Đăng xuất", () -> { if (!busy) login(); }));
        accountActions.setPreferredSize(new Dimension(172, 42));
        addLine(identity, accountActions, 0);
        sidebar.add(identity, BorderLayout.SOUTH);

        JPanel main = new JPanel(new BorderLayout(0, 18));
        main.setBorder(space(25, 28, 12, 28));
        main.add(header, BorderLayout.NORTH);
        main.add(content, BorderLayout.CENTER);
        main.add(feedback(), BorderLayout.SOUTH);
        JPanel layout = new JPanel(new BorderLayout());
        layout.add(sidebar, BorderLayout.WEST);
        layout.add(main, BorderLayout.CENTER);
        return new WorkspaceView(layout, openFirst);
    }

    private void profile() {
        if (busy) return;
        JTextField name = field(session.name(), 22), phone = field(session.phone(), 22);
        JPasswordField old = passwordField(22), next = passwordField(22);
        if (!form("Hồ sơ cá nhân", "Họ tên", name, "Số điện thoại", phone, "Mật khẩu hiện tại", old, "Mật khẩu mới (nếu đổi)", next)) return;
        char[] current = old.getPassword(), replacement = next.getPassword();
        old.setText(""); next.setText("");
        work(() -> {
            try {
                store.profile(session, name.getText(), phone.getText(), current, replacement);
                return store.login(session.username(), replacement.length > 0 ? replacement : current);
            } finally {
                Arrays.fill(current, '\0');
                Arrays.fill(replacement, '\0');
            }
        }, a -> { workspace(a); status.setText("Đã lưu hồ sơ."); });
    }

    private static JPanel section(Component actions, Component content) {
        JPanel panel = new JPanel(new BorderLayout(0, 12));
        panel.add(actions, BorderLayout.NORTH);
        panel.add(content, BorderLayout.CENTER);
        return panel;
    }

    private static JPanel toolbar(JPanel filters, JPanel actions) {
        JPanel panel = new JPanel(new BorderLayout(12, 0));
        panel.setBackground(WHITE);
        panel.setBorder(outline(BORDER, 12, 7, 8, 7, 8));
        if (actions == null || actions.getComponentCount() == 0) {
            panel.add(filters, BorderLayout.WEST);
            return panel;
        }
        // Chia thành hai hàng nếu tổng độ rộng vượt phần nội dung tại kích thước cửa sổ tối thiểu.
        boolean twoRows = filters.getPreferredSize().width + actions.getPreferredSize().width + 28 > 720;
        ((FlowLayout) actions.getLayout()).setAlignment(twoRows ? FlowLayout.LEFT : FlowLayout.RIGHT);
        panel.add(filters, twoRows ? BorderLayout.NORTH : BorderLayout.WEST);
        panel.add(actions, twoRows ? BorderLayout.SOUTH : BorderLayout.EAST);
        return panel;
    }

    private Path destination(String name, String extension) {
        JFileChooser picker = new JFileChooser();
        picker.setSelectedFile(new java.io.File(name));
        if (picker.showSaveDialog(frame) != JFileChooser.APPROVE_OPTION) return null;
        Path path = picker.getSelectedFile().toPath();
        if (!path.getFileName().toString().toLowerCase(Locale.ROOT).endsWith(extension)) {
            path = path.resolveSibling(path.getFileName() + extension);
        }
        if (Files.exists(path) && JOptionPane.showConfirmDialog(frame, "Thay thế tệp đã có?", "Lưu tệp",
                JOptionPane.YES_NO_OPTION) != JOptionPane.YES_OPTION) return null;
        return path;
    }

    private static final class Grid<T> {
        private final String[] columns;
        private final DefaultTableModel model;
        private final JTable table;
        private final JLabel count = text(" ", 12, false, MUTED);
        private List<T> rows = List.of();
        Grid(String... columns) {
            this.columns = columns;
            model = new DefaultTableModel(columns, 0) {
                public boolean isCellEditable(int row, int column) { return false; }
            };
            table = styled(model);
            table.putClientProperty("empty", "Chưa tải dữ liệu");
            table.setAutoCreateRowSorter(true);
        }
        void data(List<T> values, java.util.function.Function<T, Object[]> cells) {
            rows = values;
            model.setRowCount(0);
            for (T row : rows) model.addRow(cells.apply(row));
            table.putClientProperty("empty", "Không có dữ liệu phù hợp");
            table.repaint();
            count.setText(rows.size() + " bản ghi");
        }
        T chosen() {
            require(table.getSelectedRow() >= 0, "Chọn một dòng trong bảng.");
            return rows.get(table.convertRowIndexToModel(table.getSelectedRow()));
        }
        JButton onSelection(JButton button) {
            button.setEnabled(table.getSelectedRow() >= 0);
            table.getSelectionModel().addListSelectionListener(e -> button.setEnabled(table.getSelectedRow() >= 0));
            return button;
        }
        JPanel scroll() {
            JPanel panel = new JPanel(new BorderLayout());
            panel.setBackground(WHITE);
            panel.setBorder(outline(BORDER, 12, 5, 5, 5, 5));
            count.setBorder(space(7, 9, 3, 9));
            panel.add(Ui.scroll(table), BorderLayout.CENTER);
            panel.add(count, BorderLayout.SOUTH);
            return panel;
        }
        void export(Component owner) {
            JFileChooser picker = new JFileChooser();
            picker.setSelectedFile(new java.io.File("bluemoon.csv"));
            if (picker.showSaveDialog(owner) != JFileChooser.APPROVE_OPTION) return;
            Path path = picker.getSelectedFile().toPath();
            if (Files.exists(path) && JOptionPane.showConfirmDialog(owner, "Thay thế tệp CSV đã có?", "Xuất CSV",
                    JOptionPane.YES_NO_OPTION) != JOptionPane.YES_OPTION) return;
            var csv = new StringBuilder("\ufeff");
            csvRow(csv, columns);
            for (int row = 0; row < model.getRowCount(); row++) {
                String[] values = new String[columns.length];
                for (int col = 0; col < values.length; col++) values[col] = java.util.Objects.toString(model.getValueAt(row, col), "");
                csvRow(csv, values);
            }
            try { Files.writeString(path, csv.toString(), StandardCharsets.UTF_8); }
            catch (java.io.IOException ex) { JOptionPane.showMessageDialog(owner, "Không ghi được tệp CSV."); }
        }
        private static void csvRow(StringBuilder csv, String[] values) {
            for (int i = 0; i < values.length; i++) {
                if (i > 0) csv.append(',');
                String v = values[i];
                if (!v.isEmpty() && "=+-@\t\r\n".indexOf(v.stripLeading().isEmpty() ? v.charAt(0) : v.stripLeading().charAt(0)) >= 0) v = "'" + v;
                csv.append('"').append(v.replace("\"", "\"\"")).append('"');
            }
            csv.append("\r\n");
        }
    }

    private static JTable styled(DefaultTableModel model) {
        JTable table = new JTable(model) {
            @Override
            protected void paintComponent(java.awt.Graphics graphics) {
                super.paintComponent(graphics);
                if (getRowCount() > 0 || !(getClientProperty("empty") instanceof String empty)) return;
                var g = (java.awt.Graphics2D) graphics.create();
                g.setRenderingHint(java.awt.RenderingHints.KEY_TEXT_ANTIALIASING,
                        java.awt.RenderingHints.VALUE_TEXT_ANTIALIAS_ON);
                g.setFont(font(14, true));
                g.setColor(MUTED);
                g.drawString(empty, Math.max(8, (getWidth() - g.getFontMetrics().stringWidth(empty)) / 2),
                        Math.max(28, getVisibleRect().height / 2));
                g.dispose();
            }
        };
        table.setRowHeight(42);
        table.setFont(font(13, false));
        table.setForeground(INK);
        table.setBackground(WHITE);
        table.setShowGrid(false);
        table.setIntercellSpacing(new Dimension(0, 0));
        table.setSelectionBackground(ACCENT_LIGHT);
        table.setSelectionForeground(INK);
        var header = table.getTableHeader();
        header.setFont(font(12, true));
        header.setBackground(CANVAS);
        header.setForeground(MUTED);
        header.setReorderingAllowed(false);
        var defaultHeader = header.getDefaultRenderer();
        header.setDefaultRenderer((grid, value, selected, focused, row, column) -> {
            Component component = defaultHeader.getTableCellRendererComponent(grid, value, selected, focused, row, column);
            if (component instanceof JLabel label) {
                label.setOpaque(true);
                label.setBackground(CANVAS);
                label.setForeground(MUTED);
                label.setFont(font(12, true));
                label.setHorizontalAlignment(column >= 0 && numericColumn(grid.getColumnName(column))
                        ? SwingConstants.RIGHT : SwingConstants.LEFT);
                label.setBorder(space(10, 10, 10, 10));
                label.setToolTipText(String.valueOf(value));
            }
            return component;
        });
        for (int i = 0; i < table.getColumnCount(); i++) {
            var column = table.getColumnModel().getColumn(i);
            String name = table.getColumnName(i);
            int base = header.getFontMetrics(header.getFont()).stringWidth(name) + 28;
            int extra = switch (name) {
                case "Tên khoản thu", "Khoản thu", "Chủ hộ", "Họ và tên", "Họ tên", "Chi tiết", "Ghi chú", "Thời điểm" -> 55;
                default -> 12;
            };
            column.setMinWidth(Math.min(base, 112));
            column.setPreferredWidth(base + extra);
        }
        table.setDefaultRenderer(Object.class, new DefaultTableCellRenderer() {
            @Override
            public Component getTableCellRendererComponent(JTable grid, Object value, boolean selected,
                    boolean focused, int row, int column) {
                super.getTableCellRendererComponent(grid, value, selected, focused, row, column);
                String name = grid.getColumnName(column);
                String item = value == null ? "" : value.toString();
                setHorizontalAlignment(numericColumn(name) ? SwingConstants.RIGHT : SwingConstants.LEFT);
                setBorder(focused ? outline(ACCENT, 4, 0, 10, 0, 10) : space(0, 10, 0, 10));
                setBackground(selected ? ACCENT_LIGHT : row % 2 == 0 ? WHITE : new Color(0xF7FAFC));
                setForeground(INK);
                setFont(font(13, name.equals("Phòng") || name.equals("Trạng thái") || name.equals("Còn lại")));
                setToolTipText(item.isEmpty() ? null : item);
                if (name.equals("Trạng thái")) {
                    setForeground(switch (item) {
                        case "Hợp lệ", "Đã nộp", "Đã góp", "Hoạt động", "Đang hoạt động", "Đang cư trú" -> ACCENT;
                        case "Đã hủy", "Đã khóa", "Chưa nộp", "Đã ngừng" -> Ui.ERROR;
                        case "Chờ duyệt", "Nộp một phần", "Chưa góp" -> new Color(0x855109);
                        default -> MUTED;
                    });
                }
                return this;
            }
        });
        table.setSelectionMode(ListSelectionModel.SINGLE_SELECTION);
        table.setFillsViewportHeight(true);
        return table;
    }

    private static boolean numericColumn(String name) {
        return switch (name) {
            case "Phải nộp", "Đã thu", "Còn lại", "Đơn giá", "Số tiền", "Đã đóng", "Còn nợ",
                    "Đã thu theo kỳ", "Quá hạn", "Diện tích m²", "Lượt hộ", "Đã góp / nộp", "Tỷ lệ góp" -> true;
            default -> false;
        };
    }

    private void guarded(Runnable action) {
        if (busy) return;
        try { action.run(); } catch (RuntimeException ex) { fail(ex); }
    }

    // Danh mục cố định: chỉ sửa liên hệ và đổi trạng thái hoạt động.
    private Screen homes() {
        Grid<Home> grid = new Grid<>("Phòng", "Diện tích m²", "Chủ hộ", "Điện thoại", "Trạng thái");
        JTextField filter = field("", 12);
        Runnable load = () -> {
            String term = filter.getText();
            work(() -> store.homes(session, term), rows -> grid.data(rows, h -> new Object[]{h.room(), h.area(), h.owner(), h.phone(), h.active() ? "Đang hoạt động" : "Đã ngừng"}));
        };
        filter.addActionListener(e -> load.run());
        filter.setToolTipText("Nhập số phòng, tên chủ hộ hoặc số điện thoại");
        filter.getAccessibleContext().setAccessibleName("Tìm theo phòng, chủ hộ hoặc số điện thoại");
        JLabel filterLabel = text("Tìm hộ", 13, true, INK);
        filterLabel.setLabelFor(filter);
        JPanel filters = bar(filterLabel, filter, button("Tìm", load));
        JPanel actions = bar();
        if (session.has(Permission.HOUSE_MANAGE)) {
            actions.add(grid.onSelection(button("Sửa liên hệ", () -> guarded(() -> editHome(grid.chosen(), load)))));
            actions.add(grid.onSelection(button("Ngừng / tiếp tục", () -> guarded(() -> changeHome(grid.chosen(), load)))));
        }
        if (session.has(Permission.RESIDENT)) {
            actions.add(grid.onSelection(button("Nhân khẩu", () -> guarded(() -> residents(grid.chosen())))));
        }
        if (session.has(Permission.RESIDENCE_EXPORT)) actions.add(button("Xuất cư trú", () -> guarded(this::residentReport)));
        return new Screen("Hộ gia đình", "Tra cứu căn hộ theo số phòng, chủ hộ hoặc số điện thoại.",
                Glyph.HOME, section(toolbar(filters, actions), grid.scroll()), load);
    }

    private void editHome(Home home, Runnable load) {
        require(home.active(), "Tiếp tục hoạt động của hộ trước khi sửa liên hệ.");
        JTextField owner = field(home.owner(), 18);
        JTextField phone = field(home.phone(), 18);
        if (form("Sửa liên hệ căn hộ", "Phòng", new JLabel(home.room()), "Diện tích", new JLabel(home.area() + " m²"),
                "Chủ hộ", owner, "Điện thoại", phone)) {
            String contact = owner.getText(), number = phone.getText();
            work(() -> { store.saveHome(session, home, contact, number); return null; },
                    ignored -> load.run());
        }
    }

    private void changeHome(Home home, Runnable load) {
        boolean active = !home.active();
        String verb = active ? "Tiếp tục hoạt động" : "Ngừng hoạt động";
        if (JOptionPane.showConfirmDialog(frame, verb + " cho căn hộ " + home.room() + "?", verb,
                JOptionPane.YES_NO_OPTION) != JOptionPane.YES_OPTION) return;
        work(() -> { store.setHomeActive(session, home, active); return null; }, ignored -> load.run());
    }

    private void residents(Home h) {
        work(() -> store.people(session, h), rows -> {
            Grid<Person> grid = new Grid<>("Họ và tên", "Ngày sinh", "CCCD", "Quan hệ", "Trạng thái");
            grid.data(rows, p -> new Object[]{p.name(), day(p.birth()), p.citizenId(), p.relation(), switch (p.status()) {
                case "MOVED" -> "Đã chuyển đi"; case "DECEASED" -> "Đã mất"; default -> "Đang cư trú";
            }});
            JDialog dialog = new JDialog(frame, "Nhân khẩu phòng " + h.room(), false);
            Runnable reload = () -> { dialog.dispose(); residents(h); };
            showDialog(dialog, section(bar(primary("Thêm nhân khẩu", () -> guarded(() -> editPerson(h, null, reload))),
                            grid.onSelection(button("Sửa", () -> guarded(() -> editPerson(h, grid.chosen(), reload)))),
                            grid.onSelection(button("Ghi biến động", () -> guarded(() -> event(grid.chosen(), reload)))),
                            grid.onSelection(button("Lịch sử", () -> guarded(() -> history(grid.chosen()))))), grid.scroll()));
        });
    }

    private void editPerson(Home home, Person person, Runnable reload) {
        JTextField name = field(person == null ? "" : person.name(), 20);
        JTextField birth = field(person == null ? "" : day(person.birth()), 20);
        JTextField citizen = field(person == null || person.citizenId() == null ? "" : person.citizenId(), 20);
        JTextField relation = field(person == null ? "" : person.relation(), 20);
        if (form("Hồ sơ nhân khẩu", "Họ và tên", name, "Ngày sinh (dd/MM/yyyy)", birth, "CCCD (nếu có)", citizen, "Quan hệ với chủ hộ", relation)) {
            LocalDate birthday = date(birth);
            work(() -> { store.savePerson(session, home, person, name.getText(), birthday, citizen.getText(), relation.getText()); return null; },
                    ignored -> reload.run());
        }
    }

    private void event(Person person, Runnable reload) {
        JComboBox<Event> event = new JComboBox<>(Event.values());
        JTextField start = field(day(LocalDate.now()), 20), end = field("", 20), note = field("", 20);
        if (form("Ghi nhận biến động", "Loại", event, "Từ ngày", start, "Đến ngày (tạm trú/vắng)", end, "Ghi chú", note)) {
            Event kind = (Event) event.getSelectedItem();
            LocalDate from = date(start), to = end.getText().isBlank() ? null : date(end);
            work(() -> { store.recordEvent(session, person, kind, from, to, note.getText()); return null; }, ignored -> reload.run());
        }
    }

    private void history(Person person) {
        work(() -> store.history(session, person), rows -> {
            Grid<String[]> grid = new Grid<>("Loại", "Từ ngày", "Đến ngày", "Ghi chú", "Người nhập");
            grid.data(rows, r -> new Object[]{r[0],displayDate(r[1]),displayDate(r[2]),r[3],r[4]});
            dialog("Lịch sử của " + person.name(), grid.scroll());
        });
    }

    // Xem trước và xuất cùng một tập dữ liệu đã lọc; CCCD là cột tùy chọn.
    private void residentReport() {
        JComboBox<String> type = new JComboBox<>(new String[]{"Nhân khẩu hiện tại", "Tạm trú", "Tạm vắng"});
        JTextField from = field(day(LocalDate.now()), 15), to = field(day(LocalDate.now()), 15), room = field("", 15);
        JCheckBox citizenId = new JCheckBox("Gồm CCCD trong bản xem và tệp xuất");
        Runnable selectDates = () -> {
            from.setEnabled(type.getSelectedIndex() != 0);
            to.setEnabled(type.getSelectedIndex() != 0);
        };
        selectDates.run();
        type.addActionListener(e -> selectDates.run());
        if (!form("Báo cáo cư trú", "Loại báo cáo", type, "Phòng (trống để lấy tất cả)", room,
                "Từ ngày (tạm trú/vắng)", from, "Đến ngày (tạm trú/vắng)", to, "Thông tin định danh", citizenId)) return;
        Event filter = switch (type.getSelectedIndex()) { case 1 -> Event.TEMP_STAY; case 2 -> Event.TEMP_ABSENCE; default -> null; };
        LocalDate start = filter == null ? LocalDate.now() : date(from);
        LocalDate end = filter == null ? start : date(to);
        String apartment = room.getText().strip();
        boolean include = citizenId.isSelected();
        String label = (String) type.getSelectedItem();
        String[] columns = include ? new String[]{"Phòng", "Họ tên", "Ngày sinh", "Quan hệ", "Từ ngày", "Đến ngày",
                "Trạng thái", "Ghi chú", "CCCD"} : new String[]{"Phòng", "Họ tên", "Ngày sinh", "Quan hệ", "Từ ngày",
                "Đến ngày", "Trạng thái", "Ghi chú"};
        work(() -> store.residentReport(session, filter, start, end, apartment, include), rows -> {
            List<String[]> data = rows.stream().map(r -> {
                String state = switch (r[8]) {
                    case "MOVED" -> "Đã chuyển đi"; case "DECEASED" -> "Đã mất"; default -> "Đang cư trú";
                };
                String[] common = {r[0], r[1], displayDate(r[2]), r[3], displayDate(r[4]), displayDate(r[5]), state, r[7]};
                if (!include) return common;
                String[] full = Arrays.copyOf(common, common.length + 1);
                full[common.length] = r[6];
                return full;
            }).toList();
            Grid<String[]> grid = new Grid<>(columns);
            grid.data(data, r -> r);
            JButton export = primary("Xuất Excel", () -> guarded(() -> {
                Path target = destination("cu-tru-" + end + ".xlsx", ".xlsx");
                if (target == null) return;
                work(() -> {
                    String detail = "Yêu cầu xuất " + label + " | " + start + " → " + end + " | "
                            + data.size() + " dòng | CCCD: " + (include ? "có" : "không");
                    store.recordResidenceExport(session, detail);
                    Exports.workbook(target, columns, data);
                    return null;
                }, ignored -> message("Đã lưu báo cáo Excel."));
            }));
            dialog("Báo cáo cư trú · " + label, section(bar(export), grid.scroll()));
        });
    }

    // Khoản thu đi cùng các dòng phải thu. Store kiểm tra lại khóa biên lai khi ghi.
    private Screen fees() {
        Grid<Fee> grid = new Grid<>("Tên khoản thu", "Loại", "Kỳ", "Hạn nộp", "Đơn giá", "Biên lai");
        JTextField month = field(YearMonth.now().toString(), 8);
        Runnable load = () -> guarded(() -> {
            YearMonth p = period(month);
            work(() -> store.fees(session, p), rows -> grid.data(rows, f -> new Object[]{f.name(), f.kind(),
                    YearMonth.from(f.period()), day(f.due()), f.kind() == FeeKind.VOLUNTARY ? "Tự nguyện" : vnd(f.rate()) + "/m²",
                    f.hasReceipts() ? "Đã phát hành" : "Chưa phát hành"}));
        });
        month.addActionListener(e -> load.run());
        JPanel actions = bar();
        if (session.has(Permission.FEE_MANAGE)) {
            actions.add(grid.onSelection(button("Sửa", () -> guarded(() -> editFee(grid.chosen(), load)))));
            actions.add(grid.onSelection(Ui.button("Xóa", ButtonStyle.DANGER, () -> guarded(() -> deleteFee(grid.chosen(), load)))));
            actions.add(button("Nhập hàng loạt", () -> guarded(() -> importFees(load))));
            actions.add(primary("Tạo khoản thu", () -> guarded(() -> createFee(period(month), load))));
        }
        JPanel tools = toolbar(bar(text("Kỳ (yyyy-MM)", 13, true, INK), month, button("Tải khoản thu", load)), actions);
        return new Screen("Khoản thu", "Thiết lập phí dịch vụ, phí quản lý và các quỹ đóng góp theo kỳ.",
                Glyph.FEES, section(tools, grid.scroll()), load);
    }

    private void createFee(YearMonth month, Runnable load) {
        work(() -> store.feeTargets(session), homes -> {
            JComboBox<Object> applies = new JComboBox<>();
            applies.addItem("Tất cả hộ đang hoạt động");
            homes.forEach(applies::addItem);
            JComboBox<FeeKind> kind = new JComboBox<>(FeeKind.values());
            JTextField name = field("Phí dịch vụ", 22), due = field(day(month.atEndOfMonth()), 22), rate = field("5000", 22);
            applies.setEnabled(false);
            kind.addActionListener(e -> {
                FeeKind k = (FeeKind) kind.getSelectedItem();
                boolean voluntary = k == FeeKind.VOLUNTARY;
                name.setText(voluntary ? "" : k.toString());
                rate.setText(voluntary ? "" : k == FeeKind.SERVICE ? "5000" : "7000");
                rate.setEnabled(!voluntary);
                applies.setEnabled(voluntary);
                if (!voluntary) applies.setSelectedIndex(0);
            });
            if (!form("Tạo khoản thu kỳ " + month, "Loại", kind, "Tên", name, "Hạn nộp", due, "Đơn giá VNĐ/m²", rate, "Áp dụng", applies)) return;
            Long home = applies.getSelectedItem() instanceof Home h ? h.id() : null;
            FeeKind selected = (FeeKind) kind.getSelectedItem();
            LocalDate deadline = date(due);
            work(() -> store.createFee(session, name.getText(), selected, month, deadline, rate.getText(), home),
                    count -> { message("Đã tạo khoản thu cho " + count + " hộ."); load.run(); });
        });
    }

    private void editFee(Fee fee, Runnable load) {
        require(!fee.hasReceipts(), "Khoản thu đã có biên lai nên không thể sửa.");
        JTextField name = field(fee.name(), 25), deadline = field(day(fee.due()), 15), rate = field(fee.rate().toPlainString(), 15);
        rate.setEnabled(fee.kind() != FeeKind.VOLUNTARY);
        if (!form("Sửa khoản thu", "Tên", name, "Hạn nộp (dd/MM/yyyy)", deadline, "Đơn giá (VNĐ/m²)", rate)) return;
        String title = name.getText(), unit = rate.getText();
        LocalDate due = date(deadline);
        work(() -> { store.editFee(session, fee.id(), title, due, unit); return null; }, ignored -> load.run());
    }

    private void deleteFee(Fee fee, Runnable load) {
        require(!fee.hasReceipts(), "Khoản thu đã có biên lai nên không thể xóa.");
        if (JOptionPane.showConfirmDialog(frame, "Xóa khoản “" + fee.name() + "” và các khoản phải thu chưa thanh toán?",
                "Xóa khoản thu", JOptionPane.YES_NO_OPTION, JOptionPane.WARNING_MESSAGE) != JOptionPane.YES_OPTION) return;
        work(() -> { store.deleteFee(session, fee.id()); return null; }, ignored -> load.run());
    }

    private String bulkInput(String title, String sample) {
        JTextArea input = new JTextArea(8, 42);
        JButton open = button("Mở CSV UTF-8", () -> {
            JFileChooser files = new JFileChooser();
            if (files.showOpenDialog(frame) != JFileChooser.APPROVE_OPTION) return;
            try {
                Path path = files.getSelectedFile().toPath();
                require(Files.size(path) <= 2_000_000, "Tệp CSV vượt quá 2 MB.");
                input.setText(Files.readString(path, StandardCharsets.UTF_8));
            } catch (java.io.IOException | IllegalArgumentException error) {
                message("Không đọc được tệp CSV. " + error.getMessage());
            }
        });
        JPanel batchPanel = new JPanel(new BorderLayout(0, 8));
        batchPanel.add(new JLabel(sample), BorderLayout.NORTH);
        batchPanel.add(new JScrollPane(input), BorderLayout.CENTER);
        batchPanel.add(bar(open), BorderLayout.SOUTH);
        return JOptionPane.showConfirmDialog(frame, batchPanel, title, JOptionPane.OK_CANCEL_OPTION,
                JOptionPane.PLAIN_MESSAGE) == JOptionPane.OK_OPTION ? input.getText() : null;
    }

    private void importFees(Runnable load) {
        String sample = "<html>Dán từ Excel hoặc mở CSV UTF-8. Mỗi dòng áp dụng cho tất cả hộ đang hoạt động.<br>"
                + "Cột: ten,loai,ky,han,dongia. Loại: SERVICE, MANAGEMENT hoặc VOLUNTARY.<br>"
                + "Ví dụ: Quỹ khuyến học,VOLUNTARY," + YearMonth.now() + "," + day(YearMonth.now().atEndOfMonth()) + ",</html>";
        String source = bulkInput("Nhập danh mục khoản thu", sample);
        if (source == null) return;
        List<FeeInput> inputs = new ArrayList<>();
        List<List<String>> rows = Delimited.rows(source);
        int start = !rows.isEmpty() && isHeader(rows.get(0), "ten", "loai", "ky", "han", "dongia") ? 1 : 0;
        for (int i = start; i < rows.size(); i++) {
            List<String> row = rows.get(i);
            int number = inputs.size() + 1;
            require(row.size() == 5, "Khoản thu " + number + " phải có 5 cột.");
            try {
                inputs.add(new FeeInput(row.get(0), FeeKind.valueOf(row.get(1).toUpperCase(Locale.ROOT)),
                        YearMonth.parse(row.get(2)), LocalDate.parse(row.get(3), DATE), row.get(4), null));
            } catch (IllegalArgumentException | DateTimeParseException error) {
                throw new IllegalArgumentException("Kiểm tra loại, kỳ và ngày của khoản thu " + number + ".", error);
            }
        }
        work(() -> store.createFees(session, inputs), count -> {
            message("Đã tạo " + inputs.size() + " khoản thu và " + count + " dòng phải thu.");
            load.run();
        });
    }

    private static boolean isHeader(List<String> fields, String... names) {
        if (fields.size() != names.length) return false;
        for (int i = 0; i < names.length; i++) if (!fields.get(i).equalsIgnoreCase(names[i])) return false;
        return true;
    }

    // Ghi thu đơn hoặc theo lô; số dư thực tế do Store kiểm tra dưới khóa dòng.
    private Screen collection() {
        Grid<Bill> grid = new Grid<>("Phòng", "Chủ hộ", "Khoản thu", "Hạn nộp", "Phải nộp", "Đã thu", "Còn lại", "Trạng thái");
        JTextField month = field(YearMonth.now().toString(), 8), room = field("", 7);
        Runnable load = () -> guarded(() -> {
            YearMonth p = period(month);
            String r = room.getText();
            work(() -> store.bills(session, p, null, r), rows -> grid.data(rows, b -> new Object[]{b.room(), b.owner(), b.fee(),
                    day(b.due()), b.kind() == FeeKind.VOLUNTARY ? "Tự nguyện" : vnd(b.expected()), vnd(b.paid()),
                    b.kind() == FeeKind.VOLUNTARY ? "—" : vnd(b.remaining()), b.status()}));
        });
        month.addActionListener(e -> load.run());
        room.addActionListener(e -> load.run());
        JPanel tools = toolbar(bar(text("Kỳ", 13, true, INK), month, text("Phòng", 13, true, INK), room, button("Tra cứu", load)),
                bar(grid.onSelection(button("Biên lai", () -> guarded(() -> receipts(grid.chosen(), load)))),
                        button("Nhập thu hàng loạt", () -> guarded(() -> batch(period(month), load))),
                        grid.onSelection(primary("Ghi thu", () -> guarded(() -> collect(grid.chosen(), load))))));
        return new Screen("Thu phí", "Tra cứu công nợ, ghi nhận thanh toán và xem biên lai.", Glyph.PAYMENT,
                section(tools, grid.scroll()), load);
    }

    private void collect(Bill bill, Runnable load) {
        JTextField amount = field(bill.kind() == FeeKind.VOLUNTARY ? "" : bill.remaining().toPlainString(), 20);
        JComboBox<Method> method = new JComboBox<>(Method.values());
        String balance = bill.kind() == FeeKind.VOLUNTARY ? "Đóng góp tự nguyện" : vnd(bill.remaining());
        if (form("Ghi thu · " + bill.fee(), "Căn hộ", text(bill.room() + " · " + bill.owner(), 14, true, INK),
                "Còn lại", text(balance, 14, true, ACCENT), "Số tiền (VNĐ)", amount, "Hình thức", method)) {
            String entered = amount.getText();
            Method selected = (Method) method.getSelectedItem();
            work(() -> store.pay(session, bill.id(), entered, selected),
                    id -> { message("Đã lập biên lai BM-" + id + ". Chọn Biên lai để xem hoặc in."); load.run(); });
        }
    }

    private void receipts(Bill bill, Runnable load) {
        work(() -> store.receipts(session, bill.id()), rows -> {
            Grid<Receipt> grid = new Grid<>("Mã", "Phòng", "Số tiền", "Thời điểm", "Người thu", "Trạng thái");
            grid.data(rows, r -> new Object[]{"BM-"+r.id(),r.room(),vnd(r.amount()),displayDate(r.collectedAt()),
                    r.collector(),r.voided() ? "Đã hủy" : "Hợp lệ"});
            JDialog dialog = new JDialog(frame, "Biên lai · " + bill.room(), false);
            JPanel options = bar(grid.onSelection(button("Xem và in", () -> guarded(() -> {
                        long id = grid.chosen().id();
                        work(() -> store.receiptForExport(session, id), this::print);
                    }))),
                    grid.onSelection(primary("Xuất PDF", () -> guarded(() -> exportReceipt(grid.chosen())))));
            if (session.has(Permission.VOID)) options.add(grid.onSelection(Ui.button("Hủy biên lai", ButtonStyle.DANGER, () -> guarded(() -> {
                Receipt r = grid.chosen();
                require(!r.voided(), "Biên lai đã hủy.");
                JTextField reason = field("", 30);
                if (!form("Hủy biên lai BM-" + r.id(), "Lý do", reason)) return;
                work(() -> { store.voidReceipt(session, r.id(), reason.getText()); return null; }, ignored -> {
                    dialog.dispose();
                    load.run();
                });
            }))));
            showDialog(dialog, section(options, grid.scroll()));
        });
    }

    private void print(Receipt r) {
        JTextArea content = new JTextArea("""
              CHUNG CƯ BLUEMOON
              BIÊN LAI THU TIỀN BM-%d

              Phòng: %s · %s
              Khoản thu: %s · Kỳ %s
              Số tiền: %s
              Hình thức: %s
              Thời gian: %s
              Người thu: %s
              Trạng thái: %s
              """.formatted(r.id(), r.room(), r.owner(), r.fee(), YearMonth.from(r.period()), vnd(r.amount()), r.method(),
                displayDate(r.collectedAt()), r.collector(), r.voided() ? "ĐÃ HỦY" : "Hợp lệ"));
        content.setRows(13);
        content.setColumns(35);
        content.setEditable(false);
        content.setFont(new Font("Segoe UI", Font.PLAIN, 14));
        if (JOptionPane.showConfirmDialog(frame, new JScrollPane(content), "In biên lai",
                JOptionPane.OK_CANCEL_OPTION) == JOptionPane.OK_OPTION) {
            try { content.print(); }
            catch (java.awt.print.PrinterException error) { message("Không thể in. Kiểm tra máy in hoặc chọn máy in PDF."); }
        }
    }

    private void exportReceipt(Receipt r) {
        Path target = destination("bien-lai-BM-" + r.id() + ".pdf", ".pdf");
        if (target == null) return;
        work(() -> {
            Receipt current = store.receiptForExport(session, r.id());
            Exports.receipt(target, current, vnd(current.amount()), displayDate(current.collectedAt()));
            return null;
        }, ignored -> message("Đã lưu biên lai PDF."));
    }

    private void batch(YearMonth month, Runnable reload) {
        work(() -> store.fees(session, month), fees -> {
            if (fees.isEmpty()) { message("Kỳ này chưa có khoản thu."); return; }
            JComboBox<Fee> choice = new JComboBox<>(fees.toArray(Fee[]::new));
            if (!form("Nhập thu hàng loạt", "Khoản thu", choice)) return;
            Fee fee = (Fee) choice.getSelectedItem();
            work(() -> store.bills(session, month, fee.id(), ""), rows -> {
                DefaultTableModel model = new DefaultTableModel(new String[]{"Phòng", "Chủ hộ", "Đã đóng", "Còn lại", "Đóng lần này (VNĐ)"}, 0) {
                    public boolean isCellEditable(int row, int col) { return col == 4; }
                };
                for (Bill b : rows) model.addRow(new Object[]{b.room(), b.owner(), vnd(b.paid()),
                        b.kind() == FeeKind.VOLUNTARY ? "—" : vnd(b.remaining()), ""});
                JTable table = styled(model);
                JScrollPane scroll = Ui.scroll(table);
                scroll.setPreferredSize(new Dimension(600, 330));
                JComboBox<Method> method = new JComboBox<>(Method.values());
                JDialog editor = new JDialog(frame, fee.name(), false);
                JButton save = primary("Lưu các dòng đã nhập", () -> guarded(() -> {
                    if (table.isEditing() && !table.getCellEditor().stopCellEditing()) return;
                    List<Payment> entries = new ArrayList<>();
                    for (int i = 0; i < rows.size(); i++) {
                        String entered = String.valueOf(model.getValueAt(i, 4)).strip();
                        if (!entered.isEmpty()) entries.add(new Payment(rows.get(i).id(), entered));
                    }
                    Method selected = (Method) method.getSelectedItem();
                    work(() -> store.batch(session, fee.id(), entries, selected), count -> {
                        editor.dispose();
                        message("Đã ghi nhận " + count + " khoản đóng.");
                        reload.run();
                    });
                }));
                JButton paste = button("Dán / mở CSV", () -> guarded(() -> {
                    if (table.isEditing() && !table.getCellEditor().stopCellEditing()) return;
                    pastePayments(rows, model);
                }));
                showDialog(editor, section(bar(text("Hình thức", 13, true, INK), method, paste, save), scroll));
            });
        });
    }

    private void pastePayments(List<Bill> bills, DefaultTableModel model) {
        String source = bulkInput("Nhập số tiền theo phòng",
                "<html>Hai cột: phong,sotien. Ví dụ: DEMO-A0101,120000<br>Có thể dán hai cột từ Excel.</html>");
        if (source == null) return;
        var roomIndexes = new java.util.HashMap<String, Integer>();
        for (int i = 0; i < bills.size(); i++) roomIndexes.put(bills.get(i).room().toUpperCase(Locale.ROOT), i);
        var imported = new java.util.HashMap<Integer, String>();
        List<List<String>> rows = Delimited.rows(source);
        int start = !rows.isEmpty() && isHeader(rows.get(0), "phong", "sotien") ? 1 : 0;
        for (int i = start; i < rows.size(); i++) {
            List<String> row = rows.get(i);
            require(row.size() == 2, "Mỗi dòng phải có mã phòng và số tiền.");
            Integer index = roomIndexes.get(row.get(0).toUpperCase(Locale.ROOT));
            require(index != null, "Phòng " + row.get(0) + " không có trong khoản thu.");
            require(!imported.containsKey(index), "Lặp phòng " + row.get(0) + " trong lô.");
            BigDecimal amount = money(row.get(1));
            Bill bill = bills.get(index);
            require(bill.kind() == FeeKind.VOLUNTARY || amount.compareTo(bill.remaining()) <= 0,
                    "Số tiền vượt công nợ tại phòng " + bill.room() + ".");
            imported.put(index, amount.toPlainString());
        }
        require(!imported.isEmpty(), "Chưa có dữ liệu thu để nhập.");
        imported.forEach((index, amount) -> model.setValueAt(amount, index, 4));
    }

    // Các thẻ số liệu và bảng chi tiết dùng chung bộ lọc kỳ và ảnh chụp giao dịch.
    private Screen statistics() {
        var grid = new Grid<Summary>("Khoản thu", "Loại", "Lượt hộ", "Đã góp / nộp", "Tỷ lệ góp", "Đã thu theo kỳ", "Quá hạn");
        var debts = new Grid<String[]>("Phòng", "Chủ hộ", "Khoản thu", "Hạn nộp", "Còn nợ");
        JTextField month = field(YearMonth.now().toString(), 8);
        JCheckBox byYear = new JCheckBox("Cả năm");
        JLabel received = text("—", 25, true, ACCENT);
        JLabel voluntary = text("—", 25, true, INK);
        JLabel overdue = text("—", 25, true, INK);
        JPanel metrics = new JPanel(new GridLayout(1, 3, 12, 0));
        metrics.add(metric("Thực thu", "Theo ngày nhận tiền", received));
        metrics.add(metric("Đóng góp tự nguyện", "Theo kỳ của khoản thu", voluntary));
        metrics.add(metric("Công nợ quá hạn", "Phí bắt buộc còn phải thu", overdue));
        JTabbedPane pages = new JTabbedPane();
        pages.addTab("Tổng hợp", grid.scroll());
        pages.addTab("Công nợ quá hạn", debts.scroll());
        Runnable load = () -> guarded(() -> {
            YearMonth p = period(month);
            LocalDate start = byYear.isSelected() ? p.atDay(1).withDayOfYear(1) : p.atDay(1);
            LocalDate end = byYear.isSelected() ? start.plusYears(1) : start.plusMonths(1);
            work(() -> store.statistics(session, start, end),
                    result -> {
                        grid.data(result.summaries(), s -> new Object[]{s.fee(), s.kind(), s.households(), s.contributors(),
                                s.kind() == FeeKind.VOLUNTARY ? String.format(new Locale("vi","VN"), "%.1f%%", 100.0 * s.contributors() / s.households()) : "—",
                                vnd(s.collected()), vnd(s.overdue())});
                        debts.data(result.debts(), d -> new Object[]{d[0],d[1],d[2],displayDate(d[3]),vnd(new BigDecimal(d[4]))});
                        received.setText(vnd(result.received()));
                        voluntary.setText(vnd(result.summaries().stream().filter(s -> s.kind() == FeeKind.VOLUNTARY)
                                .map(Summary::collected).reduce(BigDecimal.ZERO, BigDecimal::add)));
                        overdue.setText(vnd(result.summaries().stream().map(Summary::overdue)
                                .reduce(BigDecimal.ZERO, BigDecimal::add)));
                    });
        });
        month.addActionListener(e -> load.run());
        JPanel tools = toolbar(bar(text("Kỳ (yyyy-MM)", 13, true, INK), month, byYear, primary("Xem", load)),
                bar(button("Xuất CSV", () -> { if (pages.getSelectedIndex() == 0) grid.export(frame); else debts.export(frame); })));
        return new Screen("Thống kê", "Xem thực thu, đóng góp tự nguyện và công nợ theo tháng hoặc năm.", Glyph.CHART,
                section(tools, section(metrics, pages)), load);
    }

    private static JPanel metric(String name, String detail, JLabel value) {
        JPanel tile = new JPanel(new BorderLayout(0, 5));
        tile.setBackground(WHITE);
        tile.setBorder(outline(BORDER, 12, 12, 16, 12, 16));
        tile.add(text(name, 13, true, MUTED), BorderLayout.NORTH);
        tile.add(value, BorderLayout.CENTER);
        tile.add(text(detail, 12, false, MUTED), BorderLayout.SOUTH);
        return tile;
    }

    // Quản lý tài khoản và gán vai trò. Store luôn kiểm tra quyền trực tiếp trên MySQL.
    private Screen accounts() {
        Grid<Account> grid = new Grid<>("Tên đăng nhập", "Họ tên", "Điện thoại", "Vai trò", "Trạng thái");
        Runnable load = () -> work(() -> store.accounts(session), rows -> grid.data(rows, a -> new Object[]{a.username(),a.name(),a.phone(),
                a.roleLabel(), switch (a.status()) {
                    case PENDING -> "Chờ duyệt"; case ACTIVE -> "Hoạt động"; case LOCKED -> "Đã khóa";
                }}));
        JButton approval = button("Duyệt / đổi quyền", () -> guarded(() -> editAccount(grid.chosen(), load)));
        JButton remove = Ui.button("Xóa tài khoản", ButtonStyle.DANGER, () -> guarded(() -> {
            Account target = grid.chosen();
            require(target.id() != session.id(), "Không thể xóa tài khoản đang đăng nhập.");
            String warning = "Xóa tài khoản " + target.username() + "? Tài khoản mất quyền đăng nhập. Lịch sử vẫn được lưu.";
            if (JOptionPane.showConfirmDialog(frame, warning, "Xóa tài khoản",
                    JOptionPane.YES_NO_OPTION, JOptionPane.WARNING_MESSAGE) != JOptionPane.YES_OPTION) return;
            work(() -> { store.deleteAccount(session, target.id()); return null; }, ignored -> load.run());
        }));
        JPanel actions = bar(grid.onSelection(approval), grid.onSelection(remove));
        if (session.admin()) actions.add(button("Thêm vai trò", () -> guarded(this::createRole)));
        actions.add(primary("Tạo tài khoản", () -> guarded(() -> createAccount(load))));
        JPanel tools = toolbar(bar(button("Tải tài khoản", load)), actions);
        return new Screen("Tài khoản", "Duyệt đăng ký, phân quyền, khóa hoặc xóa tài khoản.", Glyph.PEOPLE,
                section(tools, grid.scroll()), load);
    }

    private void editAccount(Account a, Runnable load) {
        require(a.id() != session.id(), "Dùng mục hồ sơ để thay đổi thông tin của chính bạn.");
        work(() -> store.roles(session), roles -> {
            JComboBox<RoleChoice> role = new JComboBox<>(roles.toArray(RoleChoice[]::new));
            roles.stream().filter(r -> r.base() == a.role() && java.util.Objects.equals(r.customId(), a.customRoleId()))
                    .findFirst().ifPresent(role::setSelectedItem);
            JComboBox<String> state = new JComboBox<>(new String[]{"Chờ duyệt", "Hoạt động", "Đã khóa"});
            state.setSelectedIndex(a.status().ordinal());
            if (form("Tài khoản " + a.username(), "Vai trò", role, "Trạng thái", state)) {
                RoleChoice selected = (RoleChoice) role.getSelectedItem();
                Status selectedState = Status.values()[state.getSelectedIndex()];
                work(() -> { store.setAccount(session, a.id(), selected, selectedState); return null; }, ignored -> load.run());
            }
        });
    }

    private void createAccount(Runnable load) {
        work(() -> store.roles(session), choices -> {
            JTextField name = field("", 22), user = field("", 22), phone = field("", 22);
            JPasswordField password = passwordField(22);
            JComboBox<RoleChoice> roles = new JComboBox<>(choices.toArray(RoleChoice[]::new));
            choices.stream().filter(r -> r.base() == Role.CASHIER && r.customId() == null)
                    .findFirst().ifPresent(roles::setSelectedItem);
            if (!form("Tạo tài khoản hoạt động", "Họ tên", name, "Điện thoại", phone, "Tên đăng nhập", user,
                    "Mật khẩu", password, "Vai trò", roles)) return;
            RoleChoice role = (RoleChoice) roles.getSelectedItem();
            String username = user.getText(), fullName = name.getText(), telephone = phone.getText();
            char[] secret = password.getPassword();
            password.setText("");
            work(() -> {
                try { store.createAccount(session, username, fullName, telephone, role, secret); return null; }
                finally { Arrays.fill(secret, '\0'); }
            }, ignored -> load.run());
        });
    }

    private void createRole() {
        JTextField name = field("", 24);
        var choices = new java.util.EnumMap<Permission, JCheckBox>(Permission.class);
        JPanel checks = new JPanel(new GridLayout(0, 1, 0, 2));
        for (Permission p : Permission.values()) {
            if (p == Permission.ACCOUNTS) continue;
            JCheckBox check = new JCheckBox(p.toString());
            choices.put(p, check);
            checks.add(check);
        }
        if (!form("Thêm vai trò", "Tên vai trò", name, "Quyền truy cập", checks)) return;
        var permissions = java.util.EnumSet.noneOf(Permission.class);
        choices.forEach((permission, check) -> { if (check.isSelected()) permissions.add(permission); });
        String title = name.getText();
        work(() -> { store.createRole(session, title, permissions); return null; },
                ignored -> message("Đã tạo vai trò. Dùng Duyệt / đổi quyền để gán cho tài khoản."));
    }

    private record AuditResults(List<String> operations, List<String[]> records) {}

    // Nhật ký lọc ở MySQL; nút xuất sử dụng chính kết quả đang hiển thị.
    private Screen audit() {
        Grid<String[]> grid = new Grid<>("Thời điểm", "Người thực hiện", "Thao tác", "Đối tượng", "Chi tiết");
        JTextField start = field("", 9), end = field("", 9);
        JComboBox<String> actions = new JComboBox<>(new String[]{"Tất cả thao tác"});
        actions.setPrototypeDisplayValue("ACCOUNT_STATUS");
        Runnable load = () -> guarded(() -> {
            LocalDate first = start.getText().isBlank() ? null : date(start);
            LocalDate last = end.getText().isBlank() ? null : date(end);
            String operation = actions.getSelectedIndex() > 0 ? (String) actions.getSelectedItem() : "";
            work(() -> new AuditResults(store.logActions(session), store.logs(session, first, last, operation)), fetched -> {
                actions.removeAllItems();
                actions.addItem("Tất cả thao tác");
                for (String code : fetched.operations()) actions.addItem(code);
                if (!operation.isEmpty() && fetched.operations().contains(operation)) actions.setSelectedItem(operation);
                grid.data(fetched.records(), r -> new Object[]{displayDate(r[0]),r[1],r[2],r[3],r[4]});
            });
        });
        start.setToolTipText("dd/MM/yyyy hoặc để trống");
        end.setToolTipText("dd/MM/yyyy hoặc để trống");
        start.addActionListener(e -> load.run());
        end.addActionListener(e -> load.run());
        JPanel filters = bar(text("Từ ngày", 13, true, INK), start, text("Đến ngày", 13, true, INK), end,
                actions, primary("Tìm", load));
        return new Screen("Nhật ký", "Lọc theo ngày và thao tác. Hiển thị tối đa 500 bản ghi mới nhất.", Glyph.LOG,
                section(toolbar(filters, bar(button("Xuất CSV", () -> grid.export(frame)))),
                        grid.scroll()), load);
    }

    private void dialog(String title, Component content) {
        showDialog(new JDialog(frame, title, false), content);
    }

    private void showDialog(JDialog dialog, Component content) {
        JPanel panel = new JPanel(new BorderLayout(0, 12));
        panel.setBorder(space(14, 18, 18, 18));
        panel.add(text(dialog.getTitle(), 21, true, INK), BorderLayout.NORTH);
        panel.add(content, BorderLayout.CENTER);
        dialog.setContentPane(panel);
        dialog.setMinimumSize(new Dimension(650, 390));
        dialog.setSize(850, 510);
        dialog.setLocationRelativeTo(frame);
        dialog.setDefaultCloseOperation(WindowConstants.DISPOSE_ON_CLOSE);
        dialog.setVisible(true);
    }
}
