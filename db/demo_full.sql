-- BlueMoon | Dữ liệu giả lập mở rộng cho 12 kỳ thu.
-- Nhập bằng mysql client trong một phiên riêng. Chạy sau khi đã nạp db/bluemoon.sql.
-- Tìm mẫu theo tiền tố DEMO-. Tài khoản demo.* chỉ để minh họa, không có mật khẩu cấp sẵn.
USE bluemoon;
SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

SET @bm_lock = GET_LOCK('bluemoon.demo.full.v1', 10);
START TRANSACTION;

-- Tạo mốc thời gian một lần để chạy lại tệp không sinh thêm kỳ, giao dịch hay nhật ký.
INSERT INTO audit_log(actor_id, action, target, detail)
SELECT NULL, 'DEMO_IMPORT', 'BlueMoon DEMO v1', 'Dữ liệu giả lập mở rộng'
WHERE @bm_lock = 1
  AND NOT EXISTS (
      SELECT 1 FROM audit_log WHERE action = 'DEMO_IMPORT' AND target = 'BlueMoon DEMO v1'
  );

SELECT MIN(created_on) INTO @bm_anchor
FROM audit_log
WHERE action = 'DEMO_IMPORT' AND target = 'BlueMoon DEMO v1';

SET @bm_day = DATE(@bm_anchor);
SET @bm_month = CAST(DATE_FORMAT(@bm_day, '%Y-%m-01') AS DATE);

INSERT INTO app_user(username, full_name, phone, password_hash, role, status)
WITH demo_users AS (
    SELECT 'demo.ledger' AS username, 'BlueMoon · Nhật ký mẫu' AS full_name, '0007009001' AS phone, 'LOCKED' AS status
    UNION ALL SELECT 'demo.cashier01', 'Nguyễn Lan Hương', '0007009002', 'ACTIVE'
    UNION ALL SELECT 'demo.cashier02', 'Trần Minh Đức', '0007009003', 'ACTIVE'
    UNION ALL SELECT 'demo.pending', 'Phạm Thảo Nguyên', '0007009004', 'PENDING'
    UNION ALL SELECT 'demo.locked', 'Vũ Hoàng Nam', '0007009005', 'LOCKED'
)
SELECT d.username, d.full_name, d.phone,
       CONCAT('600000$', TO_BASE64(RANDOM_BYTES(16)), '$', TO_BASE64(RANDOM_BYTES(32))),
       'CASHIER', d.status
FROM demo_users d
WHERE @bm_lock = 1
  AND NOT EXISTS (SELECT 1 FROM app_user u WHERE u.username = d.username);

SELECT id INTO @bm_actor FROM app_user WHERE username = 'demo.ledger' AND phone = '0007009001';
SELECT id INTO @bm_cash1 FROM app_user WHERE username = 'demo.cashier01' AND phone = '0007009002';
SELECT id INTO @bm_cash2 FROM app_user WHERE username = 'demo.cashier02' AND phone = '0007009003';

INSERT INTO household(room, area, owner, phone, active)
WITH RECURSIVE sequence AS (
    SELECT 0 AS n
    UNION ALL SELECT n + 1 FROM sequence WHERE n < 119
), sample_homes AS (
    SELECT n, CONCAT('DEMO-', CHAR(65 + n DIV 40), LPAD(1 + (n DIV 10) % 4, 2, '0'), LPAD(1 + n % 10, 2, '0')) AS room,
           CONCAT(ELT(1 + n % 12, 'Nguyễn', 'Trần', 'Lê', 'Phạm', 'Hoàng', 'Vũ',
                       'Đặng', 'Bùi', 'Đỗ', 'Ngô', 'Dương', 'Võ'), ' ',
                  ELT(1 + n DIV 12, 'Minh An', 'Thu Hà', 'Tuấn Kiệt', 'Khánh Linh', 'Hoài Nam',
                       'Phương Thảo', 'Hải Đăng', 'Ngọc Anh', 'Quang Huy', 'Bảo Châu')) AS owner,
           CONCAT('0007', LPAD(n + 1, 6, '0')) AS phone
    FROM sequence
)
SELECT d.room, 46 + (d.n * 17) % 79 + ((d.n * 13) % 100) / 100, d.owner, d.phone, (d.n + 1) % 15 <> 0
FROM sample_homes d
WHERE @bm_lock = 1
  AND NOT EXISTS (SELECT 1 FROM household h WHERE h.room = d.room);

INSERT INTO resident(household_id, full_name, birth, citizen_id, relation, status)
WITH slots AS (
    SELECT 0 AS n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
), people AS (
    SELECT h.id AS household_id, h.owner, CAST(RIGHT(h.phone, 6) AS UNSIGNED) AS serial, s.n AS slot
    FROM household h
    JOIN slots s ON s.n < 3 + (CAST(RIGHT(h.phone, 6) AS UNSIGNED) - 1) % 3
    WHERE h.room REGEXP '^DEMO-[ABC]0[1-4](0[1-9]|10)$' AND h.phone REGEXP '^0007000[01][0-9]{2}$'
), identified AS (
    SELECT p.*, CONCAT('0007', LPAD(serial * 10 + slot, 8, '0')) AS citizen
    FROM people p
)
SELECT p.household_id,
       CASE p.slot
           WHEN 0 THEN p.owner
           WHEN 1 THEN CONCAT(ELT(1 + p.serial % 5, 'Trần', 'Hoàng', 'Lê', 'Nguyễn', 'Phạm'), ' ',
                              ELT(1 + p.serial % 6, 'Mỹ Hạnh', 'Đức Long', 'Thùy Dung', 'Việt Anh', 'Khánh Vy', 'Hữu Thành'))
           WHEN 2 THEN CONCAT(SUBSTRING_INDEX(p.owner, ' ', 1), ' ',
                              ELT(1 + p.serial % 5, 'Gia Bảo', 'Minh Châu', 'Khánh An', 'Hoàng Minh', 'Lan Chi'))
           WHEN 3 THEN CONCAT(SUBSTRING_INDEX(p.owner, ' ', 1), ' ',
                              ELT(1 + p.serial % 4, 'An Nhiên', 'Bảo Nam', 'Hải Yến', 'Tuệ An'))
           ELSE CONCAT(SUBSTRING_INDEX(p.owner, ' ', 1), ' ',
                       ELT(1 + p.serial % 4, 'Thị Hoa', 'Văn Bình', 'Thị Mai', 'Văn Lâm'))
       END,
       CASE
           WHEN p.slot = 3 AND p.serial % 7 = 0 THEN DATE_SUB(@bm_day, INTERVAL (p.serial % 28) DAY)
           ELSE DATE_SUB(DATE_SUB(@bm_day, INTERVAL (
               CASE p.slot
                   WHEN 0 THEN 34 + p.serial % 23
                   WHEN 1 THEN 32 + p.serial % 23
                   WHEN 2 THEN 8 + p.serial % 14
                   WHEN 3 THEN 2 + p.serial % 10
                   ELSE 63 + p.serial % 17
               END) YEAR), INTERVAL ((p.serial * 13 + p.slot * 37) % 365) DAY)
       END,
       p.citizen, ELT(p.slot + 1, 'Chủ hộ', 'Vợ/chồng', 'Con', 'Con', 'Cha/mẹ'),
       CASE
           WHEN p.slot = 1 AND p.serial % 9 = 0 THEN 'MOVED'
           WHEN p.slot = 4 AND p.serial % 11 = 0 THEN 'DECEASED'
           ELSE 'LIVING'
       END
FROM identified p
WHERE @bm_lock = 1
  AND NOT EXISTS (SELECT 1 FROM resident r WHERE r.citizen_id = p.citizen)
  AND (p.slot <> 0 OR NOT EXISTS (
      SELECT 1 FROM resident r WHERE r.current_head = p.household_id
  ));

INSERT INTO resident_event(resident_id, kind, start_on, end_on, note, actor_id)
WITH demo_people AS (
    SELECT r.id, r.birth, r.status, h.active,
           CAST(RIGHT(h.phone, 6) AS UNSIGNED) AS serial, CAST(RIGHT(r.citizen_id, 1) AS UNSIGNED) AS slot
    FROM resident r
    JOIN household h ON h.id = r.household_id
    WHERE h.room REGEXP '^DEMO-[ABC]0[1-4](0[1-9]|10)$'
      AND h.phone REGEXP '^0007000[01][0-9]{2}$'
      AND LEFT(r.citizen_id, 11) = CONCAT('0007', LPAD(CAST(RIGHT(h.phone, 6) AS UNSIGNED), 7, '0'))
), demo_events AS (
    SELECT id, 'ARRIVAL' AS kind, GREATEST(birth, DATE_SUB(@bm_day, INTERVAL (240 + serial * 9) DAY)) AS start_on,
           CAST(NULL AS DATE) AS end_on, 'Tiếp nhận hồ sơ cư trú mẫu' AS note
    FROM demo_people WHERE slot IN (0, 1)
    UNION ALL SELECT id, 'BIRTH', birth, NULL, 'Cập nhật thành viên mới sinh'
    FROM demo_people WHERE slot = 3 AND serial % 7 = 0
    UNION ALL SELECT id, 'DEPARTURE', DATE_SUB(@bm_day, INTERVAL (15 + serial % 40) DAY), NULL, 'Chuyển nơi ở'
    FROM demo_people WHERE status = 'MOVED'
    UNION ALL SELECT id, 'DEATH', DATE_SUB(@bm_day, INTERVAL (35 + serial % 50) DAY), NULL, 'Cập nhật biến động nhân khẩu'
    FROM demo_people WHERE status = 'DECEASED'
    UNION ALL SELECT id, 'TEMP_STAY', DATE_SUB(@bm_day, INTERVAL (serial % 9) DAY),
                     DATE_ADD(@bm_day, INTERVAL (22 + serial % 30) DAY), 'Đăng ký tạm trú có thời hạn'
    FROM demo_people WHERE active AND status = 'LIVING' AND slot = 1 AND serial % 4 = 1
    UNION ALL SELECT id, 'TEMP_ABSENCE', DATE_SUB(@bm_day, INTERVAL (serial % 8) DAY),
                     DATE_ADD(@bm_day, INTERVAL (8 + serial % 15) DAY), 'Tạm vắng do học tập hoặc công tác'
    FROM demo_people WHERE active AND status = 'LIVING' AND slot = 2 AND serial % 5 = 2
)
SELECT d.id, d.kind, d.start_on, d.end_on, d.note, @bm_actor
FROM demo_events d
WHERE @bm_lock = 1 AND @bm_actor IS NOT NULL
  AND NOT EXISTS (
      SELECT 1 FROM resident_event e WHERE e.resident_id = d.id AND e.kind = d.kind AND e.start_on = d.start_on
  );

-- Giữ nguyên kỳ đã có phí bắt buộc. Khoản mẫu luôn có tiền tố DEMO và chỉ áp dụng cho hộ mẫu.
INSERT INTO fee(name, kind, period_start, due_on, rate)
WITH RECURSIVE months AS (
    SELECT 0 AS n
    UNION ALL SELECT n + 1 FROM months WHERE n < 11
), periods AS (
    SELECT n, DATE_SUB(@bm_month, INTERVAL n MONTH) AS period_start FROM months
), demo_fees AS (
    SELECT 'DEMO · Phí dịch vụ' AS name, 'SERVICE' AS kind, period_start,
           DATE_ADD(period_start, INTERVAL 16 DAY) AS due_on, 4500 + (n % 4) * 500 AS rate
    FROM periods
    UNION ALL SELECT 'DEMO · Phí quản lý', 'MANAGEMENT', period_start, DATE_ADD(period_start, INTERVAL 20 DAY), 7000 + (n % 3) * 500
    FROM periods
    UNION ALL SELECT CONCAT('DEMO · Quỹ ', ELT(1 + n % 4, 'khuyến học', 'cộng đồng', 'cây xanh', 'thiếu nhi')),
                     'VOLUNTARY', period_start, LAST_DAY(period_start), 0
    FROM periods
)
SELECT d.name, d.kind, d.period_start, d.due_on, d.rate
FROM demo_fees d
WHERE @bm_lock = 1
  AND NOT EXISTS (
      SELECT 1 FROM fee f WHERE f.period_start = d.period_start
        AND (f.name = d.name OR (d.kind <> 'VOLUNTARY' AND f.mandatory_kind = d.kind))
  );

INSERT INTO assessment(fee_id, household_id, area_at_issue, expected)
SELECT f.id, h.id, h.area, ROUND(h.area * f.rate, 0)
FROM fee f
CROSS JOIN household h
WHERE @bm_lock = 1 AND f.name LIKE 'DEMO · %'
  AND f.period_start BETWEEN DATE_SUB(@bm_month, INTERVAL 11 MONTH) AND @bm_month
  AND h.room REGEXP '^DEMO-[ABC]0[1-4](0[1-9]|10)$' AND h.phone REGEXP '^0007000[01][0-9]{2}$'
  AND (h.active OR f.period_start < DATE_SUB(@bm_month, INTERVAL 1 MONTH))
  AND (f.kind <> 'VOLUNTARY' OR CRC32(CONCAT(h.room, '|', f.period_start)) % 5 <> 0)
  AND NOT EXISTS (
      SELECT 1 FROM assessment a WHERE a.fee_id = f.id AND a.household_id = h.id
  );

-- Thanh toán đủ, một phần, trả hai đợt, chưa đóng và biên lai bị hủy.
INSERT INTO receipt(assessment_id, amount, method, collected_on, actor_id, room_at_issue, owner_at_issue,
                    collector_at_issue, voided_at, voided_by, void_reason)
WITH candidates AS (
    SELECT a.id, a.expected, f.kind, f.period_start, h.room, h.owner,
           CRC32(CONCAT(h.room, '|', f.period_start, '|', f.kind)) % 100 AS bucket,
           CRC32(CONCAT(f.name, '|', h.room)) % 6 AS variation
    FROM assessment a
    JOIN fee f ON f.id = a.fee_id
    JOIN household h ON h.id = a.household_id
    WHERE f.name LIKE 'DEMO · %' AND h.room REGEXP '^DEMO-[ABC]0[1-4](0[1-9]|10)$'
      AND h.phone REGEXP '^0007000[01][0-9]{2}$'
      AND f.period_start BETWEEN DATE_SUB(@bm_month, INTERVAL 11 MONTH) AND @bm_month
), installments AS (
    SELECT c.*, 1 AS part,
           CASE
               WHEN kind = 'VOLUNTARY' THEN (2 + variation) * 25000
               WHEN bucket >= 95 THEN expected
               WHEN bucket >= 58 OR bucket % 3 = 0 THEN FLOOR(expected / 2)
               ELSE expected
           END AS amount
    FROM candidates c
    WHERE (kind = 'VOLUNTARY' AND (bucket < 63 OR bucket >= 97))
       OR (kind <> 'VOLUNTARY' AND (bucket < 78 OR bucket >= 95))
    UNION ALL
    SELECT c.*, 2, expected - FLOOR(expected / 2)
    FROM candidates c WHERE kind <> 'VOLUNTARY' AND bucket < 58 AND bucket % 3 = 0
), calculated AS (
    SELECT i.*,
           IF((i.bucket + i.part) % 2 = 0, 'CASH', 'TRANSFER') AS method,
           IF((i.bucket + i.part) % 2 = 0, @bm_cash1, @bm_cash2) AS collector,
           LEAST(@bm_anchor, TIMESTAMP(DATE_ADD(i.period_start, INTERVAL (2 + i.variation + (i.part - 1) * 12) DAY), '10:00:00')) AS collected_on,
           IF(i.kind = 'VOLUNTARY', i.bucket >= 97, i.bucket >= 95) AS is_void
    FROM installments i
)
SELECT c.id, c.amount, c.method, c.collected_on, u.id, c.room, c.owner, u.full_name,
       IF(c.is_void, LEAST(@bm_anchor, DATE_ADD(c.collected_on, INTERVAL 15 MINUTE)), NULL),
       IF(c.is_void, @bm_actor, NULL),
       IF(c.is_void, 'Nhập sai khoản thu · tình huống minh họa', NULL)
FROM calculated c
JOIN app_user u ON u.id = c.collector
WHERE @bm_lock = 1 AND @bm_actor IS NOT NULL
  AND NOT EXISTS (
      SELECT 1 FROM receipt r WHERE r.assessment_id = c.id AND r.actor_id = c.collector
        AND r.method = c.method AND r.collected_on = c.collected_on
  );

INSERT INTO audit_log(actor_id, action, target, detail, created_on)
WITH sample_actions AS (
    SELECT @bm_actor AS actor_id, 'HOME_ADD' AS action, CAST(h.id AS CHAR) AS target,
           CONCAT('Căn hộ mẫu ', h.room) AS detail, DATE_SUB(@bm_anchor, INTERVAL 365 DAY) AS occurred
    FROM household h WHERE h.room REGEXP '^DEMO-[ABC]0[1-4](0[1-9]|10)$' AND h.phone REGEXP '^0007000[01][0-9]{2}$'
    UNION ALL
    SELECT @bm_actor, 'HOME_ARCHIVE', CAST(h.id AS CHAR), CONCAT('Chuyển trạng thái hộ mẫu ', h.room),
           DATE_SUB(@bm_month, INTERVAL 1 MONTH)
    FROM household h WHERE NOT h.active AND h.room REGEXP '^DEMO-[ABC]0[1-4](0[1-9]|10)$'
      AND h.phone REGEXP '^0007000[01][0-9]{2}$'
    UNION ALL
    SELECT @bm_actor, 'FEE_CREATE', CAST(f.id AS CHAR), CONCAT(f.name, ' · ', DATE_FORMAT(f.period_start, '%Y-%m')),
           TIMESTAMP(f.period_start, '00:00:00')
    FROM fee f WHERE f.name LIKE 'DEMO · %'
      AND f.period_start BETWEEN DATE_SUB(@bm_month, INTERVAL 11 MONTH) AND @bm_month
    UNION ALL
    SELECT r.actor_id, 'RECEIPT_ISSUE', CAST(r.id AS CHAR), CONCAT(r.amount, ' VND · ', r.room_at_issue), r.collected_on
    FROM receipt r WHERE r.actor_id IN (@bm_cash1, @bm_cash2) AND r.room_at_issue LIKE 'DEMO-%'
    UNION ALL
    SELECT r.voided_by, 'RECEIPT_VOID', CAST(r.id AS CHAR), r.void_reason, r.voided_at
    FROM receipt r WHERE r.actor_id IN (@bm_cash1, @bm_cash2) AND r.voided_by = @bm_actor
      AND r.room_at_issue LIKE 'DEMO-%' AND r.voided_at IS NOT NULL
)
SELECT d.actor_id, d.action, d.target, d.detail, d.occurred
FROM sample_actions d
WHERE @bm_lock = 1 AND @bm_actor IS NOT NULL
  AND NOT EXISTS (
      SELECT 1 FROM audit_log l WHERE l.action = d.action AND l.target = d.target AND l.actor_id = d.actor_id
  )
ORDER BY d.occurred, d.action, d.target;

COMMIT;

SELECT IF(@bm_lock = 1, 'OK', 'DEMO_LOCK_TIMEOUT') AS import_status,
       DATE_FORMAT(@bm_month, '%Y-%m') AS latest_demo_period,
       (SELECT COUNT(*) FROM household WHERE room LIKE 'DEMO-%' AND phone REGEXP '^0007000[01][0-9]{2}$') AS households,
       (SELECT COUNT(*) FROM resident WHERE citizen_id LIKE '00070000%') AS residents,
       (SELECT COUNT(*) FROM fee WHERE name LIKE 'DEMO · %') AS fees,
       (SELECT COUNT(*) FROM assessment a JOIN fee f ON f.id = a.fee_id WHERE f.name LIKE 'DEMO · %') AS assessments,
       (SELECT COUNT(*) FROM receipt WHERE actor_id IN (@bm_cash1, @bm_cash2) AND room_at_issue LIKE 'DEMO-%') AS receipts;

DO RELEASE_LOCK('bluemoon.demo.full.v1');

