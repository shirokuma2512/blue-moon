-- BlueMoon | Cấu trúc MySQL đầy đủ.
-- Dùng tệp này để tạo database mới hoặc bổ sung cấu trúc cho BlueMoon đang dùng.
-- Sao lưu database đang sử dụng trước khi chạy. Dữ liệu nghiệp vụ được giữ lại.
-- Nếu dùng schema khác, sửa tên trong hai dòng CREATE DATABASE và USE.
CREATE DATABASE IF NOT EXISTS bluemoon CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE bluemoon;
SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS app_user (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    username VARCHAR(32) NOT NULL UNIQUE,
    full_name VARCHAR(100) NOT NULL,
    phone VARCHAR(15) NOT NULL,
    password_hash VARCHAR(180) NOT NULL,
    role ENUM('ADMIN','CASHIER') NOT NULL DEFAULT 'CASHIER',
    status ENUM('PENDING','ACTIVE','LOCKED') NOT NULL DEFAULT 'PENDING'
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS household (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    room VARCHAR(24) NOT NULL UNIQUE,
    area DECIMAL(9,2) NOT NULL CHECK (area > 0),
    owner VARCHAR(100) NOT NULL,
    phone VARCHAR(15) NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    INDEX ix_household_owner (owner),
    INDEX ix_household_phone (phone)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS resident (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    household_id BIGINT NOT NULL,
    full_name VARCHAR(100) NOT NULL,
    birth DATE NOT NULL,
    citizen_id CHAR(12) UNIQUE,
    relation VARCHAR(40) NOT NULL,
    status ENUM('LIVING','MOVED','DECEASED') NOT NULL DEFAULT 'LIVING',
    current_head BIGINT GENERATED ALWAYS AS
      (CASE WHEN relation = 'Chủ hộ' AND status = 'LIVING' THEN household_id ELSE NULL END) STORED UNIQUE,
    FOREIGN KEY (household_id) REFERENCES household(id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS resident_event (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    resident_id BIGINT NOT NULL,
    kind ENUM('BIRTH','ARRIVAL','DEPARTURE','DEATH','TEMP_STAY','TEMP_ABSENCE') NOT NULL,
    start_on DATE NOT NULL,
    end_on DATE,
    note VARCHAR(300) NOT NULL,
    actor_id BIGINT NOT NULL,
    FOREIGN KEY (resident_id) REFERENCES resident(id),
    FOREIGN KEY (actor_id) REFERENCES app_user(id),
    CHECK (end_on IS NULL OR end_on >= start_on)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS fee (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(120) NOT NULL,
    kind ENUM('SERVICE','MANAGEMENT','VOLUNTARY') NOT NULL,
    period_start DATE NOT NULL,
    due_on DATE NOT NULL,
    rate DECIMAL(12,2) NOT NULL,
    mandatory_kind VARCHAR(12) GENERATED ALWAYS AS
      (CASE WHEN kind IN ('SERVICE','MANAGEMENT') THEN kind ELSE NULL END) STORED,
    UNIQUE (period_start, name),
    UNIQUE (period_start, mandatory_kind)

) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS assessment (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    fee_id BIGINT NOT NULL,
    household_id BIGINT NOT NULL,
    area_at_issue DECIMAL(9,2) NOT NULL,
    expected DECIMAL(16,0) NOT NULL CHECK (expected >= 0),
    UNIQUE (fee_id, household_id),
    FOREIGN KEY (fee_id) REFERENCES fee(id),
    FOREIGN KEY (household_id) REFERENCES household(id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS receipt (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    assessment_id BIGINT NOT NULL,
    amount DECIMAL(16,0) NOT NULL CHECK (amount > 0),
    method ENUM('CASH','TRANSFER') NOT NULL,
    collected_on DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    actor_id BIGINT NOT NULL,
    room_at_issue VARCHAR(24) NOT NULL,
    owner_at_issue VARCHAR(100) NOT NULL,
    collector_at_issue VARCHAR(100) NOT NULL,
    voided_at DATETIME,
    voided_by BIGINT,
    void_reason VARCHAR(300),
    INDEX ix_receipt_date (collected_on),
    FOREIGN KEY (assessment_id) REFERENCES assessment(id),
    FOREIGN KEY (actor_id) REFERENCES app_user(id),
    FOREIGN KEY (voided_by) REFERENCES app_user(id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS audit_log (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    actor_id BIGINT,
    action VARCHAR(50) NOT NULL,
    target VARCHAR(120) NOT NULL,
    detail VARCHAR(500) NOT NULL,
    created_on DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (actor_id) REFERENCES app_user(id)
) ENGINE=InnoDB;

-- Vai trò tùy chỉnh và lịch sử xóa tài khoản.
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
    'DO 0', 'CREATE INDEX bm_audit_time ON audit_log(created_on, action)');
PREPARE bm_index_stmt FROM @bm_index;
EXECUTE bm_index_stmt;
DEALLOCATE PREPARE bm_index_stmt;

SET @bm_index = IF(EXISTS (SELECT 1 FROM information_schema.statistics
    WHERE table_schema=DATABASE() AND table_name='resident_event' AND index_name='bm_residence_window'),
    'DO 0', 'CREATE INDEX bm_residence_window ON resident_event(kind, start_on, end_on)');
PREPARE bm_index_stmt FROM @bm_index;
EXECUTE bm_index_stmt;
DEALLOCATE PREPARE bm_index_stmt;
