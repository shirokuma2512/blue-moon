package bluemoon;

import java.awt.BasicStroke;
import java.awt.Color;
import java.awt.Component;
import java.awt.Cursor;
import java.awt.Font;
import java.awt.GradientPaint;
import java.awt.Graphics;
import java.awt.Graphics2D;
import java.awt.Insets;
import java.awt.RenderingHints;
import javax.swing.AbstractButton;
import javax.swing.BorderFactory;
import javax.swing.Icon;
import javax.swing.JButton;
import javax.swing.JLabel;
import javax.swing.JPanel;
import javax.swing.JScrollPane;
import javax.swing.JTable;
import javax.swing.JTextField;
import javax.swing.JToggleButton;
import javax.swing.SwingConstants;
import javax.swing.UIManager;
import javax.swing.border.AbstractBorder;
import javax.swing.border.Border;

final class Ui {
    static final Color CANVAS = new Color(0xF3F6F9);
    static final Color WHITE = Color.WHITE;
    static final Color INK = new Color(0x162B3C);
    static final Color MUTED = new Color(0x506578);
    static final Color BORDER = new Color(0xD8E2E9);
    static final Color NAVY = new Color(0x142838);
    static final Color NAV_LIGHT = new Color(0xB7CBD5);
    static final Color ACCENT = new Color(0x08706B);
    static final Color ACCENT_LIGHT = new Color(0xE2F4F1);
    static final Color MINT = new Color(0xACEEE2);
    static final Color ERROR = new Color(0x9D332E);
    static final Color ERROR_LIGHT = new Color(0xFCECE9);

    private Ui() {}

    static void install() {
        for (String key : new String[]{"Label", "Button", "ToggleButton", "TextField", "PasswordField", "ComboBox",
                "CheckBox", "Table", "TableHeader", "TabbedPane", "OptionPane", "TextArea"}) {
            UIManager.put(key + ".font", font(14, false));
        }
        UIManager.put("Label.foreground", INK);
        UIManager.put("Panel.background", CANVAS);
        UIManager.put("OptionPane.background", CANVAS);
        UIManager.put("OptionPane.messageForeground", INK);
        UIManager.put("TextField.selectionBackground", new Color(0xC7EDE6));
        UIManager.put("PasswordField.selectionBackground", new Color(0xC7EDE6));
        UIManager.put("TabbedPane.selected", WHITE);
        UIManager.put("TabbedPane.contentAreaColor", BORDER);
        UIManager.put("TabbedPane.focus", ACCENT);
        UIManager.put("ScrollBar.width", 12);
        UIManager.put("OptionPane.okButtonText", "Đồng ý");
        UIManager.put("OptionPane.cancelButtonText", "Hủy");
        UIManager.put("OptionPane.yesButtonText", "Đồng ý");
        UIManager.put("OptionPane.noButtonText", "Không");
    }

    static Font font(int size, boolean bold) { return new Font("Segoe UI", bold ? Font.BOLD : Font.PLAIN, size); }

    static JLabel text(String value, int size, boolean bold, Color color) {
        JLabel label = new JLabel(value);
        label.setFont(font(size, bold));
        label.setForeground(color);
        return label;
    }

    static Border space(int top, int left, int bottom, int right) {
        return BorderFactory.createEmptyBorder(top, left, bottom, right);
    }

    static Border outline(Color color, int radius, int top, int left, int bottom, int right) {
        return new AbstractBorder() {
            @Override
            public Insets getBorderInsets(Component c, Insets insets) {
                insets.set(top, left, bottom, right);
                return insets;
            }

            @Override
            public void paintBorder(Component component, Graphics graphics, int x, int y, int width, int height) {
                Graphics2D g = smooth(graphics);
                g.setColor(color);
                g.drawRoundRect(x, y, width - 1, height - 1, radius, radius);
                g.dispose();
            }
        };
    }

    static void input(JTextField field) {
        field.setFont(font(14, false));
        field.setForeground(INK);
        field.setBackground(WHITE);
        field.setCaretColor(INK);
        field.setBorder(new AbstractBorder() {
            @Override
            public Insets getBorderInsets(Component c, Insets insets) {
                insets.set(9, 11, 9, 11);
                return insets;
            }

            @Override
            public void paintBorder(Component c, Graphics graphics, int x, int y, int width, int height) {
                Graphics2D g = smooth(graphics);
                g.setColor(c.isFocusOwner() ? ACCENT : BORDER);
                g.setStroke(new BasicStroke(c.isFocusOwner() ? 2f : 1f));
                g.drawRoundRect(x + 1, y + 1, width - 3, height - 3, 9, 9);
                g.dispose();
            }
        });
    }

    enum ButtonStyle { PRIMARY, SECONDARY, DANGER, NAVIGATION }

    static JButton button(String label, ButtonStyle style, Runnable action) {
        JButton button = new JButton(label) {
            @Override
            protected void paintComponent(Graphics graphics) {
                paintButton(this, graphics, style);
                super.paintComponent(graphics);
            }
        };
        styleButton(button, style);
        button.addActionListener(e -> action.run());
        return button;
    }

    static JToggleButton navigation(String label, Glyph glyph, Runnable action) {
        JToggleButton button = new JToggleButton(label, icon(glyph, MINT, 17)) {
            @Override
            protected void paintComponent(Graphics graphics) {
                paintButton(this, graphics, ButtonStyle.NAVIGATION);
                super.paintComponent(graphics);
            }
        };
        styleButton(button, ButtonStyle.NAVIGATION);
        button.setHorizontalAlignment(SwingConstants.LEADING);
        button.setIconTextGap(13);
        button.addActionListener(e -> action.run());
        return button;
    }

    private static void styleButton(AbstractButton button, ButtonStyle style) {
        button.setFont(font(13, true));
        button.setOpaque(false);
        button.setContentAreaFilled(false);
        button.setBorderPainted(false);
        button.setFocusPainted(false);
        button.setRolloverEnabled(true);
        button.setCursor(Cursor.getPredefinedCursor(Cursor.HAND_CURSOR));
        button.setBorder(space(10, 14, 10, 14));
        button.setForeground(switch (style) {
            case PRIMARY, NAVIGATION -> WHITE;
            case SECONDARY -> INK;
            case DANGER -> ERROR;
        });
    }

    private static void paintButton(AbstractButton button, Graphics graphics, ButtonStyle style) {
        Graphics2D g = smooth(graphics);
        var model = button.getModel();
        boolean over = model.isPressed() || model.isRollover();
        Color fill = switch (style) {
            case PRIMARY -> over ? new Color(0x075954) : ACCENT;
            case SECONDARY -> over ? CANVAS : WHITE;
            case DANGER -> over ? new Color(0xFADDD9) : ERROR_LIGHT;
            case NAVIGATION -> model.isSelected() ? new Color(0x20504F)
                    : over ? new Color(0x203D4B) : NAVY;
        };
        if (!button.isEnabled()) fill = CANVAS;
        int width = button.getWidth(), height = button.getHeight();
        g.setColor(fill);
        g.fillRoundRect(0, 0, width, height, 12, 12);
        if (style == ButtonStyle.SECONDARY || button.isFocusOwner()) {
            g.setColor(button.isFocusOwner() ? (style == ButtonStyle.NAVIGATION ? MINT : ACCENT) : BORDER);
            g.setStroke(new BasicStroke(button.isFocusOwner() ? 2f : 1f));
            g.drawRoundRect(1, 1, width - 3, height - 3, 11, 11);
        }
        g.dispose();
    }

    static JScrollPane scroll(JTable table) {
        JScrollPane scroll = new JScrollPane(table);
        scroll.setColumnHeaderView(table.getTableHeader());
        scroll.getViewport().setBackground(WHITE);
        scroll.setBorder(BorderFactory.createEmptyBorder());
        scroll.setVerticalScrollBarPolicy(JScrollPane.VERTICAL_SCROLLBAR_AS_NEEDED);
        return scroll;
    }

    static JPanel brandPanel() {
        return new JPanel() {
            @Override
            protected void paintComponent(Graphics graphics) {
                Graphics2D g = smooth(graphics);
                g.setPaint(new GradientPaint(0, 0, NAVY, getWidth(), getHeight(), new Color(0x14504D)));
                g.fillRect(0, 0, getWidth(), getHeight());
                int x = getWidth() - 52, y = getHeight() - 24;
                g.setColor(new Color(0x3C7973));
                g.setStroke(new BasicStroke(1f));
                for (int radius : new int[]{56, 96, 136, 176, 216, 256}) {
                    g.drawOval(x - radius, y - radius, 2 * radius, 2 * radius);
                }
                g.setColor(new Color(0x76C6B8));
                g.fillOval(x - 4, y - 4, 8, 8);
                g.dispose();
            }
        };
    }

    enum Glyph { MOON, HOME, FEES, PAYMENT, CHART, PEOPLE, LOG }

    static Icon icon(Glyph glyph, Color color, int size) {
        return new Icon() {
            @Override public int getIconWidth() { return size; }
            @Override public int getIconHeight() { return size; }

            @Override
            public void paintIcon(Component component, Graphics graphics, int x, int y) {
                Graphics2D g = smooth(graphics);
                g.translate(x, y);
                g.scale(size / 24.0, size / 24.0);
                g.setStroke(new BasicStroke(1.65f, BasicStroke.CAP_ROUND, BasicStroke.JOIN_ROUND));
                g.setColor(color);
                switch (glyph) {
                    case MOON -> {
                        var crescent = new java.awt.geom.Area(new java.awt.geom.Ellipse2D.Double(3, 3, 18, 18));
                        crescent.subtract(new java.awt.geom.Area(new java.awt.geom.Ellipse2D.Double(9, -1, 16, 16)));
                        g.fill(crescent);
                        g.fillOval(18, 4, 3, 3);
                    }
                    case HOME -> {
                        g.drawPolyline(new int[]{2, 12, 22}, new int[]{11, 3, 11}, 3);
                        g.drawPolyline(new int[]{5, 5, 10, 10, 14, 14, 19, 19},
                                new int[]{10, 21, 21, 15, 15, 21, 21, 10}, 8);
                    }
                    case FEES -> {
                        g.drawRoundRect(5, 3, 14, 18, 3, 3);
                        for (int row : new int[]{8, 12, 16}) g.drawLine(8, row, 16, row);
                    }
                    case LOG -> {
                        for (int row : new int[]{7, 12, 17}) {
                            g.fillOval(4, row - 1, 2, 2);
                            g.drawLine(10, row, 20, row);
                        }
                    }
                    case PAYMENT -> {
                        g.drawRoundRect(3, 6, 18, 13, 3, 3);
                        g.drawLine(3, 10, 21, 10);
                        g.drawLine(7, 15, 11, 15);
                    }
                    case CHART -> {
                        g.drawPolyline(new int[]{4, 4, 21}, new int[]{3, 20, 20}, 3);
                        g.drawLine(8, 16, 8, 12);
                        g.drawLine(13, 16, 13, 9);
                        g.drawLine(18, 16, 18, 5);
                    }
                    case PEOPLE -> {
                        g.drawOval(8, 3, 8, 8);
                        g.drawArc(4, 13, 16, 13, 0, 180);
                    }
                }
                g.dispose();
            }
        };
    }

    private static Graphics2D smooth(Graphics graphics) {
        Graphics2D g = (Graphics2D) graphics.create();
        g.setRenderingHint(RenderingHints.KEY_ANTIALIASING, RenderingHints.VALUE_ANTIALIAS_ON);
        return g;
    }
}

