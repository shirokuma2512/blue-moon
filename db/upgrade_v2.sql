-- Chạy với MySQL CLI/Workbench sau khi chọn đúng schema BlueMoon.
-- Bảng và dữ liệu hiện hữu được giữ lại. Tài khoản cũ tiếp tục dùng vai trò sẵn có.
CREATE TABLE IF NOT EXISTS access_role (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(80) NOT NULL UNIQUE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS access_grant (
    role_id BIGINT NOT NULL,
    permission VARCHAR(30) NOT NULL,
    PRIMARY KEY (role_id, permission),
    FOREIGN KEY (role_id) REFERENCES access_role(id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS account_custom_role (
    user_id BIGINT PRIMARY KEY,
    role_id BIGINT NOT NULL,
    FOREIGN KEY (user_id) REFERENCES app_user(id),
    FOREIGN KEY (role_id) REFERENCES access_role(id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS account_retirement (
    user_id BIGINT PRIMARY KEY,
    removed_by BIGINT NOT NULL,
    removed_on DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (user_id) REFERENCES app_user(id),
    FOREIGN KEY (removed_by) REFERENCES app_user(id)
) ENGINE=InnoDB;

-- Mã phòng và diện tích thuộc danh mục căn hộ cố định. DBA nạp danh mục ban đầu.
DROP TRIGGER IF EXISTS bm_fixed_home_update;
DROP TRIGGER IF EXISTS bm_fixed_home_delete;
DROP TRIGGER IF EXISTS bm_paid_fee_update;
DELIMITER $$
CREATE TRIGGER bm_fixed_home_update BEFORE UPDATE ON household FOR EACH ROW
BEGIN
    IF CAST(NEW.room AS BINARY) <> CAST(OLD.room AS BINARY) OR NEW.area <> OLD.area THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Không thể đổi mã phòng hoặc diện tích căn hộ cố định.';
    END IF;
END$$

CREATE TRIGGER bm_fixed_home_delete BEFORE DELETE ON household FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Căn hộ thuộc danh mục cố định; hãy ngừng hoạt động.';
END$$

-- Mọi biên lai từng phát hành, kể cả đã hủy, đều được coi là lịch sử thu phí.
CREATE TRIGGER bm_paid_fee_update BEFORE UPDATE ON fee FOR EACH ROW
BEGIN
    IF EXISTS (SELECT 1 FROM assessment a JOIN receipt r ON r.assessment_id=a.id WHERE a.fee_id=OLD.id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Khoản thu đã có lịch sử thanh toán.';
    END IF;
END$$
DELIMITER ;

-- Chỉ mục theo từng schema, an toàn khi chạy lại migration.
SET @bm_index = IF(EXISTS (SELECT 1 FROM information_schema.statistics
    WHERE table_schema=DATABASE() AND table_name='audit_log' AND index_name='bm_audit_time'),
    'SELECT 1', 'CREATE INDEX bm_audit_time ON audit_log(created_on, action)');
PREPARE bm_index_stmt FROM @bm_index;
EXECUTE bm_index_stmt;
DEALLOCATE PREPARE bm_index_stmt;

SET @bm_index = IF(EXISTS (SELECT 1 FROM information_schema.statistics
    WHERE table_schema=DATABASE() AND table_name='resident_event' AND index_name='bm_residence_window'),
    'SELECT 1', 'CREATE INDEX bm_residence_window ON resident_event(kind, start_on, end_on)');
PREPARE bm_index_stmt FROM @bm_index;
EXECUTE bm_index_stmt;
DEALLOCATE PREPARE bm_index_stmt;
