-- BlueMoon QA | Database quản lý ca kiểm thử
-- Nguồn: Elicitation.xlsx (User Story, Product Backlog, Acceptance Criteria, NFR)
-- và Test_cases_BlueMoon.xlsx (25 ca kiểm thử hiện có).
-- Import bằng tài khoản có quyền CREATE DATABASE và CREATE VIEW, ví dụ root.
-- Lược đồ độc lập bluemoon_qa. Không đọc hoặc sửa dữ liệu nghiệp vụ trong bluemoon.
-- Các ca AT-* lấy từ Given / When / Then và bổ sung dữ liệu thử.
-- Ca TC* là kiểm thử hồi quy gốc. Kết quả của TC* không thay thế kết quả nghiệm thu AT-*.
-- applicability phân loại khả năng chạy trên bản Desktop: READY, PARTIAL, NEEDS_FIXTURE,
-- BACKLOG hoặc OUT_OF_SCOPE. last_result là kết quả thực thi riêng: NOT_RUN, PASS, FAIL, BLOCKED hoặc SKIPPED.
-- Khi chạy kiểm thử nghiệp vụ, tạo dữ liệu theo cột test_data trên một môi trường BlueMoon thử nghiệm.
-- Import lần nữa giữ các lần chạy và chỉnh sửa đã có, không tạo bản ghi trùng.
--
-- Truy vấn mẫu sau import:
-- SELECT * FROM bluemoon_qa.v_story_coverage ORDER BY story_id;
-- SELECT case_id, title, precondition, test_data, steps, expected_result, last_result
-- FROM bluemoon_qa.v_case_traceability WHERE story_id='US-18' ORDER BY case_id;
-- SELECT * FROM bluemoon_qa.v_nfr_traceability WHERE nfr_id='NFR-005';
--
-- Sau khi thực thi một ca, ghi vào qa_run với case_id, result, môi trường, ngày và bằng chứng:
-- INSERT INTO bluemoon_qa.qa_run(case_id,result,environment,executed_at,actual_result,evidence_ref)
-- VALUES ('AT-US18-1','PASS','Windows / Java 17 / MySQL',NOW(),'Kết quả thực tế đã kiểm tra','Mã hoặc đường dẫn bằng chứng');

CREATE DATABASE IF NOT EXISTS bluemoon_qa CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE bluemoon_qa;
SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS qa_story (
    story_id VARCHAR(8) PRIMARY KEY,
    story_kind ENUM('USER','TECHNICAL') NOT NULL,
    title VARCHAR(255) NOT NULL,
    narrative TEXT NOT NULL,
    epic_feature VARCHAR(100),
    raw_source VARCHAR(100),
    priority ENUM('MUST','SHOULD','COULD','WONT') NOT NULL,
    release_plan VARCHAR(20),
    sprint_plan VARCHAR(20),
    backlog_status VARCHAR(100),
    notes TEXT,
    source_row SMALLINT UNSIGNED NOT NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS qa_criterion (
    criterion_id VARCHAR(20) PRIMARY KEY,
    story_id VARCHAR(8) NOT NULL,
    criterion_text TEXT NOT NULL,
    definition_of_done TEXT,
    dependency_notes TEXT,
    source_row SMALLINT UNSIGNED NOT NULL,
    INDEX ix_qa_criterion_story (story_id),
    CONSTRAINT fk_qa_criterion_story FOREIGN KEY (story_id) REFERENCES qa_story(story_id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS qa_nfr (
    nfr_id VARCHAR(12) PRIMARY KEY,
    requirement_text TEXT NOT NULL,
    raw_source VARCHAR(100),
    category VARCHAR(100),
    measurement TEXT,
    notes TEXT,
    source_row SMALLINT UNSIGNED NOT NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS qa_case (
    case_id VARCHAR(20) PRIMARY KEY,
    case_kind ENUM('ACCEPTANCE','REGRESSION') NOT NULL,
    title VARCHAR(255) NOT NULL,
    environment VARCHAR(100) NOT NULL,
    applicability ENUM('READY','PARTIAL','NEEDS_FIXTURE','BACKLOG','OUT_OF_SCOPE') NOT NULL,
    applicability_note TEXT,
    precondition TEXT NOT NULL,
    test_data TEXT NOT NULL,
    steps TEXT NOT NULL,
    expected_result TEXT NOT NULL,
    source_ref VARCHAR(255) NOT NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS qa_case_criterion (
    case_id VARCHAR(20) NOT NULL,
    criterion_id VARCHAR(20) NOT NULL,
    link_kind ENUM('PRIMARY','RELATED') NOT NULL,
    PRIMARY KEY (case_id, criterion_id),
    INDEX ix_qa_case_criterion_criterion (criterion_id, link_kind),
    CONSTRAINT fk_qa_link_case FOREIGN KEY (case_id) REFERENCES qa_case(case_id),
    CONSTRAINT fk_qa_link_criterion FOREIGN KEY (criterion_id) REFERENCES qa_criterion(criterion_id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS qa_nfr_criterion (
    nfr_id VARCHAR(12) NOT NULL,
    criterion_id VARCHAR(20) NOT NULL,
    PRIMARY KEY (nfr_id, criterion_id),
    CONSTRAINT fk_qa_nfr_link FOREIGN KEY (nfr_id) REFERENCES qa_nfr(nfr_id),
    CONSTRAINT fk_qa_nfr_criterion FOREIGN KEY (criterion_id) REFERENCES qa_criterion(criterion_id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS qa_run (
    run_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    external_ref VARCHAR(50) UNIQUE,
    case_id VARCHAR(20) NOT NULL,
    result ENUM('PASS','FAIL','BLOCKED','SKIPPED') NOT NULL,
    environment VARCHAR(160) NOT NULL,
    executed_at DATETIME NULL,
    actual_result TEXT NOT NULL,
    evidence_ref VARCHAR(500),
    recorded_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    INDEX ix_qa_run_case_date (case_id, executed_at, run_id),
    CONSTRAINT fk_qa_run_case FOREIGN KEY (case_id) REFERENCES qa_case(case_id)
) ENGINE=InnoDB;

CREATE OR REPLACE VIEW v_latest_case_result AS
SELECT case_id, run_id, result, environment AS run_environment, executed_at, actual_result, evidence_ref
FROM (
    SELECT r.*, ROW_NUMBER() OVER (PARTITION BY case_id
        ORDER BY (executed_at IS NULL), executed_at DESC, run_id DESC) AS recency
    FROM qa_run r
) ranked
WHERE recency = 1;

CREATE OR REPLACE VIEW v_case_catalog AS
SELECT c.*, COALESCE(r.result, 'NOT_RUN') AS last_result,
       r.run_id AS last_run_id, r.run_environment, r.executed_at, r.actual_result, r.evidence_ref
FROM qa_case c
LEFT JOIN v_latest_case_result r ON r.case_id = c.case_id;

CREATE OR REPLACE VIEW v_case_traceability AS
SELECT s.story_id, s.title AS story_title, s.priority, a.criterion_id, a.criterion_text,
       a.definition_of_done, a.dependency_notes, j.link_kind, c.*
FROM qa_case_criterion j
JOIN qa_criterion a ON a.criterion_id = j.criterion_id
JOIN qa_story s ON s.story_id = a.story_id
JOIN v_case_catalog c ON c.case_id = j.case_id;

CREATE OR REPLACE VIEW v_story_coverage AS
SELECT s.story_id, s.story_kind, s.title, s.priority,
       COUNT(DISTINCT a.criterion_id) AS criterion_count,
       COUNT(DISTINCT CASE WHEN j.link_kind = 'PRIMARY' THEN a.criterion_id END) AS criteria_with_acceptance_case,
       COUNT(DISTINCT CASE WHEN j.link_kind = 'RELATED' THEN j.case_id END) AS related_regression_cases,
       COUNT(DISTINCT CASE WHEN j.link_kind = 'PRIMARY' AND c.applicability = 'READY' THEN j.case_id END) AS ready_acceptance_cases,
       COUNT(DISTINCT CASE WHEN j.link_kind = 'PRIMARY' AND r.result = 'PASS' THEN a.criterion_id END) AS criteria_last_passed,
       COUNT(DISTINCT CASE WHEN j.link_kind = 'PRIMARY' AND r.result = 'FAIL' THEN a.criterion_id END) AS criteria_last_failed,
       COUNT(DISTINCT CASE WHEN j.link_kind = 'PRIMARY' AND r.run_id IS NULL THEN a.criterion_id END) AS acceptance_not_run
FROM qa_story s
LEFT JOIN qa_criterion a ON a.story_id = s.story_id
LEFT JOIN qa_case_criterion j ON j.criterion_id = a.criterion_id
LEFT JOIN qa_case c ON c.case_id = j.case_id
LEFT JOIN v_latest_case_result r ON r.case_id = c.case_id
GROUP BY s.story_id, s.story_kind, s.title, s.priority;

CREATE OR REPLACE VIEW v_nfr_traceability AS
SELECT n.nfr_id, n.requirement_text, n.category, n.measurement,
       t.story_id, t.criterion_id, t.case_id, t.title, t.applicability, t.last_result
FROM qa_nfr n
JOIN qa_nfr_criterion j ON j.nfr_id = n.nfr_id
JOIN v_case_traceability t ON t.criterion_id = j.criterion_id AND t.link_kind = 'PRIMARY';


START TRANSACTION;

INSERT INTO qa_story (story_id, story_kind, title, narrative, epic_feature, raw_source, priority, release_plan, sprint_plan, backlog_status, notes, source_row) VALUES
('US-01', 'USER', 'Đăng nhập bằng tài khoản cá nhân', 'As a thành viên BQT, I want to đăng nhập vào hệ thống bằng tài khoản cá nhân được cấp riêng, so that chỉ người được cấp quyền mới truy cập được dữ liệu chung cư.', 'EP-01 / F-01.1', 'RAW-001', 'MUST', 'R1', 'S1', 'Draft – chờ PO xác nhận', NULL, 4),
('US-02', 'USER', 'Đổi mật khẩu & thông tin cá nhân', 'As a thành viên BQT, I want to đổi mật khẩu và cập nhật thông tin cá nhân của tài khoản mình, so that bảo vệ tài khoản và thông tin liên hệ luôn đúng.', 'EP-01 / F-01.2', 'RAW-001, RAW-038', 'MUST', 'R1', 'S1', 'Draft – chờ PO xác nhận', 'Quy tắc mật khẩu (≥ 8 ký tự) là đề xuất của nhóm, cần BQT xác nhận.', 5),
('US-03', 'USER', 'Admin tạo/khóa tài khoản và gán vai trò', 'As a Trưởng ban (Admin), I want to tạo, khóa tài khoản và gán vai trò Admin hoặc Thủ quỹ, so that mỗi người chỉ dùng đúng quyền hạn được giao.', 'EP-01 / F-01.3', 'RAW-001, RAW-002', 'MUST', 'R1', 'S1', 'Draft – chờ PO xác nhận', 'Ma trận phân quyền chi tiết còn mâu thuẫn giữa RAW-002 và RAW-005/008.', 6),
('US-04', 'USER', 'Đăng ký tài khoản (chờ duyệt)', 'As a nhân sự BQT mới, I want to gửi đăng ký tài khoản và chờ Admin phê duyệt, so that được cấp quyền dùng phần mềm mà vẫn đảm bảo Admin kiểm soát người truy cập.', 'EP-01 / F-01.3', 'RAW-037, RAW-001', 'MUST', 'R1', 'S1', 'Draft – chờ PO xác nhận', 'Đề bài liệt kê ''Đăng kí tài khoản'' là luồng nghiệp vụ đầu tiên; cách thức (tự đăng ký hay Admin cấp) cần xác nhận.', 7),
('US-05', 'USER', 'Quản lý hộ gia đình', 'As a BQT, I want to thêm mới, sửa, xóa và xem danh sách hộ gia đình (số phòng, diện tích, chủ hộ, SĐT liên hệ), so that có dữ liệu căn hộ chính xác làm cơ sở tính phí và quản lý.', 'EP-02 / F-02.1', 'RAW-003', 'MUST', 'R1', 'S1', 'Draft – chờ PO xác nhận', 'Xóa hộ dùng cơ chế xóa mềm để giữ lịch sử thu phí', 8),
('US-06', 'USER', 'Cảnh báo nhập trùng số phòng / CCCD', 'As a BQT, I want to được cảnh báo ngay khi nhập trùng số phòng hoặc trùng số CCCD của nhân khẩu, so that tránh lỗi dữ liệu trùng lặp trong cơ sở dữ liệu.', 'EP-02 / F-02.1', 'RAW-024', 'MUST', 'R1', 'S1', 'Draft – chờ PO xác nhận', NULL, 9),
('US-07', 'USER', 'Quản lý nhân khẩu trong hộ', 'As a BQT, I want to quản lý danh sách nhân khẩu trong từng hộ (họ tên, ngày sinh, số CCCD, quan hệ với chủ hộ), so that nắm rõ số lượng và tình trạng cư dân.', 'EP-02 / F-02.2', 'RAW-004', 'MUST', 'R1', 'S2', 'Draft – chờ PO xác nhận', NULL, 10),
('US-08', 'USER', 'Ghi nhận biến động nhân khẩu', 'As a BQT, I want to ghi nhận các biến động nhân khẩu (sinh, mất, chuyển đi, chuyển đến) và lưu vết lịch sử, so that thông tin cư dân luôn cập nhật và truy vết được.', 'EP-02 / F-02.3', 'RAW-005', 'MUST', 'R1', 'S2', 'Draft – chờ PO xác nhận', NULL, 11),
('US-09', 'USER', 'Ghi nhận tạm trú / tạm vắng', 'As a BQT, I want to ghi nhận khai báo tạm trú và tạm vắng của cư dân, so that cung cấp được thông tin cho cơ quan chức năng khi được yêu cầu.', 'EP-02 / F-02.3', 'RAW-036, RAW-006', 'MUST', 'R3', 'S2', 'Draft – chờ PO xác nhận', NULL, 12),
('US-10', 'USER', 'Xuất báo cáo nhân khẩu cho cơ quan chức năng', 'As a BQT, I want to xuất nhanh danh sách nhân khẩu, tạm trú, tạm vắng theo bộ lọc, so that đáp ứng yêu cầu của công an khu vực và UBND phường mà không phải soạn tay.', 'EP-02 / F-02.4', 'RAW-006', 'MUST', 'R2', 'S3', 'Draft – chờ PO xác nhận', 'Danh sách cột bắt buộc theo mẫu của cơ quan chức năng cần xác nhận.', 13),
('US-11', 'USER', 'Ghi chú nội bộ theo căn hộ', 'As a BQT, I want to ghi chú nội bộ cho từng căn hộ (ví dụ đang sửa chữa, khiếu nại mức phí), so that thông tin xử lý của BQT được lưu tập trung và không bị thất lạc.', 'EP-02 / F-02.5', 'RAW-028', 'COULD', 'R2', 'S5', 'Draft – chờ PO xác nhận', NULL, 14),
('US-12', 'USER', 'Đổi chủ hộ / chuyển nhượng căn hộ', 'As a BQT, I want to đổi chủ hộ của một căn hộ mà vẫn giữ lịch sử, so that dữ liệu thu phí và nhân khẩu cũ không bị mất khi căn hộ đổi chủ.', 'EP-02 / F-02.1', 'RAW-032', 'SHOULD', 'R2', 'S2', 'Draft – chờ PO xác nhận', 'Nhu cầu tiềm ẩn do nhóm suy ra, cần BQT xác nhận.', 15),
('US-13', 'USER', 'Cấu hình khoản thu bắt buộc & đơn giá', 'As a Thủ quỹ, I want to cấu hình khoản thu bắt buộc (phí dịch vụ, phí quản lý) với đơn giá theo m², so that phí của từng hộ được tính đúng theo quy định hiện hành.', 'EP-03 / F-03.1', 'RAW-007, RAW-031', 'MUST', 'R2', 'S2', 'Draft – chờ PO xác nhận', 'Khoảng đơn giá lấy từ đề bài; đơn giá chung toàn tòa, xem.', 16),
('US-14', 'USER', 'Tạo khoản đóng góp tự nguyện', 'As a Thủ quỹ, I want to tạo khoản đóng góp tự nguyện mới (tên quỹ, thời hạn nộp, đối tượng áp dụng), so that triển khai nhanh khi UBND phường có thông báo quỹ mới.', 'EP-03 / F-03.2', 'RAW-008, RAW-007', 'MUST', 'R1', 'S2', 'Draft – chờ PO xác nhận', NULL, 17),
('US-15', 'USER', 'Sao chép danh mục khoản thu từ kỳ trước', 'As a Thủ quỹ, I want to sao chép danh mục khoản thu từ kỳ trước sang kỳ này, so that không phải nhập lại từ đầu mỗi tháng.', 'EP-03 / F-03.3', 'RAW-027', 'SHOULD', 'R2', 'S4', 'Draft – chờ PO xác nhận', NULL, 18),
('US-16', 'USER', 'Tự động tính phí hàng tháng', 'As a Thủ quỹ, I want to để hệ thống tự động tính phí dịch vụ và phí quản lý hàng tháng cho từng hộ theo diện tích đã đăng ký, so that tránh sai sót khi tính tay.', 'EP-04 / F-04.1', 'RAW-009', 'MUST', 'R1', 'S3', 'Draft – chờ PO xác nhận', NULL, 19),
('US-17', 'USER', 'Lập và in thông báo thu phí', 'As a Thủ quỹ, I want to lập và in thông báo thu phí hàng tháng cho từng hộ, so that cư dân biết rõ số tiền phải đóng và hạn nộp.', 'EP-04 / F-04.1', 'RAW-030', 'SHOULD', 'R2', 'S4', 'Draft – chờ PO xác nhận', NULL, 20),
('US-18', 'USER', 'Ghi nhận nộp phí theo kỳ', 'As a Thủ quỹ, I want to ghi nhận việc nộp phí của từng hộ theo kỳ/tháng và cập nhật trạng thái đã nộp/chưa nộp, so that nắm chính xác hộ nào đã nộp, hộ nào chưa.', 'EP-04 / F-04.2', 'RAW-010', 'MUST', 'R2', 'S3', 'Draft – chờ PO xác nhận', NULL, 21),
('US-19', 'USER', 'Nộp một phần / nộp dư', 'As a Thủ quỹ, I want to ghi nhận trường hợp hộ nộp thiếu, nộp dư hoặc nộp gộp, so that công nợ còn lại của hộ luôn chính xác.', 'EP-04 / F-04.2', 'RAW-033', 'SHOULD', 'R1', 'S5', 'Draft – chờ PO xác nhận', 'Nhu cầu tiềm ẩn do nhóm suy ra; chưa tính phạt chậm nộp).', 22),
('US-20', 'USER', 'In biên lai thu tiền', 'As a Thủ quỹ, I want to in biên lai thu tiền cho cư dân ngay sau khi ghi nhận nộp phí, so that cư dân có chứng từ xác nhận đã nộp.', 'EP-04 / F-04.3', 'RAW-010', 'MUST', 'R1', 'S3', 'Draft – chờ PO xác nhận', 'Mẫu biên lai và dòng ký nhận cần xác nhận.', 23),
('US-21', 'USER', 'Hủy biên lai có lý do', 'As a Trưởng ban (Admin), I want to hủy biên lai đã phát hành kèm lý do bắt buộc, so that xử lý được sai sót nhưng vẫn truy vết rõ ràng ai hủy và vì sao.', 'EP-04 / F-04.3', 'RAW-019', 'SHOULD', 'R1', 'S5', 'Draft – chờ PO xác nhận', NULL, 24),
('US-22', 'USER', 'Nhập đóng góp tự nguyện linh hoạt theo hộ', 'As a Thủ quỹ, I want to nhập số tiền đóng góp tự nguyện linh hoạt của từng hộ theo danh sách giấy, so that số liệu quỹ tự nguyện được lưu đầy đủ, thay thế sổ giấy.', 'EP-04 / F-04.4', 'RAW-011', 'MUST', 'R2', 'S3', 'Draft – chờ PO xác nhận', NULL, 25),
('US-23', 'USER', 'Nhập liệu hàng loạt bằng lưới kiểu Excel', 'As a Thủ quỹ, I want to nhập đóng góp cho hàng chục hộ cùng lúc trên giao diện lưới giống Excel, so that gõ phím nhanh trong một buổi sinh hoạt mà không phải thao tác từng hộ.', 'EP-04 / F-04.4', 'RAW-021, RAW-029', 'MUST', 'R1', 'S3', 'Draft – chờ PO xác nhận', 'Chỉ tiêu 5 phút là đề xuất của nhóm, cần kiểm chứng khi UAT.', 26),
('US-24', 'USER', 'Nhắc nộp phí qua SMS/email', 'As a Thủ quỹ, I want to tự động nhắc các hộ hay quên nộp phí qua tin nhắn hoặc email, so that giảm nợ đọng mà không phải gọi điện từng hộ.', 'EP-04 / F-04.5', 'RAW-026', 'WONT', 'R1', '—', 'Hoãn – roadmap v2.0', 'Ngoài phạm vi v1.0; đưa vào roadmap v2.0.', 27),
('US-25', 'USER', 'Tìm kiếm hộ theo tên / số phòng / SĐT', 'As a Thủ quỹ, I want to tìm kiếm linh hoạt theo tên chủ hộ, số phòng hoặc số điện thoại, so that tra cứu thông tin căn hộ ngay khi cư dân đến nộp tiền.', 'EP-05 / F-05.1', 'RAW-014, RAW-022', 'MUST', 'R1', 'S2', 'Draft – chờ PO xác nhận', NULL, 28),
('US-26', 'USER', 'Xem / in lịch sử đóng phí của hộ', 'As a Thủ quỹ, I want to xem và in lịch sử các khoản phí một hộ đã đóng trong năm, so that cư dân đối chiếu được mà không phải gọi điện hỏi lại.', 'EP-05 / F-05.2', 'RAW-013, RAW-020', 'SHOULD', 'R4', 'S4', 'Draft – chờ PO xác nhận', 'Cư dân không có tài khoản ở v1.0; Thủ quỹ tra cứu và in giúp.', 29),
('US-27', 'USER', 'Thống kê thu phí và công nợ', 'As a Trưởng ban (Admin), I want to xem thống kê tổng số tiền thu theo tháng/năm, danh sách hộ nợ đọng và tỷ lệ hoàn thành các quỹ tự nguyện, so that nắm được hiện trạng các khoản thu để điều hành.', 'EP-05 / F-05.3', 'RAW-012', 'MUST', 'R4', 'S4', 'Draft – chờ PO xác nhận', NULL, 30),
('US-28', 'USER', 'Xuất báo cáo quỹ theo mẫu UBND phường', 'As a Thủ quỹ, I want to xuất danh sách các hộ góp quỹ từ thiện/quỹ vì người nghèo theo đúng mẫu chuẩn của UBND phường Khương Đình, so that nộp báo cáo được ngay mà không phải chép lại.', 'EP-05 / F-05.4', 'RAW-023', 'SHOULD', 'R4', 'S4', 'Draft – chờ PO xác nhận', 'Cần xin mẫu chính thức của UBND phường.', 31),
('US-29', 'USER', 'Báo cáo công khai hàng quý', 'As a Trưởng ban (Admin), I want to xuất báo cáo thu phí hàng quý để công khai tại bảng tin chung cư, so that đảm bảo minh bạch với cư dân.', 'EP-05 / F-05.4', 'RAW-020', 'SHOULD', 'R4', 'S4', 'Draft – chờ PO xác nhận', 'Nội dung công khai và việc có hiện tên hộ hay không cần xác nhận.', 32),
('US-30', 'USER', 'Cư dân tự tra cứu lịch sử đóng phí', 'As a cư dân (chủ hộ), I want to tự xem lịch sử các khoản phí gia đình mình đã đóng, so that không phải gọi điện hỏi thủ quỹ.', 'EP-05 / F-05.2', 'RAW-013', 'WONT', 'R2', '—', 'Hoãn – roadmap v2.0', 'Phần mềm v1.0 là desktop cho BQT; cổng cư dân (web/app) nằm ngoài phạm vi.', 33),
('US-31', 'USER', 'Quản lý phương tiện và phí gửi xe', 'As a BQT, I want to đăng ký phương tiện của từng hộ và tính phí gửi xe hàng tháng (xe máy 70.000 đ/xe, ô tô 1.200.000 đ/xe), so that thu đúng phí gửi xe gắn với thông tin xe của hộ.', 'EP-06 / F-06.1', 'RAW-015', 'WONT', 'R1', '—', 'Hoãn – roadmap v2.0', 'Roadmap v2.0; quy tắc tính khi đăng ký giữa tháng cần xác nhận.', 34),
('US-32', 'USER', 'Thu hộ điện, nước, internet', 'As a Thủ quỹ, I want to ghi nhận và thu hộ tiền điện, nước, internet hàng tháng theo thông báo của công ty dịch vụ, so that thu đúng, đủ và chuyển lại đúng cho từng nhà cung cấp.', 'EP-06 / F-06.2', 'RAW-016', 'WONT', 'R1', '—', 'Hoãn – roadmap v2.0', 'Roadmap v2.0.', 35),
('TS-01', 'TECHNICAL', 'Sao lưu MySQL tự động hằng ngày', 'As a Trưởng ban (Admin), I want to để hệ thống tự động sao lưu cơ sở dữ liệu MySQL mỗi ngày, so that dữ liệu thu phí và cư dân không bị mất khi có sự cố.', 'EP-07 / F-07.1', 'RAW-017', 'MUST', 'R1', 'S4', 'Draft – chờ PO xác nhận', 'Giờ chạy 23:00 và giữ 30 bản là giả định.', 36),
('TS-02', 'TECHNICAL', 'Audit log cho thao tác quan trọng', 'As a Trưởng ban (Admin), I want to xem audit log ghi lại ai đã làm gì và vào lúc nào đối với thao tác dữ liệu quan trọng, so that truy vết được việc xóa hộ, sửa số tiền thu, hủy biên lai.', 'EP-07 / F-07.2', 'RAW-019', 'MUST', 'R1', 'S2', 'Draft – chờ PO xác nhận', 'Khung log dựng ở S2; mọi chức năng sửa/xóa dữ liệu về sau phải ghi log (đưa vào Definition of Done).', 37),
('TS-03', 'TECHNICAL', 'Thông báo lỗi khi mất kết nối MySQL', 'As a người dùng BQT, I want to thấy thông báo lỗi rõ ràng khi tạm thời mất kết nối tới MySQL server, so that ứng dụng không bị treo hoặc văng và dữ liệu đang nhập không bị hỏng.', 'EP-07 / F-07.3', 'RAW-025', 'SHOULD', 'R1', 'S4', 'Draft – chờ PO xác nhận', NULL, 38),
('TS-04', 'TECHNICAL', 'Hiệu năng truy vấn tìm kiếm', 'As a Đội phát triển, I want to đảm bảo truy vấn tìm kiếm cư dân phản hồi dưới 2 giây trên Java Desktop kết nối MySQL, so that thủ quỹ tra cứu được ngay tại quầy thu.', 'EP-07 / F-07.3', 'RAW-022', 'MUST', 'R2', 'S3', 'Draft – chờ PO xác nhận', 'Quy mô dữ liệu mẫu là giả định.', 39),
('TS-05', 'TECHNICAL', 'Nhập dữ liệu từ file Excel hiện có', 'As a Trưởng ban (Admin), I want to nhập dữ liệu hộ gia đình và nhân khẩu từ file Excel hiện đang dùng, so that bắt đầu dùng phần mềm mà không phải gõ lại toàn bộ dữ liệu cũ.', 'EP-07 / F-07.4', 'RAW-034', 'SHOULD', 'R1', 'S2', 'Draft – chờ PO xác nhận', 'Cần file Excel mẫu thực tế của BQT.', 40),
('TS-06', 'TECHNICAL', 'Giao diện dễ dùng cho người lớn tuổi', 'As a thủ quỹ lớn tuổi, I want to dùng giao diện Desktop trực quan, ít bước và thao tác nhập liệu nhanh, so that không phải bấm quá nhiều bước phức tạp khi thu phí.', 'EP-07 / F-07.5', 'RAW-018', 'MUST', 'R1', 'S3', 'Draft – chờ PO xác nhận', 'Các ngưỡng đo được là đề xuất của nhóm, kiểm chứng bằng UAT.', 41),
('TS-07', 'TECHNICAL', 'Unicode tiếng Việt, định dạng VNĐ và ngày', 'As a người dùng BQT, I want to thấy dữ liệu, báo cáo hiển thị tiếng Việt có dấu, tiền VNĐ và ngày dd/MM/yyyy, so that đọc và in ấn đúng chuẩn, không lỗi font.', 'EP-07 / F-07.5', 'RAW-035', 'MUST', 'R1', 'S1', 'Draft – chờ PO xác nhận', NULL, 42)
ON DUPLICATE KEY UPDATE story_id = qa_story.story_id;


INSERT INTO qa_criterion (criterion_id, story_id, criterion_text, definition_of_done, dependency_notes, source_row) VALUES
('AC-US01-1', 'US-01', 'Given tài khoản hợp lệ đang hoạt động, When nhập đúng tên đăng nhập và mật khẩu, Then vào màn hình chính và chỉ thấy các chức năng đúng vai trò.', '- Test pass: đăng nhập đúng tên/mật khẩu → vào màn hình chính, menu chỉ hiện chức năng đúng vai trò
- Mật khẩu lưu dạng băm (hash), không lưu bản rõ', '- Bảng tài khoản và tài khoản Admin khởi tạo sẵn trong MySQL
- Vai trò Admin/Thủ quỹ đã định nghĩa (US-03)
- NFR-009 (Java Desktop + MySQL)', 4),
('AC-US01-2', 'US-01', 'Given nhập sai tên đăng nhập hoặc mật khẩu, When bấm Đăng nhập, Then hiển thị thông báo lỗi chung ''Sai tên đăng nhập hoặc mật khẩu'' và không vào được hệ thống.', '- Test pass: sai tên đăng nhập hoặc sai mật khẩu đều hiện đúng thông báo chung, không lộ trường nào sai
- Không tạo phiên đăng nhập', '- AC-US01-1', 5),
('AC-US01-3', 'US-01', 'Given chưa đăng nhập, When mở bất kỳ chức năng quản lý nào, Then hệ thống yêu cầu đăng nhập trước.', '- Test pass: mở từng chức năng quản lý khi chưa đăng nhập đều bị chuyển về màn hình đăng nhập
- Rà soát mọi màn hình hiện có đều qua kiểm tra phiên', '- AC-US01-1 (cơ chế phiên đăng nhập)
- Mọi màn hình chức năng mới phải gắn kiểm tra phiên', 6),
('AC-US02-1', 'US-02', 'Given đã đăng nhập, When nhập đúng mật khẩu cũ và mật khẩu mới hợp lệ (≥ 8 ký tự, khác mật khẩu cũ), Then mật khẩu được đổi và lần đăng nhập sau phải dùng mật khẩu mới.', '- Test pass: đổi mật khẩu hợp lệ → đăng nhập lại bằng mật khẩu mới được, mật khẩu cũ bị từ chối
- Kiểm tra quy tắc ≥ 8 ký tự và khác mật khẩu cũ', '- AC-US01-1
- BQT xác nhận quy tắc mật khẩu (ghi chú US-02)', 7),
('AC-US02-2', 'US-02', 'Given đã đăng nhập, When nhập sai mật khẩu cũ rồi bấm Lưu, Then hệ thống báo lỗi và mật khẩu không thay đổi.', '- Test pass: sai mật khẩu cũ → báo lỗi, mật khẩu trong CSDL không đổi', '- AC-US02-1', 8),
('AC-US02-3', 'US-02', 'Given đã đăng nhập, When sửa họ tên/SĐT/email của chính mình và bấm Lưu, Then thông tin được cập nhật; người dùng không tự sửa được vai trò của mình.', '- Test pass: sửa họ tên/SĐT/email được lưu; trường vai trò không sửa được
- Validate định dạng SĐT và email', '- AC-US01-1
- Hồ sơ tài khoản có trường vai trò (AC-US03-1)', 9),
('AC-US03-1', 'US-03', 'Given đăng nhập bằng tài khoản Admin, When tạo tài khoản mới với vai trò Thủ quỹ, Then tài khoản xuất hiện trong danh sách với trạng thái Hoạt động.', '- Test pass: Admin tạo tài khoản Thủ quỹ → hiện trong danh sách với trạng thái Hoạt động; tài khoản đó đăng nhập được
- Ghi audit log', '- AC-US01-1 (đăng nhập bằng Admin)
- AC-TS02-1 (khung audit log)', 10),
('AC-US03-2', 'US-03', 'Given đăng nhập bằng tài khoản Thủ quỹ, When truy cập màn hình quản lý tài khoản, Then hệ thống từ chối (không hiển thị menu hoặc báo không đủ quyền).', '- Test pass: Thủ quỹ không thấy menu hoặc bị báo không đủ quyền khi vào quản lý tài khoản', '- AC-US03-1 (có tài khoản Thủ quỹ để kiểm thử)
- Cơ chế phân quyền theo vai trò (NFR-001)', 11),
('AC-US03-3', 'US-03', 'Given Admin khóa một tài khoản, When người đó đăng nhập, Then hệ thống từ chối kèm thông báo tài khoản đã bị khóa.', '- Test pass: tài khoản bị khóa đăng nhập bị từ chối kèm thông báo đã bị khóa
- Ghi audit log thao tác khóa', '- AC-US03-1
- AC-US01-2 (cơ chế từ chối đăng nhập)
- AC-TS02-1', 12),
('AC-US03-4', 'US-03', 'Given tài khoản Thủ quỹ, When truy cập chức năng ngoài quyền theo ma trận phân quyền đã được BQT duyệt, Then hệ thống chặn thao tác và ghi nhận vào audit log.', '- Test pass: thử toàn bộ chức năng ngoài quyền của Thủ quỹ → bị chặn 100% và có bản ghi audit log
- Đối chiếu đủ ma trận phân quyền đã được BQT duyệt', '- Ma trận phân quyền được BQT duyệt (đang mâu thuẫn RAW-002 vs RAW-005/008)
- AC-US03-2
- AC-TS02-1', 13),
('AC-US04-1', 'US-04', 'Given màn hình đăng nhập, When nhân sự điền đủ họ tên, SĐT, tên đăng nhập, mật khẩu và gửi đăng ký, Then tài khoản được tạo ở trạng thái Chờ duyệt và chưa đăng nhập được.', '- Test pass: đăng ký đủ trường → tài khoản ở trạng thái Chờ duyệt và chưa đăng nhập được
- Validate các trường bắt buộc', '- BQT xác nhận cách cấp tài khoản: tự đăng ký hay Admin cấp (ghi chú US-04)
- AC-US01-1 (màn hình đăng nhập có lối vào đăng ký)', 14),
('AC-US04-2', 'US-04', 'Given tên đăng nhập đã tồn tại, When gửi đăng ký, Then hệ thống báo trùng và không tạo tài khoản.', '- Test pass: tên đăng nhập trùng → báo trùng, không tạo bản ghi mới
- Ràng buộc UNIQUE ở CSDL', '- AC-US04-1', 15),
('AC-US04-3', 'US-04', 'Given tài khoản đang Chờ duyệt, When Admin duyệt và gán vai trò, Then tài khoản chuyển sang Hoạt động; nếu Admin từ chối thì tài khoản bị vô hiệu hóa.', '- Test pass: Admin duyệt + gán vai trò → Hoạt động và đăng nhập được; từ chối → vô hiệu hóa, không đăng nhập được
- Ghi audit log', '- AC-US04-1
- AC-US03-1 (cơ chế gán vai trò)
- AC-TS02-1', 16),
('AC-US05-1', 'US-05', 'Given đăng nhập hợp lệ, When thêm hộ với số phòng, diện tích (> 0 m²), chủ hộ, SĐT hợp lệ, Then hộ được lưu và hiển thị trong danh sách.', '- Test pass: thêm hộ hợp lệ → lưu và hiện trong danh sách
- Validate diện tích > 0, SĐT hợp lệ, trường bắt buộc', '- AC-US01-1
- Bảng hộ gia đình trong MySQL', 17),
('AC-US05-2', 'US-05', 'Given hộ đã tồn tại, When sửa thông tin và bấm Lưu, Then dữ liệu được cập nhật và có bản ghi audit log.', '- Test pass: sửa hộ → dữ liệu cập nhật đúng
- Audit log ghi giá trị cũ/mới', '- AC-US05-1
- AC-TS02-1', 18),
('AC-US05-3', 'US-05', 'Given hộ đã phát sinh nhân khẩu hoặc khoản thu, When Admin bấm Xóa, Then hệ thống hiện hộp thoại xác nhận nêu dữ liệu liên quan, chỉ đánh dấu ngừng (xóa mềm) và ghi audit log.', '- Test pass: xóa hộ đã có nhân khẩu/khoản thu → hộp thoại xác nhận nêu dữ liệu liên quan; chỉ xóa mềm, dữ liệu liên quan còn nguyên
- Chỉ Admin xóa được; ghi audit log', '- AC-US05-1
- Bảng nhân khẩu và khoản thu (US-07, US-18) để kiểm tra dữ liệu liên quan
- AC-TS02-1', 19),
('AC-US05-4', 'US-05', 'Given có ít nhất một hộ, When mở màn hình danh sách hộ, Then hiển thị đủ các cột số phòng, diện tích, chủ hộ, SĐT.', '- Test pass: danh sách hiện đủ các cột số phòng, diện tích, chủ hộ, SĐT', '- AC-US05-1', 20),
('AC-US06-1', 'US-06', 'Given đã có hộ số phòng 1203, When thêm hộ khác cũng số phòng 1203, Then hệ thống cảnh báo ''Số phòng đã tồn tại'' và không lưu.', '- Test pass: thêm hộ trùng số phòng → cảnh báo ''Số phòng đã tồn tại'', không lưu
- Ràng buộc UNIQUE ở CSDL (NFR-006)', '- AC-US05-1', 21),
('AC-US06-2', 'US-06', 'Given đã có nhân khẩu với số CCCD 012345678901, When thêm nhân khẩu khác cùng số CCCD, Then hệ thống cảnh báo ngay tại ô nhập và không lưu.', '- Test pass: CCCD trùng → cảnh báo ngay tại ô nhập, không lưu
- Ràng buộc UNIQUE ở CSDL (NFR-006)', '- AC-US07-1 (chức năng thêm nhân khẩu)', 22),
('AC-US06-3', 'US-06', 'Given số CCCD nhập vào không đủ 12 chữ số, When bấm Lưu, Then hệ thống báo sai định dạng và không lưu.', '- Test pass: CCCD không đủ 12 chữ số (thiếu, thừa, có chữ) → báo sai định dạng, không lưu', '- AC-US07-1', 23),
('AC-US07-1', 'US-07', 'Given hộ đã tồn tại, When thêm nhân khẩu với đầy đủ họ tên, ngày sinh, CCCD, quan hệ với chủ hộ, Then nhân khẩu hiển thị trong danh sách của hộ.', '- Test pass: thêm nhân khẩu đủ trường → hiện trong danh sách của hộ
- Validate các trường bắt buộc', '- AC-US05-1 (hộ đã tồn tại)
- Bảng nhân khẩu trong MySQL', 24),
('AC-US07-2', 'US-07', 'Given hộ đã có một người quan hệ ''Chủ hộ'', When thêm nhân khẩu thứ hai cũng quan hệ ''Chủ hộ'', Then hệ thống báo lỗi và không lưu.', '- Test pass: thêm chủ hộ thứ hai vào cùng hộ → báo lỗi, không lưu', '- AC-US07-1', 25),
('AC-US07-3', 'US-07', 'Given ngày sinh nhập vào ở tương lai, When bấm Lưu, Then hệ thống báo ngày sinh không hợp lệ.', '- Test pass: ngày sinh ở tương lai → báo không hợp lệ, không lưu', '- AC-US07-1', 26),
('AC-US07-4', 'US-07', 'Given mở thông tin một hộ, When xem tab nhân khẩu, Then hiển thị tổng số nhân khẩu đang cư trú của hộ.', '- Test pass: tab nhân khẩu hiện đúng tổng số đang cư trú (không đếm người đã chuyển đi/mất)', '- AC-US07-1
- AC-US08-1 (trạng thái cư trú)', 27),
('AC-US08-1', 'US-08', 'Given nhân khẩu đang cư trú, When ghi nhận biến động ''chuyển đi'' hoặc ''mất'' kèm ngày hiệu lực và lý do, Then nhân khẩu chuyển sang trạng thái không còn cư trú và bản ghi biến động được lưu.', '- Test pass: ghi nhận chuyển đi/mất → nhân khẩu sang trạng thái không còn cư trú; bản ghi biến động lưu đủ ngày hiệu lực, lý do
- Ghi audit log', '- AC-US07-1
- AC-TS02-1', 28),
('AC-US08-2', 'US-08', 'Given hộ đang có nhân khẩu, When ghi nhận biến động ''sinh'' và nhập thông tin trẻ, Then nhân khẩu mới được thêm vào hộ và lưu biến động loại ''Sinh''.', '- Test pass: ghi nhận ''Sinh'' → nhân khẩu mới được thêm vào hộ và có bản ghi biến động loại ''Sinh''', '- AC-US07-1', 29),
('AC-US08-3', 'US-08', 'Given người mới chuyển đến, When ghi nhận biến động ''chuyển đến'' vào một hộ, Then nhân khẩu được thêm vào hộ và lưu biến động loại ''Chuyển đến''.', '- Test pass: ghi nhận ''Chuyển đến'' → nhân khẩu được thêm vào hộ và có bản ghi biến động loại ''Chuyển đến''', '- AC-US07-1', 30),
('AC-US08-4', 'US-08', 'Given nhân khẩu có lịch sử biến động, When xem lịch sử, Then hiển thị theo thời gian: loại biến động, ngày, người ghi nhận, lý do; bản ghi lịch sử không sửa/xóa trực tiếp được.', '- Test pass: lịch sử hiển thị theo thời gian với đủ loại, ngày, người ghi nhận, lý do
- Không có thao tác sửa/xóa bản ghi lịch sử trên giao diện', '- AC-US08-1', 31),
('AC-US09-1', 'US-09', 'Given một nhân khẩu của hộ, When khai báo tạm vắng với từ ngày–đến ngày, nơi đến, lý do, Then bản ghi tạm vắng được lưu và hiển thị trong hồ sơ nhân khẩu.', '- Test pass: khai báo tạm vắng hợp lệ → lưu và hiển thị trong hồ sơ nhân khẩu', '- AC-US07-1', 32),
('AC-US09-2', 'US-09', 'Given người không phải nhân khẩu của hộ, When khai báo tạm trú với họ tên, CCCD, thời hạn, Then bản ghi tạm trú được lưu và gắn với hộ.', '- Test pass: khai báo tạm trú cho người không thuộc hộ → lưu và gắn đúng hộ', '- AC-US05-1', 33),
('AC-US09-3', 'US-09', 'Given ngày kết thúc trước ngày bắt đầu, When bấm Lưu, Then hệ thống báo lỗi và không lưu.', '- Test pass: ngày kết thúc trước ngày bắt đầu → báo lỗi, không lưu (cho cả tạm trú và tạm vắng)', '- AC-US09-1
- AC-US09-2', 34),
('AC-US09-4', 'US-09', 'Given bản ghi tạm trú/tạm vắng đã hết hạn, When xem danh sách đang hiệu lực, Then bản ghi hết hạn không nằm trong danh sách đang hiệu lực nhưng vẫn xem được trong lịch sử.', '- Test pass: bản ghi hết hạn không có trong danh sách đang hiệu lực nhưng xem được trong lịch sử
- Kiểm tra với dữ liệu sát ngày hết hạn', '- AC-US09-1
- AC-US09-2', 35),
('AC-US10-1', 'US-10', 'Given dữ liệu nhân khẩu đã nhập, When chọn loại báo cáo (nhân khẩu/tạm trú/tạm vắng) và khoảng thời gian, Then hiển thị danh sách đúng bộ lọc trong ≤ 3 giây với dữ liệu mẫu.', '- Test pass: lọc theo loại báo cáo và khoảng thời gian cho kết quả đúng, hiển thị ≤ 3 giây trên CSDL mẫu', '- AC-US07-1, AC-US09-1, AC-US09-2 (dữ liệu nguồn)
- CSDL mẫu ≥ 500 hộ, ≥ 2.000 nhân khẩu (AC-TS04-1)', 36),
('AC-US10-2', 'US-10', 'Given danh sách báo cáo đang hiển thị, When bấm Xuất, Then tạo được file Excel (.xlsx) có đủ cột họ tên, ngày sinh, CCCD, số phòng, quan hệ/trạng thái.', '- Test pass: xuất .xlsx mở được bằng Excel, đủ cột họ tên, ngày sinh, CCCD, số phòng, quan hệ/trạng thái
- Cột đúng theo mẫu cơ quan chức năng đã xác nhận', '- AC-US10-1
- Mẫu cột của công an khu vực/UBND phường (ghi chú US-10)
- AC-TS07-3', 37),
('AC-US10-3', 'US-10', 'Given file báo cáo đã xuất, When so sánh với màn hình, Then số dòng trong file bằng số dòng hiển thị.', '- Test pass: đối chiếu số dòng file xuất = số dòng trên màn hình, với ít nhất 3 bộ lọc khác nhau', '- AC-US10-2', 38),
('AC-US10-4', 'US-10', 'Given người dùng không có quyền xuất báo cáo, When bấm Xuất, Then hệ thống từ chối; mỗi lần xuất thành công đều ghi audit log.', '- Test pass: tài khoản không có quyền bị từ chối; mỗi lần xuất thành công đều có audit log (người, thời gian, loại báo cáo)', '- AC-US10-2
- AC-TS02-4
- Ma trận phân quyền (AC-US03-4)', 39),
('AC-US11-1', 'US-11', 'Given đang xem một căn hộ, When thêm ghi chú (nội dung, loại: sửa chữa/khiếu nại/khác), Then ghi chú được lưu kèm người ghi và thời gian.', '- Test pass: thêm ghi chú đủ nội dung và loại → lưu kèm người ghi và thời gian', '- AC-US05-1
- AC-US01-1 (xác định người ghi)', 40),
('AC-US11-2', 'US-11', 'Given căn hộ có nhiều ghi chú, When xem danh sách ghi chú, Then hiển thị mới nhất trước; ghi chú không xuất hiện trong báo cáo gửi cơ quan chức năng.', '- Test pass: ghi chú mới nhất hiện trên cùng
- Ghi chú không xuất hiện trong báo cáo gửi cơ quan chức năng', '- AC-US11-1
- AC-US10-2', 41),
('AC-US12-1', 'US-12', 'Given hộ có chủ hộ A, When chọn nhân khẩu B làm chủ hộ mới, Then chủ hộ là B, A giữ lại với quan hệ cập nhật và lịch sử đổi chủ hộ được lưu (ngày, người thực hiện).', '- Test pass: đổi chủ hộ A → B: chủ hộ là B, A giữ lại với quan hệ cập nhật; lịch sử đổi chủ hộ lưu ngày và người thực hiện
- Vẫn đảm bảo mỗi hộ chỉ có 1 chủ hộ; ghi audit log', '- AC-US07-1, AC-US07-2
- BQT xác nhận nhu cầu đổi chủ hộ (ghi chú US-12)
- AC-TS02-1', 42),
('AC-US12-2', 'US-12', 'Given hộ đã đổi chủ hộ, When xem lịch sử đóng phí của hộ, Then các kỳ phí trước khi đổi chủ hộ vẫn hiển thị đầy đủ.', '- Test pass: sau khi đổi chủ hộ, các kỳ phí trước đó vẫn hiển thị đủ và số tiền không đổi', '- AC-US12-1
- AC-US18-1, AC-US26-1 (dữ liệu lịch sử phí)', 43),
('AC-US13-1', 'US-13', 'Given đăng nhập hợp lệ, When tạo khoản ''Phí dịch vụ'' với đơn giá trong khoảng 2.500–16.500 đ/m²/tháng, Then khoản thu được lưu với loại Bắt buộc; đơn giá ngoài khoảng này hiển thị cảnh báo.', '- Test pass: tạo Phí dịch vụ trong khoảng 2.500–16.500 đ/m²/tháng → lưu loại Bắt buộc; ngoài khoảng → cảnh báo
- Kiểm tra giá trị biên 2.500 và 16.500', '- AC-US01-1
- Bảng khoản thu trong MySQL
- Khoảng đơn giá theo đề bài', 44),
('AC-US13-2', 'US-13', 'Given khoản ''Phí quản lý'', When nhập đơn giá dưới 7.000 đ/m², Then hệ thống cảnh báo đơn giá thấp hơn mức tối thiểu.', '- Test pass: Phí quản lý < 7.000 đ/m² → cảnh báo thấp hơn mức tối thiểu; đúng 7.000 thì không cảnh báo', '- AC-US13-1', 45),
('AC-US13-3', 'US-13', 'Given khoản thu đã có đơn giá cũ, When lưu đơn giá mới kèm ngày hiệu lực, Then các kỳ phí đã chốt trước ngày hiệu lực không đổi và đơn giá cũ được lưu trong lịch sử.', '- Test pass: đơn giá mới có ngày hiệu lực; kỳ đã chốt trước ngày đó không đổi; đơn giá cũ xem được trong lịch sử
- Ghi audit log', '- AC-US13-1
- AC-US16-4 (cơ chế khóa/chốt kỳ phí)
- AC-TS02-1', 46),
('AC-US13-4', 'US-13', 'Given danh mục khoản thu, When mở danh sách, Then hiển thị tên khoản, loại (Bắt buộc/Tự nguyện), đơn giá hiện hành, trạng thái.', '- Test pass: danh mục hiện đủ tên khoản, loại (Bắt buộc/Tự nguyện), đơn giá hiện hành, trạng thái', '- AC-US13-1
- AC-US14-1', 47),
('AC-US14-1', 'US-14', 'Given đăng nhập hợp lệ, When tạo khoản ''Quỹ khuyến học'' với tên, thời hạn nộp, đối tượng áp dụng (tất cả hộ hoặc danh sách hộ chọn), Then khoản thu xuất hiện trong danh mục với loại Tự nguyện.', '- Test pass: tạo quỹ với tên, thời hạn, đối tượng (tất cả hộ hoặc danh sách chọn) → xuất hiện trong danh mục với loại Tự nguyện', '- AC-US05-1 (danh sách hộ để chọn đối tượng)
- AC-US13-1 (danh mục khoản thu)', 48),
('AC-US14-2', 'US-14', 'Given thời hạn nộp trước ngày hiện tại, When bấm Lưu, Then hệ thống hiển thị cảnh báo thời hạn đã qua và yêu cầu xác nhận.', '- Test pass: thời hạn trước ngày hiện tại → hiện cảnh báo; chỉ lưu sau khi người dùng xác nhận', '- AC-US14-1', 49),
('AC-US14-3', 'US-14', 'Given khoản đóng góp tự nguyện, When xem công nợ của hộ, Then khoản tự nguyện không bị tính vào số nợ đọng bắt buộc.', '- Test pass: số nợ đọng bắt buộc của hộ không bao gồm khoản tự nguyện', '- AC-US14-1
- AC-US18-1 (công nợ phí bắt buộc)', 50),
('AC-US14-4', 'US-14', 'Given khoản thu đã có người nộp, When bấm Xóa, Then hệ thống chặn xóa và chỉ cho phép Đóng khoản thu (ngừng nhận).', '- Test pass: khoản đã có người nộp → chặn xóa, chỉ cho Đóng (ngừng nhận); khoản đã đóng không nhận thêm số tiền
- Ghi audit log', '- AC-US14-1
- AC-US22-1 (nhập số tiền đóng góp)
- AC-TS02-1', 51),
('AC-US15-1', 'US-15', 'Given danh mục kỳ 09/2026 đã có, When chọn ''Sao chép sang kỳ mới'' cho kỳ 10/2026, Then kỳ 10/2026 có cùng khoản thu và đơn giá hiện hành, chưa có số liệu nộp.', '- Test pass: sao chép kỳ 09/2026 sang 10/2026 → đúng danh sách khoản thu và đơn giá hiện hành, chưa có số liệu nộp', '- AC-US13-1, AC-US14-1
- Khái niệm kỳ thu/kỳ phí được định nghĩa trong CSDL', 52),
('AC-US15-2', 'US-15', 'Given kỳ đích đã có danh mục, When thực hiện sao chép, Then hệ thống cảnh báo và không ghi đè khi chưa được xác nhận.', '- Test pass: kỳ đích đã có danh mục → cảnh báo, không ghi đè khi chưa xác nhận', '- AC-US15-1', 53),
('AC-US15-3', 'US-15', 'Given đã sao chép sang kỳ mới, When sửa đơn giá một khoản trong kỳ mới, Then kỳ cũ không bị thay đổi.', '- Test pass: sửa đơn giá ở kỳ mới → kỳ cũ giữ nguyên (so sánh trước/sau)', '- AC-US15-1
- AC-US13-3', 54),
('AC-US16-1', 'US-16', 'Given hộ có diện tích 80 m², phí dịch vụ 5.000 đ/m², phí quản lý 7.000 đ/m², When chạy tính phí kỳ tháng, Then phí dịch vụ = 400.000 đ, phí quản lý = 560.000 đ, tổng = 960.000 đ.', '- Test pass: hộ 80 m², 5.000 và 7.000 đ/m² → phí dịch vụ 400.000, phí quản lý 560.000, tổng 960.000 đ
- Có test đơn vị cho công thức tính', '- AC-US05-1 (diện tích hộ)
- AC-US13-1, AC-US13-2 (đơn giá khoản thu)', 55),
('AC-US16-2', 'US-16', 'Given nhiều hộ trong hệ thống, When chạy ''Tính phí kỳ'' (kể cả chạy lại), Then mỗi hộ có đúng một bản ghi phí cho kỳ đó, không tạo bản ghi trùng.', '- Test pass: chạy tính phí nhiều lần, nhiều hộ → mỗi hộ đúng 1 bản ghi/kỳ
- Ràng buộc UNIQUE (hộ, kỳ) ở CSDL', '- AC-US16-1', 56),
('AC-US16-3', 'US-16', 'Given hộ chưa có diện tích hợp lệ, When chạy tính phí, Then hệ thống bỏ qua hộ đó và liệt kê trong danh sách lỗi.', '- Test pass: hộ thiếu diện tích hợp lệ bị bỏ qua và nằm trong danh sách lỗi; các hộ khác vẫn được tính', '- AC-US16-1
- AC-US05-1', 57),
('AC-US16-4', 'US-16', 'Given kỳ phí đã khóa, When yêu cầu tính lại, Then hệ thống từ chối; số tiền đã thu không bị thay đổi.', '- Test pass: kỳ đã khóa → từ chối tính lại, số tiền đã thu không đổi
- Ghi audit log', '- AC-US16-1
- AC-US18-1 (dữ liệu đã thu để kiểm tra)
- AC-TS02-1', 58),
('AC-US17-1', 'US-17', 'Given kỳ đã tính phí, When chọn một hộ và bấm In thông báo, Then thông báo có tên chủ hộ, số phòng, kỳ, từng khoản và số tiền, tổng cộng, hạn nộp.', '- Test pass: thông báo in có đủ tên chủ hộ, số phòng, kỳ, từng khoản và số tiền, tổng cộng, hạn nộp; khớp số liệu tính phí
- Bản in tiếng Việt không lỗi font', '- AC-US16-1
- AC-TS07-3', 59),
('AC-US17-2', 'US-17', 'Given nhiều hộ được chọn, When in hàng loạt, Then xuất một file PDF, mỗi hộ một trang.', '- Test pass: chọn nhiều hộ → 1 file PDF, mỗi hộ một trang, đủ số hộ đã chọn', '- AC-US17-1', 60),
('AC-US18-1', 'US-18', 'Given hộ có phí kỳ 10/2026 ở trạng thái Chưa nộp, When Thủ quỹ ghi nhận nộp đủ (số tiền, ngày nộp, hình thức tiền mặt/chuyển khoản), Then trạng thái chuyển Đã nộp và lưu tên người thu.', '- Test pass: ghi nhận nộp đủ → trạng thái Đã nộp, lưu tên người thu, ngày nộp, hình thức nộp
- Số tiền khớp phí của kỳ', '- AC-US16-1 (phí kỳ đã được tính)
- AC-US01-1
- Bảng giao dịch thu phí trong MySQL', 61),
('AC-US18-2', 'US-18', 'Given khoản phí đã ở trạng thái Đã nộp, When ghi nhận nộp lần nữa cho cùng kỳ, Then hệ thống cảnh báo trùng và không tạo giao dịch mới nếu chưa xác nhận.', '- Test pass: ghi nhận lần hai cho cùng kỳ → cảnh báo trùng, không tạo giao dịch khi chưa xác nhận', '- AC-US18-1', 62),
('AC-US18-3', 'US-18', 'Given danh sách theo kỳ, When lọc ''Chưa nộp'', Then chỉ hiển thị các hộ còn chưa nộp đủ.', '- Test pass: lọc ''Chưa nộp'' chỉ hiện các hộ chưa nộp đủ (gồm hộ nộp một phần)', '- AC-US18-1
- AC-US19-1', 63),
('AC-US18-4', 'US-18', 'Given Thủ quỹ đã chọn hộ cần thu, When thực hiện ghi nhận nộp phí, Then hoàn tất trong tối đa 3 lần bấm/chọn tính từ khi chọn hộ.', '- Test pass: đếm thao tác từ lúc chọn hộ đến khi hoàn tất ≤ 3 lần bấm/chọn
- Xác nhận lại khi UAT với Thủ quỹ', '- AC-US18-1
- AC-US25-5 (mở hộ từ kết quả tìm kiếm)', 64),
('AC-US19-1', 'US-19', 'Given hộ có phí kỳ 960.000 đ, When nhận 500.000 đ, Then trạng thái là Nộp một phần và còn nợ 460.000 đ.', '- Test pass: phí 960.000 đ, nhận 500.000 đ → trạng thái Nộp một phần, còn nợ 460.000 đ', '- AC-US18-1
- AC-US16-1', 65),
('AC-US19-2', 'US-19', 'Given hộ còn nợ 460.000 đ, When nhận thêm 460.000 đ, Then trạng thái chuyển Đã nộp và số nợ bằng 0.', '- Test pass: nhận thêm 460.000 đ → trạng thái Đã nộp, số nợ bằng 0', '- AC-US19-1', 66),
('AC-US19-3', 'US-19', 'Given hộ nộp 1.000.000 đ cho khoản 960.000 đ, When ghi nhận giao dịch, Then phần dư 40.000 đ được ghi là khoản nộp trước và hệ thống hỏi có chuyển sang kỳ sau hay không.', '- Test pass: nộp 1.000.000 đ cho 960.000 đ → phần dư 40.000 đ ghi là khoản nộp trước; hệ thống hỏi có chuyển sang kỳ sau không
- Tổng tiền các kỳ không bị lệch', '- AC-US18-1
- AC-US16-2 (có kỳ phí kế tiếp để chuyển)', 67),
('AC-US20-1', 'US-20', 'Given giao dịch nộp phí đã được ghi nhận, When bấm In biên lai, Then biên lai có số biên lai duy nhất, ngày, tên chủ hộ, số phòng, kỳ, khoản thu, số tiền, người thu.', '- Test pass: biên lai có số duy nhất, ngày, tên chủ hộ, số phòng, kỳ, khoản thu, số tiền, người thu
- Mẫu biên lai được BQT xác nhận; bản in tiếng Việt không lỗi font', '- AC-US18-1
- Mẫu biên lai và dòng ký nhận (ghi chú US-20)
- AC-TS07-2', 68),
('AC-US20-2', 'US-20', 'Given biên lai đã in, When in lại, Then bản in ghi chú ''Bản sao'' và không tạo giao dịch mới.', '- Test pass: in lại có ghi chú ''Bản sao''; không tạo giao dịch mới, không đổi số biên lai và số tiền', '- AC-US20-1', 69),
('AC-US20-3', 'US-20', 'Given nhiều biên lai được tạo, When kiểm tra số biên lai, Then số biên lai tăng liên tục và không trùng nhau.', '- Test pass: tạo nhiều biên lai (gồm cả đồng thời từ 2 máy) → số tăng liên tục, không trùng
- Ràng buộc UNIQUE số biên lai ở CSDL', '- AC-US20-1
- NFR-009 (nhiều máy dùng chung một MySQL)', 70),
('AC-US21-1', 'US-21', 'Given biên lai hợp lệ, When Admin hủy và nhập lý do, Then biên lai chuyển Đã hủy, khoản phí liên quan quay về trạng thái chưa nộp và ghi audit log.', '- Test pass: Admin hủy biên lai kèm lý do bắt buộc → trạng thái Đã hủy, khoản phí quay về chưa nộp
- Audit log ghi người hủy và lý do', '- AC-US20-1
- AC-TS02-1
- Vai trò Admin (AC-US03-1)', 71),
('AC-US21-2', 'US-21', 'Given tài khoản Thủ quỹ, When thử hủy biên lai, Then  yêu cầu Admin xác nhận.', '- Test pass: Thủ quỹ thử hủy → hệ thống yêu cầu Admin xác nhận; biên lai chưa bị hủy cho đến khi Admin xác nhận', '- AC-US21-1
- Ma trận phân quyền (AC-US03-4)', 72),
('AC-US21-3', 'US-21', 'Given biên lai đã hủy, When xem lịch sử, Then biên lai vẫn hiển thị với trạng thái Đã hủy, không khôi phục hay xóa được.', '- Test pass: biên lai đã hủy vẫn hiện trong lịch sử với trạng thái Đã hủy; không có thao tác khôi phục hay xóa', '- AC-US21-1', 73),
('AC-US22-1', 'US-22', 'Given khoản ''Quỹ vì người nghèo'', When nhập 20.000 đ cho hộ A và 100.000 đ cho hộ B, Then hệ thống lưu số tiền riêng cho từng hộ.', '- Test pass: nhập 20.000 đ cho hộ A và 100.000 đ cho hộ B → lưu riêng số tiền từng hộ', '- AC-US14-1 (khoản đóng góp đã tạo)
- AC-US05-1', 74),
('AC-US22-2', 'US-22', 'Given ô số tiền, When nhập số âm hoặc ký tự không phải số, Then hệ thống báo lỗi và không lưu.', '- Test pass: nhập số âm hoặc ký tự không phải số → báo lỗi, không lưu', '- AC-US22-1', 75),
('AC-US22-3', 'US-22', 'Given hộ không đóng góp, When để trống hoặc nhập 0, Then không tạo bản ghi nợ và hộ hiển thị ''Không đóng''.', '- Test pass: để trống hoặc nhập 0 → không tạo bản ghi nợ, hộ hiển thị ''Không đóng''', '- AC-US22-1
- AC-US14-3', 76),
('AC-US22-4', 'US-22', 'Given đã nhập số tiền cho nhiều hộ, When xem tổng quỹ, Then tổng bằng tổng số tiền từng hộ.', '- Test pass: tổng quỹ bằng tổng số tiền từng hộ (đối chiếu bằng truy vấn SQL)', '- AC-US22-1', 77),
('AC-US23-1', 'US-23', 'Given lưới nhập (hàng = hộ, cột = các quỹ), When nhập số liệu, Then di chuyển ô bằng Tab/Enter/phím mũi tên và lưu một lần cho tất cả.', '- Test pass: Tab/Enter/phím mũi tên di chuyển đúng ô; một lần Lưu ghi toàn bộ lưới', '- AC-US22-1
- AC-US14-1', 78),
('AC-US23-2', 'US-23', 'Given dữ liệu sao chép từ Excel, When dán vào lưới, Then dữ liệu điền đúng thứ tự ô; ô lỗi được tô đỏ kèm lý do.', '- Test pass: dán dữ liệu từ Excel điền đúng thứ tự ô; ô lỗi tô đỏ kèm lý do', '- AC-US23-1
- AC-US22-2 (quy tắc kiểm tra số tiền)', 79),
('AC-US23-3', 'US-23', 'Given 30 hộ × 3 quỹ cần nhập, When Thủ quỹ nhập thử khi UAT, Then hoàn tất trong ≤ 5 phút.', '- UAT đạt: Thủ quỹ nhập 30 hộ × 3 quỹ hoàn tất ≤ 5 phút; có biên bản UAT', '- AC-US23-1, AC-US23-2
- Người dùng tham gia UAT (xem AC-TS06-2)', 80),
('AC-US23-4', 'US-23', 'Given lô dữ liệu có dòng lỗi, When bấm Lưu, Then toàn bộ lô không được lưu (all-or-nothing) và hiển thị danh sách dòng lỗi để sửa.', '- Test pass: lô có dòng lỗi → không lưu dòng nào (rollback); hiện danh sách dòng lỗi để sửa', '- AC-US23-1
- AC-TS03-3 (cơ chế transaction/rollback)', 81),
('AC-US24-1', 'US-24', 'Given hộ quá hạn nộp có SĐT/email, When đến ngày nhắc, Then hệ thống gửi tin nhắn/email theo mẫu và ghi log gửi.', '- Test pass: hộ quá hạn có SĐT/email nhận tin theo mẫu vào đúng ngày nhắc; có log gửi
- Ngoài phạm vi v1.0 (Won''t) – thực hiện ở roadmap v2.0', '- Dịch vụ SMS/email bên ngoài và mẫu tin nhắn
- AC-US18-1 (trạng thái quá hạn)
- AC-US17-1 (hạn nộp trên thông báo)', 82),
('AC-US24-2', 'US-24', 'Given gửi thất bại, When xem log gửi, Then trạng thái Lỗi được hiển thị và cho phép gửi lại.', '- Test pass: gửi thất bại → log hiện trạng thái Lỗi và cho phép gửi lại', '- AC-US24-1', 83),
('AC-US25-1', 'US-25', 'Given có ít nhất một hộ, When nhập một phần tên chủ hộ (không phân biệt hoa/thường, có hoặc không dấu), Then hiển thị danh sách các hộ khớp.', '- Test pass: tìm theo một phần tên chủ hộ, không phân biệt hoa/thường, có hoặc không dấu → ra đúng danh sách hộ', '- AC-US05-1', 84),
('AC-US25-2', 'US-25', 'Given có ít nhất một hộ, When nhập số phòng hoặc một phần SĐT, Then hiển thị đúng các hộ khớp.', '- Test pass: tìm theo số phòng hoặc một phần SĐT → ra đúng các hộ khớp', '- AC-US05-1', 85),
('AC-US25-3', 'US-25', 'Given CSDL mẫu ≥ 500 hộ và ≥ 2.000 nhân khẩu, When tìm kiếm, Then kết quả hiển thị trong ≤ 2 giây.', '- Test hiệu năng: trên CSDL mẫu ≥ 500 hộ, ≥ 2.000 nhân khẩu, kết quả hiển thị ≤ 2 giây', '- AC-US25-1, AC-US25-2
- AC-TS04-1 (bộ dữ liệu mẫu)
- AC-TS04-2 (chỉ mục CSDL)', 86),
('AC-US25-4', 'US-25', 'Given không có hộ nào khớp, When tìm kiếm, Then hiển thị ''Không tìm thấy'' kèm gợi ý kiểm tra lại từ khóa.', '- Test pass: không có hộ khớp → hiện ''Không tìm thấy'' kèm gợi ý kiểm tra lại từ khóa', '- AC-US25-1', 87),
('AC-US25-5', 'US-25', 'Given danh sách kết quả, When chọn một hộ, Then mở thông tin hộ cùng phí kỳ hiện tại để thu ngay.', '- Test pass: chọn một hộ → mở thông tin hộ cùng phí kỳ hiện tại để thu ngay', '- AC-US25-1
- AC-US16-1
- AC-US18-1', 88),
('AC-US26-1', 'US-26', 'Given một hộ trong hệ thống, When chọn năm 2026, Then hiển thị các khoản đã đóng (kỳ, khoản, số tiền, ngày nộp, số biên lai) và tổng cộng.', '- Test pass: chọn năm 2026 → liệt kê đủ kỳ, khoản, số tiền, ngày nộp, số biên lai và tổng cộng đúng', '- AC-US18-1
- AC-US20-1', 89),
('AC-US26-2', 'US-26', 'Given lịch sử đóng phí đang hiển thị, When bấm In/Xuất, Then in được lịch sử của hộ trên một trang A4.', '- Test pass: in/xuất lịch sử của hộ vừa một trang A4, không cắt cột', '- AC-US26-1
- AC-TS07-3', 90),
('AC-US26-3', 'US-26', 'Given có biên lai đã hủy, When xem tổng cộng, Then tổng chỉ tính các biên lai hợp lệ.', '- Test pass: biên lai đã hủy không được tính vào tổng cộng', '- AC-US26-1
- AC-US21-1', 91),
('AC-US27-1', 'US-27', 'Given đã có dữ liệu thu, When chọn tháng 10/2026 hoặc năm 2026, Then tổng thu bằng tổng các giao dịch hợp lệ trong kỳ đã chọn.', '- Test pass: tổng thu theo tháng/năm bằng tổng giao dịch hợp lệ (đối chiếu bằng SQL), không tính biên lai đã hủy', '- AC-US18-1, AC-US19-1
- AC-US21-1', 92),
('AC-US27-2', 'US-27', 'Given kỳ đã chọn có hộ chưa nộp đủ, When xem danh sách nợ đọng, Then liệt kê số phòng, chủ hộ, SĐT, số tiền nợ, số kỳ nợ, sắp xếp theo số nợ giảm dần.', '- Test pass: danh sách nợ đọng đủ cột, sắp xếp theo số nợ giảm dần, khớp công nợ từng hộ', '- AC-US16-1
- AC-US18-1, AC-US19-1', 93),
('AC-US27-3', 'US-27', 'Given một khoản đóng góp tự nguyện, When xem thống kê quỹ, Then hiển thị số hộ đã đóng/số hộ áp dụng (%) và tổng thu.', '- Test pass: số hộ đã đóng/số hộ áp dụng (%) và tổng thu đúng với dữ liệu quỹ', '- AC-US14-1
- AC-US22-1', 94),
('AC-US27-4', 'US-27', 'Given bảng thống kê đang hiển thị, When bấm Xuất Excel, Then số liệu trong file khớp 100% với dữ liệu gốc khi đối chiếu mẫu.', '- Test pass: đối chiếu mẫu số liệu file Excel với dữ liệu gốc, khớp 100%', '- AC-US27-1, AC-US27-2, AC-US27-3
- AC-TS07-3', 95),
('AC-US28-1', 'US-28', 'Given khoản quỹ tự nguyện có số liệu, When chọn ''Xuất theo mẫu UBND phường'', Then file có đúng tiêu đề, thứ tự cột và định dạng theo mẫu đã được UBND phường xác nhận.', '- Test pass: file xuất đúng tiêu đề, thứ tự cột và định dạng theo mẫu UBND phường đã xác nhận
- Có xác nhận mẫu bằng văn bản/email', '- Mẫu chính thức của UBND phường Khương Đình (ghi chú US-28)
- AC-US22-1', 96),
('AC-US28-2', 'US-28', 'Given danh sách hộ góp quỹ, When xem file xuất, Then mỗi hộ một dòng, số thứ tự liên tục, có tổng cộng từng quỹ ở cuối.', '- Test pass: mỗi hộ một dòng, STT liên tục, có tổng cộng từng quỹ ở cuối; tổng khớp AC-US22-4', '- AC-US28-1
- AC-US22-4', 97),
('AC-US28-3', 'US-28', 'Given file đã xuất, When in thử, Then vừa khổ giấy A4 ngang, không bị cắt cột.', '- Test pass: in thử vừa khổ A4 ngang, không bị cắt cột', '- AC-US28-1', 98),
('AC-US29-1', 'US-29', 'Given quý 3/2026 đã có dữ liệu, When chọn ''Báo cáo công khai quý'', Then hiển thị tổng thu từng khoản, số hộ đã nộp/chưa nộp và không lộ CCCD, SĐT.', '- Test pass: báo cáo quý 3/2026 hiện tổng thu từng khoản, số hộ đã/chưa nộp; không hiển thị CCCD, SĐT', '- AC-US27-1
- BQT quyết định nội dung công khai và việc hiện tên hộ (ghi chú US-29)', 99),
('AC-US29-2', 'US-29', 'Given báo cáo công khai đang hiển thị, When bấm In, Then in được trên giấy A4 phù hợp để dán bảng tin.', '- Test pass: in được trên giấy A4, đọc rõ, phù hợp dán bảng tin', '- AC-US29-1', 100),
('AC-US29-3', 'US-29', 'Given báo cáo công khai và thống kê tháng, When đối chiếu tổng, Then số liệu khớp với US-27.', '- Test pass: tổng của báo cáo quý khớp thống kê tháng (US-27) cho cùng kỳ', '- AC-US29-1
- AC-US27-1', 101),
('AC-US30-1', 'US-30', 'Given cư dân có tài khoản/mã hộ trên cổng cư dân, When đăng nhập và mở lịch sử phí, Then chỉ thấy lịch sử của hộ mình.', '- Test pass: cư dân đăng nhập chỉ thấy lịch sử phí của hộ mình
- Ngoài phạm vi v1.0 (Won''t) – cổng cư dân thực hiện sau', '- Cổng cư dân (web/app) – ngoài phạm vi v1.0
- Cơ chế tài khoản/mã hộ cho cư dân
- AC-US26-1', 102),
('AC-US30-2', 'US-30', 'Given cư dân đã đăng nhập, When cố truy cập dữ liệu của hộ khác, Then hệ thống từ chối.', '- Test pass: cố truy cập dữ liệu hộ khác (đổi mã hộ/ID) → bị từ chối', '- AC-US30-1', 103),
('AC-US31-1', 'US-31', 'Given hộ đăng ký 1 xe máy và 1 ô tô, When tính phí tháng, Then phí gửi xe = 70.000 + 1.200.000 = 1.270.000 đ.', '- Test pass: 1 xe máy + 1 ô tô → phí gửi xe = 70.000 + 1.200.000 = 1.270.000 đ
- Ngoài phạm vi v1.0 (Won''t) – roadmap v2.0', '- Bảng phương tiện đăng ký của hộ
- AC-US05-1
- AC-US16-1 (cơ chế tính phí tháng)', 104),
('AC-US31-2', 'US-31', 'Given hộ thêm hoặc ngừng gửi xe giữa tháng, When tính phí tháng đó, Then phí được tính theo quy tắc BQT đã xác nhận.', '- Test pass: thêm/ngừng gửi xe giữa tháng → phí tính đúng theo quy tắc BQT đã xác nhận', '- AC-US31-1
- BQT xác nhận quy tắc tính giữa tháng (ghi chú US-31)', 105),
('AC-US31-3', 'US-31', 'Given biển số xe đã đăng ký, When đăng ký thêm xe cùng biển số, Then hệ thống báo trùng và không lưu.', '- Test pass: đăng ký biển số trùng → báo trùng, không lưu', '- AC-US31-1', 106),
('AC-US32-1', 'US-32', 'Given thông báo tiền điện của hộ A là 350.000 đ, When Thủ quỹ nhập số tiền và kỳ, Then khoản ''Điện'' được ghi cho hộ A trong kỳ đó.', '- Test pass: nhập 350.000 đ tiền điện cho hộ A trong kỳ → khoản ''Điện'' ghi đúng hộ và kỳ
- Ngoài phạm vi v1.0 (Won''t) – roadmap v2.0', '- Thông báo tiền điện/nước/internet từ công ty dịch vụ
- AC-US16-1 (kỳ phí)
- AC-US18-1', 107),
('AC-US32-2', 'US-32', 'Given đã thu hộ nhiều hộ, When xem thống kê thu hộ, Then tổng thu hộ được thống kê riêng theo từng nhà cung cấp.', '- Test pass: thống kê thu hộ tách riêng theo từng nhà cung cấp; tổng khớp dữ liệu', '- AC-US32-1
- AC-US27-1', 108),
('AC-US32-3', 'US-32', 'Given nhiều hộ cần nhập, When dùng lưới nhập hàng loạt, Then nhập được nhiều hộ cùng lúc như US-23.', '- Test pass: nhập nhiều hộ cùng lúc bằng lưới, hành vi giống US-23', '- AC-US32-1
- AC-US23-1', 109),
('AC-TS01-1', 'TS-01', 'Given MySQL server đang hoạt động, When đến giờ sao lưu đã cấu hình (mặc định 23:00 hằng ngày), Then tạo file backup đầy đủ có tên chứa ngày giờ.', '- Test pass: đến giờ cấu hình (mặc định 23:00) tạo file backup đầy đủ, tên chứa ngày giờ
- Giờ chạy cấu hình được', '- MySQL server đang hoạt động
- Nơi lưu backup và quyền ghi (NFR-002)', 110),
('AC-TS01-2', 'TS-01', 'Given sao lưu hoàn tất, When kiểm tra lưu trữ, Then giữ ít nhất 30 bản gần nhất và ghi log thành công/thất bại.', '- Test pass: giữ ít nhất 30 bản gần nhất (mô phỏng > 30 ngày); log ghi thành công/thất bại', '- AC-TS01-1', 111),
('AC-TS01-3', 'TS-01', 'Given sao lưu thất bại, When Admin đăng nhập lần kế tiếp, Then hệ thống hiển thị cảnh báo sao lưu lỗi.', '- Test pass: giả lập backup lỗi → Admin đăng nhập lần kế tiếp thấy cảnh báo', '- AC-TS01-1
- AC-US01-1', 112),
('AC-TS01-4', 'TS-01', 'Given một bản backup, When khôi phục lên CSDL thử nghiệm, Then dữ liệu khớp bản gốc (đã kiểm thử khôi phục ≥ 1 lần trước khi phát hành).', '- Test pass: khôi phục backup lên CSDL thử nghiệm, dữ liệu khớp bản gốc (so sánh số dòng/checksum)
- Đã khôi phục thử ≥ 1 lần trước phát hành; lưu biên bản', '- AC-TS01-1
- Máy/CSDL thử nghiệm', 113),
('AC-TS02-1', 'TS-02', 'Given người dùng xóa hộ, sửa số tiền thu hoặc hủy biên lai, When thao tác hoàn tất, Then ghi log gồm người thực hiện, thời gian, loại thao tác, đối tượng, giá trị cũ và mới.', '- Test pass: xóa hộ, sửa số tiền thu, hủy biên lai đều có log đủ người, thời gian, loại thao tác, đối tượng, giá trị cũ/mới
- DoD chung: mọi chức năng sửa/xóa dữ liệu về sau phải ghi audit log', '- Bảng audit log trong MySQL
- AC-US01-1 (xác định người thực hiện)', 114),
('AC-TS02-2', 'TS-02', 'Given Admin mở audit log, When lọc theo người, thời gian, loại thao tác, Then hiển thị đúng các bản ghi khớp bộ lọc.', '- Test pass: lọc theo người, thời gian, loại thao tác trả đúng bản ghi; chỉ Admin truy cập được', '- AC-TS02-1', 115),
('AC-TS02-3', 'TS-02', 'Given audit log đã có dữ liệu, When tìm cách sửa hoặc xóa log từ giao diện, Then không có chức năng nào cho phép (kể cả Admin).', '- Test pass: rà soát giao diện – không có chức năng sửa/xóa log, kể cả với Admin', '- AC-TS02-2', 116),
('AC-TS02-4', 'TS-02', 'Given người dùng xuất báo cáo chứa dữ liệu cá nhân, When xuất thành công, Then audit log ghi nhận lần xuất.', '- Test pass: mỗi lần xuất báo cáo chứa dữ liệu cá nhân đều có bản ghi log', '- AC-TS02-1
- AC-US10-2', 117),
('AC-TS03-1', 'TS-03', 'Given mất kết nối tới MySQL server, When thao tác cần truy cập dữ liệu, Then hiển thị hộp thoại tiếng Việt ''Không kết nối được máy chủ dữ liệu'' trong ≤ 10 giây và ứng dụng không treo.', '- Test pass: ngắt MySQL → hộp thoại tiếng Việt ''Không kết nối được máy chủ dữ liệu'' trong ≤ 10 giây; ứng dụng không treo', '- Lớp truy cập dữ liệu dùng chung (có connection timeout)
- NFR-007', 118),
('AC-TS03-2', 'TS-03', 'Given kết nối đã khôi phục, When bấm Thử lại, Then tiếp tục làm việc được mà không phải khởi động lại.', '- Test pass: MySQL chạy lại → bấm Thử lại tiếp tục làm việc được, không cần khởi động lại ứng dụng', '- AC-TS03-1', 119),
('AC-TS03-3', 'TS-03', 'Given đang lưu dữ liệu thì mất kết nối, When thao tác Lưu thất bại, Then không ghi dữ liệu nửa chừng (rollback) và nội dung form vẫn còn để lưu lại.', '- Test pass: ngắt kết nối khi đang lưu → rollback, không ghi nửa chừng; form giữ nguyên nội dung để lưu lại', '- AC-TS03-1
- Transaction ở các chức năng lưu dữ liệu (US-05, US-18)', 120),
('AC-TS04-1', 'TS-04', 'Given CSDL mẫu ≥ 500 hộ, ≥ 2.000 nhân khẩu, ≥ 12 kỳ phí, When chạy ≥ 50 lần tìm kiếm cư dân, Then thời gian phản hồi ≤ 2 giây ở ≥ 95% số lần.', '- Test hiệu năng: ≥ 50 lần tìm kiếm trên CSDL mẫu, ≥ 95% lần ≤ 2 giây; lưu lại kết quả đo', '- Bộ dữ liệu mẫu ≥ 500 hộ, ≥ 2.000 nhân khẩu, ≥ 12 kỳ phí
- AC-US25-1
- AC-TS04-2', 121),
('AC-TS04-2', 'TS-04', 'Given các bảng hộ và nhân khẩu, When kiểm tra thiết kế CSDL, Then có chỉ mục trên tên chủ hộ, số phòng, SĐT, CCCD.', '- Review script CSDL: có chỉ mục trên tên chủ hộ, số phòng, SĐT, CCCD (EXPLAIN xác nhận có dùng chỉ mục)', '- Thiết kế bảng hộ và nhân khẩu (US-05, US-07)', 122),
('AC-TS04-3', 'TS-04', 'Given CSDL mẫu như trên, When mở màn hình thống kê tháng, Then hiển thị trong ≤ 5 giây (đề xuất của nhóm).', '- Test hiệu năng: mở màn hình thống kê tháng ≤ 5 giây trên CSDL mẫu', '- AC-US27-1
- Bộ dữ liệu mẫu như AC-TS04-1', 123),
('AC-TS05-1', 'TS-05', 'Given file Excel theo mẫu (số phòng, diện tích, chủ hộ, SĐT), When Admin chọn Nhập dữ liệu, Then hệ thống xem trước dữ liệu, báo dòng lỗi/trùng và chỉ nhập dòng hợp lệ sau khi xác nhận.', '- Test pass: nhập từ file mẫu → xem trước, báo dòng lỗi/trùng, chỉ nhập dòng hợp lệ sau khi Admin xác nhận', '- File Excel mẫu thực tế của BQT (ghi chú TS-05)
- AC-US05-1, AC-US06-1', 124),
('AC-TS05-2', 'TS-05', 'Given nhập xong, When xem kết quả, Then hiển thị tóm tắt số dòng đã nhập, bỏ qua, lỗi và ghi audit log.', '- Test pass: tóm tắt đúng số dòng đã nhập, bỏ qua, lỗi; có audit log', '- AC-TS05-1
- AC-TS02-1', 125),
('AC-TS05-3', 'TS-05', 'Given file thiếu cột bắt buộc, When chọn nhập, Then hệ thống từ chối và hướng dẫn tải file mẫu.', '- Test pass: file thiếu cột bắt buộc → từ chối và hướng dẫn tải file mẫu; file mẫu tải về được', '- AC-TS05-1', 126),
('AC-TS06-1', 'TS-06', 'Given màn hình chính, When thực hiện ''ghi nhận nộp phí'', Then mất tối đa 3 bước kể từ màn hình chính.', '- Test pass: đếm số bước từ màn hình chính đến ghi nhận nộp phí ≤ 3 trên luồng thực tế', '- AC-US18-1
- AC-US18-4', 127),
('AC-TS06-2', 'TS-06', 'Given ≥ 2 người dùng lớn tuổi tham gia UAT, When làm tác vụ chuẩn (tìm hộ → ghi nhận nộp → in biên lai), Then ≥ 80% hoàn thành không cần trợ giúp.', '- UAT đạt: ≥ 2 người lớn tuổi, ≥ 80% hoàn thành tìm hộ → ghi nhận nộp → in biên lai không cần trợ giúp; có biên bản UAT', '- AC-US25-1, AC-US18-1, AC-US20-1
- Người dùng lớn tuổi tham gia UAT', 128),
('AC-TS06-3', 'TS-06', 'Given có lỗi nhập liệu, When hệ thống thông báo, Then thông báo bằng tiếng Việt dễ hiểu, nêu cách sửa, không hiển thị mã lỗi kỹ thuật.', '- Test pass: rà soát mọi thông báo lỗi – tiếng Việt dễ hiểu, nêu cách sửa, không hiện mã lỗi kỹ thuật', '- Các chức năng có kiểm tra dữ liệu (US-05 … US-23)
- AC-TS07-1', 129),
('AC-TS07-1', 'TS-07', 'Given tên có dấu tiếng Việt, When lưu, hiển thị và xuất báo cáo, Then không bị mất dấu hoặc lỗi font (UTF-8, utf8mb4 trên MySQL).', '- Test pass: tên có dấu tiếng Việt lưu, hiển thị và xuất báo cáo đều không mất dấu
- CSDL dùng utf8mb4', '- Cấu hình MySQL utf8mb4 (NFR-008)', 130),
('AC-TS07-2', 'TS-07', 'Given số tiền 1270000, When hiển thị trên màn hình và biên lai, Then hiển thị ''1.270.000 đ''; ngày hiển thị dd/MM/yyyy.', '- Test pass: 1270000 hiển thị ''1.270.000 đ'' trên màn hình và biên lai; ngày hiển thị dd/MM/yyyy ở mọi màn hình', '- AC-TS07-1
- AC-US20-1', 131),
('AC-TS07-3', 'TS-07', 'Given báo cáo Excel/PDF được xuất, When mở bằng Excel/trình đọc PDF, Then không lỗi font và không tràn cột.', '- Test pass: mở file Excel/PDF xuất ra không lỗi font, không tràn cột', '- AC-TS07-1
- AC-US10-2, AC-US17-2', 132)
ON DUPLICATE KEY UPDATE criterion_id = qa_criterion.criterion_id;


INSERT INTO qa_nfr (nfr_id, requirement_text, raw_source, category, measurement, notes, source_row) VALUES
('NFR-001', 'Phân quyền theo vai trò: Admin (Trưởng ban) quản lý tài khoản và phân quyền; Thủ quỹ chỉ nhập liệu thu phí và tra cứu.', 'RAW-002', 'Bảo mật / Phân quyền', 'Thao tác ngoài quyền bị chặn 100% khi kiểm thử theo ma trận phân quyền', NULL, 4),
('NFR-002', 'Sao lưu tự động hằng ngày cơ sở dữ liệu MySQL và khôi phục được.', 'RAW-017', 'Độ tin cậy / Sao lưu', 'Backup hằng ngày; khôi phục thử thành công ≥ 1 lần trước release', NULL, 5),
('NFR-003', 'Giao diện Desktop trực quan, dễ dùng cho người lớn tuổi, thao tác nhập liệu nhanh, ít bước.', 'RAW-018', 'Khả dụng (Usability)', '≤ 3 bước ghi nhận nộp phí; ≥ 80% hoàn thành tác vụ chuẩn khi UAT', NULL, 6),
('NFR-004', 'Ghi audit log mọi thao tác dữ liệu quan trọng (xóa hộ, sửa số tiền thu, hủy biên lai): ai làm, lúc nào.', 'RAW-019', 'Truy vết / Audit', '100% thao tác thuộc danh sách có bản ghi log đầy đủ', NULL, 7),
('NFR-005', 'Thời gian phản hồi truy vấn tìm kiếm cư dân dưới 2 giây (Java Desktop + MySQL).', 'RAW-022', 'Hiệu năng', '≤ 2 giây ở ≥ 95% lần thử trên CSDL mẫu', NULL, 8),
('NFR-006', 'Cảnh báo khi nhập trùng số phòng hoặc trùng CCCD.', 'RAW-024', 'Toàn vẹn dữ liệu / Validation', 'Không thể lưu bản ghi trùng (ràng buộc UNIQUE + cảnh báo)', NULL, 9),
('NFR-007', 'Khi mất kết nối MySQL tạm thời, hiển thị lỗi rõ ràng, ứng dụng không treo/văng.', 'RAW-025', 'Độ tin cậy / Chịu lỗi', 'Thông báo ≤ 10 giây; không treo; rollback khi lưu dở', NULL, 10),
('NFR-008', 'Tiếng Việt có dấu (UTF-8/utf8mb4); tiền VNĐ; ngày dd/MM/yyyy.', 'RAW-035', 'Địa phương hóa', 'Không lỗi font trên màn hình, biên lai, báo cáo', NULL, 11),
('NFR-009', 'Công nghệ: ứng dụng Desktop Java (Swing/JavaFX), dữ liệu lưu tập trung trên MySQL server.', 'RAW-022', 'Ràng buộc kỹ thuật', 'Build chạy trên máy BQT; nhiều máy dùng chung một MySQL', NULL, 12)
ON DUPLICATE KEY UPDATE nfr_id = qa_nfr.nfr_id;


INSERT INTO qa_case (case_id, case_kind, title, environment, applicability, applicability_note, precondition, test_data, steps, expected_result, source_ref) VALUES
('AT-US01-1', 'ACCEPTANCE', 'Nhập đúng tên đăng nhập và mật khẩu', 'Java Swing và MySQL', 'READY', NULL, 'tài khoản hợp lệ đang hoạt động', 'Tạo qa_admin và qa_thuquy ở trạng thái Hoạt động. Mật khẩu do người kiểm thử đặt trong môi trường riêng.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Nhập đúng tên đăng nhập và mật khẩu.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'vào màn hình chính và chỉ thấy các chức năng đúng vai trò.', 'Elicitation.xlsx · Acceptance Criteria · dòng 4'),
('AT-US01-2', 'ACCEPTANCE', 'Bấm Đăng nhập', 'Java Swing và MySQL', 'READY', NULL, 'nhập sai tên đăng nhập hoặc mật khẩu', 'Tạo qa_admin và qa_thuquy ở trạng thái Hoạt động. Mật khẩu do người kiểm thử đặt trong môi trường riêng.
Chạy hai lần: tên đúng/mật khẩu sai; tên không tồn tại/mật khẩu bất kỳ. Đối chiếu cùng thông báo và trạng thái phiên.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Bấm Đăng nhập.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hiển thị thông báo lỗi chung ''Sai tên đăng nhập hoặc mật khẩu'' và không vào được hệ thống.', 'Elicitation.xlsx · Acceptance Criteria · dòng 5'),
('AT-US01-3', 'ACCEPTANCE', 'Mở bất kỳ chức năng quản lý nào', 'Java Swing và MySQL', 'READY', NULL, 'chưa đăng nhập', 'Tạo qa_admin và qa_thuquy ở trạng thái Hoạt động. Mật khẩu do người kiểm thử đặt trong môi trường riêng.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Mở bất kỳ chức năng quản lý nào.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống yêu cầu đăng nhập trước.', 'Elicitation.xlsx · Acceptance Criteria · dòng 6'),
('AT-US02-1', 'ACCEPTANCE', 'Nhập đúng mật khẩu cũ và mật khẩu mới hợp lệ (≥ 8 ký tự, khác mật khẩu cũ)', 'Java Swing và MySQL', 'PARTIAL', 'Bản Desktop kiểm tra độ dài và xác thực mật khẩu cũ. Cần kiểm tra riêng điều kiện khác mật khẩu cũ.', 'đã đăng nhập', 'Tài khoản qa_thuquy. Chuẩn bị mật khẩu hiện tại, mật khẩu mới dài ít nhất 8 ký tự và số điện thoại mẫu 0007000801.
Thử mật khẩu mới 7 ký tự và 8 ký tự. Thử dùng lại mật khẩu hiện tại. Sau lần đổi hợp lệ, đăng nhập lại bằng cả hai mật khẩu.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Nhập đúng mật khẩu cũ và mật khẩu mới hợp lệ (≥ 8 ký tự, khác mật khẩu cũ).
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'mật khẩu được đổi và lần đăng nhập sau phải dùng mật khẩu mới.', 'Elicitation.xlsx · Acceptance Criteria · dòng 7'),
('AT-US02-2', 'ACCEPTANCE', 'Nhập sai mật khẩu cũ rồi bấm Lưu', 'Java Swing và MySQL', 'READY', NULL, 'đã đăng nhập', 'Tài khoản qa_thuquy. Chuẩn bị mật khẩu hiện tại, mật khẩu mới dài ít nhất 8 ký tự và số điện thoại mẫu 0007000801.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Nhập sai mật khẩu cũ rồi bấm Lưu.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống báo lỗi và mật khẩu không thay đổi.', 'Elicitation.xlsx · Acceptance Criteria · dòng 8'),
('AT-US02-3', 'ACCEPTANCE', 'Sửa họ tên/SĐT/email của chính mình và bấm Lưu', 'Java Swing và MySQL', 'PARTIAL', 'Hồ sơ hiện có họ tên và điện thoại. Lược đồ hiện tại chưa có email.', 'đã đăng nhập', 'Tài khoản qa_thuquy. Chuẩn bị mật khẩu hiện tại, mật khẩu mới dài ít nhất 8 ký tự và số điện thoại mẫu 0007000801.
Tên mới Nguyễn Thị Ánh; số 0007000803; email test@example.invalid. Ghi lại vai trò trước/sau.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Sửa họ tên/SĐT/email của chính mình và bấm Lưu.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'thông tin được cập nhật; người dùng không tự sửa được vai trò của mình.', 'Elicitation.xlsx · Acceptance Criteria · dòng 9'),
('AT-US03-1', 'ACCEPTANCE', 'Tạo tài khoản mới với vai trò Thủ quỹ', 'Java Swing và MySQL', 'READY', NULL, 'đăng nhập bằng tài khoản Admin', 'Một tài khoản Admin; hai tài khoản Thủ quỹ đang hoạt động. Dùng đối tượng thử riêng khi khóa.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Tạo tài khoản mới với vai trò Thủ quỹ.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'tài khoản xuất hiện trong danh sách với trạng thái Hoạt động.', 'Elicitation.xlsx · Acceptance Criteria · dòng 10'),
('AT-US03-2', 'ACCEPTANCE', 'Truy cập màn hình quản lý tài khoản', 'Java Swing và MySQL', 'READY', NULL, 'đăng nhập bằng tài khoản Thủ quỹ', 'Một tài khoản Admin; hai tài khoản Thủ quỹ đang hoạt động. Dùng đối tượng thử riêng khi khóa.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Truy cập màn hình quản lý tài khoản.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống từ chối (không hiển thị menu hoặc báo không đủ quyền).', 'Elicitation.xlsx · Acceptance Criteria · dòng 11'),
('AT-US03-3', 'ACCEPTANCE', 'Người đó đăng nhập', 'Java Swing và MySQL', 'READY', NULL, 'Admin khóa một tài khoản', 'Một tài khoản Admin; hai tài khoản Thủ quỹ đang hoạt động. Dùng đối tượng thử riêng khi khóa.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Người đó đăng nhập.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống từ chối kèm thông báo tài khoản đã bị khóa.', 'Elicitation.xlsx · Acceptance Criteria · dòng 12'),
('AT-US03-4', 'ACCEPTANCE', 'Truy cập chức năng ngoài quyền theo ma trận phân quyền đã được BQT duyệt', 'Java Swing và MySQL', 'PARTIAL', 'Store kiểm tra vai trò; luồng từ chối chưa có nhật ký riêng cho lần truy cập bị chặn.', 'tài khoản Thủ quỹ', 'Một tài khoản Admin; hai tài khoản Thủ quỹ đang hoạt động. Dùng đối tượng thử riêng khi khóa.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Truy cập chức năng ngoài quyền theo ma trận phân quyền đã được BQT duyệt.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống chặn thao tác và ghi nhận vào audit log.', 'Elicitation.xlsx · Acceptance Criteria · dòng 13'),
('AT-US04-1', 'ACCEPTANCE', 'Nhân sự điền đủ họ tên, SĐT, tên đăng nhập, mật khẩu và gửi đăng ký', 'Java Swing và MySQL', 'READY', NULL, 'màn hình đăng nhập', 'Tại đầu mỗi ca tạo tài khoản, dùng tên qa_dangky_<mã_ca>. Ca trùng dùng lại tên đã có.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Nhân sự điền đủ họ tên, SĐT, tên đăng nhập, mật khẩu và gửi đăng ký.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'tài khoản được tạo ở trạng thái Chờ duyệt và chưa đăng nhập được.', 'Elicitation.xlsx · Acceptance Criteria · dòng 14'),
('AT-US04-2', 'ACCEPTANCE', 'Gửi đăng ký', 'Java Swing và MySQL', 'READY', NULL, 'tên đăng nhập đã tồn tại', 'Tại đầu mỗi ca tạo tài khoản, dùng tên qa_dangky_<mã_ca>. Ca trùng dùng lại tên đã có.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Gửi đăng ký.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống báo trùng và không tạo tài khoản.', 'Elicitation.xlsx · Acceptance Criteria · dòng 15'),
('AT-US04-3', 'ACCEPTANCE', 'Admin duyệt và gán vai trò', 'Java Swing và MySQL', 'READY', NULL, 'tài khoản đang Chờ duyệt', 'Tại đầu mỗi ca tạo tài khoản, dùng tên qa_dangky_<mã_ca>. Ca trùng dùng lại tên đã có.
Tạo hai tài khoản chờ duyệt. Duyệt một tài khoản thành Thủ quỹ; từ chối tài khoản còn lại.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Admin duyệt và gán vai trò.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'tài khoản chuyển sang Hoạt động; nếu Admin từ chối thì tài khoản bị vô hiệu hóa.', 'Elicitation.xlsx · Acceptance Criteria · dòng 16'),
('AT-US05-1', 'ACCEPTANCE', 'Thêm hộ với số phòng, diện tích (> 0 m²), chủ hộ, SĐT hợp lệ', 'Java Swing và MySQL', 'READY', NULL, 'đăng nhập hợp lệ', 'Tạo hộ QA-1203, 80 m², Nguyễn An, 0007000802. Hộ thử ngừng có một nhân khẩu và một biên lai.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Thêm hộ với số phòng, diện tích (> 0 m²), chủ hộ, SĐT hợp lệ.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hộ được lưu và hiển thị trong danh sách.', 'Elicitation.xlsx · Acceptance Criteria · dòng 17'),
('AT-US05-2', 'ACCEPTANCE', 'Sửa thông tin và bấm Lưu', 'Java Swing và MySQL', 'READY', NULL, 'hộ đã tồn tại', 'Tạo hộ QA-1203, 80 m², Nguyễn An, 0007000802. Hộ thử ngừng có một nhân khẩu và một biên lai.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Sửa thông tin và bấm Lưu.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'dữ liệu được cập nhật và có bản ghi audit log.', 'Elicitation.xlsx · Acceptance Criteria · dòng 18'),
('AT-US05-3', 'ACCEPTANCE', 'Admin bấm Xóa', 'Java Swing và MySQL', 'READY', NULL, 'hộ đã phát sinh nhân khẩu hoặc khoản thu', 'Tạo hộ QA-1203, 80 m², Nguyễn An, 0007000802. Hộ thử ngừng có một nhân khẩu và một biên lai.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Admin bấm Xóa.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống hiện hộp thoại xác nhận nêu dữ liệu liên quan, chỉ đánh dấu ngừng (xóa mềm) và ghi audit log.', 'Elicitation.xlsx · Acceptance Criteria · dòng 19'),
('AT-US05-4', 'ACCEPTANCE', 'Mở màn hình danh sách hộ', 'Java Swing và MySQL', 'READY', NULL, 'có ít nhất một hộ', 'Tạo hộ QA-1203, 80 m², Nguyễn An, 0007000802. Hộ thử ngừng có một nhân khẩu và một biên lai.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Mở màn hình danh sách hộ.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hiển thị đủ các cột số phòng, diện tích, chủ hộ, SĐT.', 'Elicitation.xlsx · Acceptance Criteria · dòng 20'),
('AT-US06-1', 'ACCEPTANCE', 'Thêm hộ khác cũng số phòng 1203', 'Java Swing và MySQL', 'PARTIAL', 'Có ràng buộc duy nhất; hộp thoại hiện thông báo trùng chung thay cho thông báo riêng số phòng.', 'đã có hộ số phòng 1203', 'Hộ QA-1203 và CCCD giả 012345678901 đã tồn tại. Dùng họ tên khác để kiểm tra khóa trùng độc lập.
Thêm hai bản ghi phòng 1203, thay tên chủ hộ và số điện thoại ở bản ghi thứ hai.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Thêm hộ khác cũng số phòng 1203.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống cảnh báo ''Số phòng đã tồn tại'' và không lưu.', 'Elicitation.xlsx · Acceptance Criteria · dòng 21'),
('AT-US06-2', 'ACCEPTANCE', 'Thêm nhân khẩu khác cùng số CCCD', 'Java Swing và MySQL', 'PARTIAL', 'Có ràng buộc duy nhất; hiện lỗi trùng chung sau khi lưu thay cho cảnh báo tại ô.', 'đã có nhân khẩu với số CCCD 012345678901', 'Hộ QA-1203 và CCCD giả 012345678901 đã tồn tại. Dùng họ tên khác để kiểm tra khóa trùng độc lập.
Tạo người thứ hai với CCCD 012345678901 tại hộ khác. Mở lại cả hai hồ sơ để đối chiếu.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Thêm nhân khẩu khác cùng số CCCD.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống cảnh báo ngay tại ô nhập và không lưu.', 'Elicitation.xlsx · Acceptance Criteria · dòng 22'),
('AT-US06-3', 'ACCEPTANCE', 'Bấm Lưu', 'Java Swing và MySQL', 'READY', NULL, 'số CCCD nhập vào không đủ 12 chữ số', 'Hộ QA-1203 và CCCD giả 012345678901 đã tồn tại. Dùng họ tên khác để kiểm tra khóa trùng độc lập.
Thử 01234567890, 0123456789012 và 01234567890A. Đối chiếu với một CCCD đúng 12 chữ số.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Bấm Lưu.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống báo sai định dạng và không lưu.', 'Elicitation.xlsx · Acceptance Criteria · dòng 23'),
('AT-US07-1', 'ACCEPTANCE', 'Thêm nhân khẩu với đầy đủ họ tên, ngày sinh, CCCD, quan hệ với chủ hộ', 'Java Swing và MySQL', 'READY', NULL, 'hộ đã tồn tại', 'Hộ QA-1203; hồ sơ mẫu Trần An, 15/06/2011, CCCD giả 012345678902, quan hệ Con.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Thêm nhân khẩu với đầy đủ họ tên, ngày sinh, CCCD, quan hệ với chủ hộ.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'nhân khẩu hiển thị trong danh sách của hộ.', 'Elicitation.xlsx · Acceptance Criteria · dòng 24'),
('AT-US07-2', 'ACCEPTANCE', 'Thêm nhân khẩu thứ hai cũng quan hệ ''Chủ hộ''', 'Java Swing và MySQL', 'READY', NULL, 'hộ đã có một người quan hệ ''Chủ hộ''', 'Hộ QA-1203; hồ sơ mẫu Trần An, 15/06/2011, CCCD giả 012345678902, quan hệ Con.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Thêm nhân khẩu thứ hai cũng quan hệ ''Chủ hộ''.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống báo lỗi và không lưu.', 'Elicitation.xlsx · Acceptance Criteria · dòng 25'),
('AT-US07-3', 'ACCEPTANCE', 'Bấm Lưu', 'Java Swing và MySQL', 'READY', NULL, 'ngày sinh nhập vào ở tương lai', 'Hộ QA-1203; hồ sơ mẫu Trần An, 15/06/2011, CCCD giả 012345678902, quan hệ Con.
Dùng D+1 là ngày sinh tương lai. Kiểm tra lại với D là ngày sinh hợp lệ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Bấm Lưu.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống báo ngày sinh không hợp lệ.', 'Elicitation.xlsx · Acceptance Criteria · dòng 26'),
('AT-US07-4', 'ACCEPTANCE', 'Xem tab nhân khẩu', 'Java Swing và MySQL', 'PARTIAL', 'Bảng hiện có số bản ghi; cần đếm riêng các nhân khẩu đang cư trú để đạt AC.', 'mở thông tin một hộ', 'Hộ QA-1203; hồ sơ mẫu Trần An, 15/06/2011, CCCD giả 012345678902, quan hệ Con.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Xem tab nhân khẩu.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hiển thị tổng số nhân khẩu đang cư trú của hộ.', 'Elicitation.xlsx · Acceptance Criteria · dòng 27'),
('AT-US08-1', 'ACCEPTANCE', 'Ghi nhận biến động ''chuyển đi'' hoặc ''mất'' kèm ngày hiệu lực và lý do', 'Java Swing và MySQL', 'READY', NULL, 'nhân khẩu đang cư trú', 'Hộ QA-1203 có một nhân khẩu đang cư trú. Ghi lại số nhân khẩu và nhật ký trước mỗi biến động.
Dùng hai nhân khẩu độc lập. Ghi chuyển đi cho một người, ghi mất cho người còn lại.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Ghi nhận biến động ''chuyển đi'' hoặc ''mất'' kèm ngày hiệu lực và lý do.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'nhân khẩu chuyển sang trạng thái không còn cư trú và bản ghi biến động được lưu.', 'Elicitation.xlsx · Acceptance Criteria · dòng 28'),
('AT-US08-2', 'ACCEPTANCE', 'Ghi nhận biến động ''sinh'' và nhập thông tin trẻ', 'Java Swing và MySQL', 'PARTIAL', 'Hiện tạo hồ sơ và ghi biến động Sinh là hai thao tác.', 'hộ đang có nhân khẩu', 'Hộ QA-1203 có một nhân khẩu đang cư trú. Ghi lại số nhân khẩu và nhật ký trước mỗi biến động.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Ghi nhận biến động ''sinh'' và nhập thông tin trẻ.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'nhân khẩu mới được thêm vào hộ và lưu biến động loại ''Sinh''.', 'Elicitation.xlsx · Acceptance Criteria · dòng 29'),
('AT-US08-3', 'ACCEPTANCE', 'Ghi nhận biến động ''chuyển đến'' vào một hộ', 'Java Swing và MySQL', 'PARTIAL', 'Hiện thêm người và ghi Chuyển đến là hai thao tác; chưa có quy trình chuyển hộ tích hợp.', 'người mới chuyển đến', 'Hộ QA-1203 có một nhân khẩu đang cư trú. Ghi lại số nhân khẩu và nhật ký trước mỗi biến động.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Ghi nhận biến động ''chuyển đến'' vào một hộ.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'nhân khẩu được thêm vào hộ và lưu biến động loại ''Chuyển đến''.', 'Elicitation.xlsx · Acceptance Criteria · dòng 30'),
('AT-US08-4', 'ACCEPTANCE', 'Xem lịch sử', 'Java Swing và MySQL', 'READY', NULL, 'nhân khẩu có lịch sử biến động', 'Hộ QA-1203 có một nhân khẩu đang cư trú. Ghi lại số nhân khẩu và nhật ký trước mỗi biến động.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Xem lịch sử.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hiển thị theo thời gian: loại biến động, ngày, người ghi nhận, lý do; bản ghi lịch sử không sửa/xóa trực tiếp được.', 'Elicitation.xlsx · Acceptance Criteria · dòng 31'),
('AT-US09-1', 'ACCEPTANCE', 'Khai báo tạm vắng với từ ngày–đến ngày, nơi đến, lý do', 'Java Swing và MySQL', 'PARTIAL', 'Biểu mẫu có khoảng hiệu lực và ghi chú chung; chưa có trường nơi đến riêng.', 'một nhân khẩu của hộ', 'Hộ QA-1203; một người đang cư trú và một khách tạm trú; dùng mốc D = ngày chạy thử.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Khai báo tạm vắng với từ ngày–đến ngày, nơi đến, lý do.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'bản ghi tạm vắng được lưu và hiển thị trong hồ sơ nhân khẩu.', 'Elicitation.xlsx · Acceptance Criteria · dòng 32'),
('AT-US09-2', 'ACCEPTANCE', 'Khai báo tạm trú với họ tên, CCCD, thời hạn', 'Java Swing và MySQL', 'PARTIAL', 'Khai báo tạm trú hiện gắn với hồ sơ nhân khẩu đã được tạo.', 'người không phải nhân khẩu của hộ', 'Hộ QA-1203; một người đang cư trú và một khách tạm trú; dùng mốc D = ngày chạy thử.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Khai báo tạm trú với họ tên, CCCD, thời hạn.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'bản ghi tạm trú được lưu và gắn với hộ.', 'Elicitation.xlsx · Acceptance Criteria · dòng 33'),
('AT-US09-3', 'ACCEPTANCE', 'Bấm Lưu', 'Java Swing và MySQL', 'READY', NULL, 'ngày kết thúc trước ngày bắt đầu', 'Hộ QA-1203; một người đang cư trú và một khách tạm trú; dùng mốc D = ngày chạy thử.
Từ ngày D+2; đến ngày D+1. Sau khi bị từ chối, kiểm tra bản ghi lịch sử không tăng.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Bấm Lưu.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống báo lỗi và không lưu.', 'Elicitation.xlsx · Acceptance Criteria · dòng 34'),
('AT-US09-4', 'ACCEPTANCE', 'Xem danh sách đang hiệu lực', 'Java Swing và MySQL', 'READY', NULL, 'bản ghi tạm trú/tạm vắng đã hết hạn', 'Hộ QA-1203; một người đang cư trú và một khách tạm trú; dùng mốc D = ngày chạy thử.
Ngày lọc D; khoảng đã hết hạn D-7 đến D-1 và khoảng đang hiệu lực D-1 đến D+7.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Xem danh sách đang hiệu lực.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'bản ghi hết hạn không nằm trong danh sách đang hiệu lực nhưng vẫn xem được trong lịch sử.', 'Elicitation.xlsx · Acceptance Criteria · dòng 35'),
('AT-US10-1', 'ACCEPTANCE', 'Chọn loại báo cáo (nhân khẩu/tạm trú/tạm vắng) và khoảng thời gian', 'Đo hiệu năng trên MySQL thử nghiệm', 'PARTIAL', 'Báo cáo lọc loại và một ngày tại Desktop; tiêu chí khoảng thời gian và độ trễ cần đối chiếu riêng.', 'dữ liệu nhân khẩu đã nhập', 'Chuẩn bị dữ liệu đang cư trú, tạm trú, tạm vắng và hồ sơ hết hạn qua hai khoảng lọc. Dùng bản sao giả lập.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Chọn loại báo cáo (nhân khẩu/tạm trú/tạm vắng) và khoảng thời gian.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hiển thị danh sách đúng bộ lọc trong ≤ 3 giây với dữ liệu mẫu.', 'Elicitation.xlsx · Acceptance Criteria · dòng 36'),
('AT-US10-2', 'ACCEPTANCE', 'Bấm Xuất', 'Java Swing và MySQL', 'PARTIAL', 'Bản hiện tại xuất CSV nội bộ; chưa có XLSX và danh sách cột đầy đủ theo AC.', 'danh sách báo cáo đang hiển thị', 'Chuẩn bị dữ liệu đang cư trú, tạm trú, tạm vắng và hồ sơ hết hạn qua hai khoảng lọc. Dùng bản sao giả lập.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Bấm Xuất.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'tạo được file Excel (.xlsx) có đủ cột họ tên, ngày sinh, CCCD, số phòng, quan hệ/trạng thái.', 'Elicitation.xlsx · Acceptance Criteria · dòng 37'),
('AT-US10-3', 'ACCEPTANCE', 'So sánh với màn hình', 'Java Swing và MySQL', 'PARTIAL', 'Có thể đối chiếu số dòng của CSV. Tiêu chí gốc liên kết với ca xuất tệp Excel của US-10.', 'file báo cáo đã xuất', 'Chuẩn bị dữ liệu đang cư trú, tạm trú, tạm vắng và hồ sơ hết hạn qua hai khoảng lọc. Dùng bản sao giả lập.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. So sánh với màn hình.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'số dòng trong file bằng số dòng hiển thị.', 'Elicitation.xlsx · Acceptance Criteria · dòng 38'),
('AT-US10-4', 'ACCEPTANCE', 'Bấm Xuất', 'Java Swing và MySQL', 'PARTIAL', 'Có kiểm tra vai trò xuất báo cáo cư trú; chưa ghi nhật ký riêng cho thao tác xuất.', 'người dùng không có quyền xuất báo cáo', 'Chuẩn bị dữ liệu đang cư trú, tạm trú, tạm vắng và hồ sơ hết hạn qua hai khoảng lọc. Dùng bản sao giả lập.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Bấm Xuất.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống từ chối; mỗi lần xuất thành công đều ghi audit log.', 'Elicitation.xlsx · Acceptance Criteria · dòng 39'),
('AT-US11-1', 'ACCEPTANCE', 'Thêm ghi chú (nội dung, loại: sửa chữa/khiếu nại/khác)', 'Java Swing và MySQL', 'BACKLOG', 'Chức năng này chưa có luồng tương ứng trong bản Desktop hiện tại.', 'đang xem một căn hộ', 'Hộ QA-1203; hai ghi chú có loại Sửa chữa và Khiếu nại, ghi ở hai thời điểm khác nhau.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Thêm ghi chú (nội dung, loại: sửa chữa/khiếu nại/khác).
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'ghi chú được lưu kèm người ghi và thời gian.', 'Elicitation.xlsx · Acceptance Criteria · dòng 40'),
('AT-US11-2', 'ACCEPTANCE', 'Xem danh sách ghi chú', 'Java Swing và MySQL', 'BACKLOG', 'Chức năng này chưa có luồng tương ứng trong bản Desktop hiện tại.', 'căn hộ có nhiều ghi chú', 'Hộ QA-1203; hai ghi chú có loại Sửa chữa và Khiếu nại, ghi ở hai thời điểm khác nhau.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Xem danh sách ghi chú.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hiển thị mới nhất trước; ghi chú không xuất hiện trong báo cáo gửi cơ quan chức năng.', 'Elicitation.xlsx · Acceptance Criteria · dòng 41'),
('AT-US12-1', 'ACCEPTANCE', 'Chọn nhân khẩu B làm chủ hộ mới', 'Java Swing và MySQL', 'PARTIAL', 'Có chỉnh thông tin hộ và nhân khẩu, chưa có một giao dịch chuyên đổi chủ hộ và lưu quan hệ cũ.', 'hộ có chủ hộ A', 'Hộ QA-1203 có chủ hộ A, nhân khẩu B và biên lai ở ít nhất hai kỳ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Chọn nhân khẩu B làm chủ hộ mới.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'chủ hộ là B, A giữ lại với quan hệ cập nhật và lịch sử đổi chủ hộ được lưu (ngày, người thực hiện).', 'Elicitation.xlsx · Acceptance Criteria · dòng 42'),
('AT-US12-2', 'ACCEPTANCE', 'Xem lịch sử đóng phí của hộ', 'Java Swing và MySQL', 'READY', NULL, 'hộ đã đổi chủ hộ', 'Hộ QA-1203 có chủ hộ A, nhân khẩu B và biên lai ở ít nhất hai kỳ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Xem lịch sử đóng phí của hộ.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'các kỳ phí trước khi đổi chủ hộ vẫn hiển thị đầy đủ.', 'Elicitation.xlsx · Acceptance Criteria · dòng 43'),
('AT-US13-1', 'ACCEPTANCE', 'Tạo khoản ''Phí dịch vụ'' với đơn giá trong khoảng 2.500–16.500 đ/m²/tháng', 'Java Swing và MySQL', 'READY', NULL, 'đăng nhập hợp lệ', 'Hộ 80 m² và hai kỳ liên tiếp. Dùng các đơn giá VNĐ/m² theo từng ca.
Thử 2.499, 2.500, 5.000, 16.500, 16.501 đ/m². Dùng kỳ trống mới cho từng lần thử hợp lệ để tránh khóa trùng.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Tạo khoản ''Phí dịch vụ'' với đơn giá trong khoảng 2.500–16.500 đ/m²/tháng.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'khoản thu được lưu với loại Bắt buộc; đơn giá ngoài khoảng này hiển thị cảnh báo.', 'Elicitation.xlsx · Acceptance Criteria · dòng 44'),
('AT-US13-2', 'ACCEPTANCE', 'Nhập đơn giá dưới 7.000 đ/m²', 'Java Swing và MySQL', 'READY', NULL, 'khoản ''Phí quản lý''', 'Hộ 80 m² và hai kỳ liên tiếp. Dùng các đơn giá VNĐ/m² theo từng ca.
Thử 6.999 đ/m² rồi 7.000 đ/m² trên kỳ trống.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Nhập đơn giá dưới 7.000 đ/m².
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống cảnh báo đơn giá thấp hơn mức tối thiểu.', 'Elicitation.xlsx · Acceptance Criteria · dòng 45'),
('AT-US13-3', 'ACCEPTANCE', 'Lưu đơn giá mới kèm ngày hiệu lực', 'Java Swing và MySQL', 'BACKLOG', 'Chưa có màn hình quản lý hiệu lực và lịch sử đơn giá riêng.', 'khoản thu đã có đơn giá cũ', 'Hộ 80 m² và hai kỳ liên tiếp. Dùng các đơn giá VNĐ/m² theo từng ca.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Lưu đơn giá mới kèm ngày hiệu lực.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'các kỳ phí đã chốt trước ngày hiệu lực không đổi và đơn giá cũ được lưu trong lịch sử.', 'Elicitation.xlsx · Acceptance Criteria · dòng 46'),
('AT-US13-4', 'ACCEPTANCE', 'Mở danh sách', 'Java Swing và MySQL', 'PARTIAL', 'Danh sách có tên, loại, kỳ, hạn và đơn giá; chưa có trạng thái khoản thu riêng.', 'danh mục khoản thu', 'Hộ 80 m² và hai kỳ liên tiếp. Dùng các đơn giá VNĐ/m² theo từng ca.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Mở danh sách.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hiển thị tên khoản, loại (Bắt buộc/Tự nguyện), đơn giá hiện hành, trạng thái.', 'Elicitation.xlsx · Acceptance Criteria · dòng 47'),
('AT-US14-1', 'ACCEPTANCE', 'Tạo khoản ''Quỹ khuyến học'' với tên, thời hạn nộp, đối tượng áp dụng (tất cả hộ hoặc danh sách hộ chọn)', 'Java Swing và MySQL', 'PARTIAL', 'Có thể áp dụng toàn bộ hộ hoặc một hộ; chưa chọn tùy ý nhiều hộ.', 'đăng nhập hợp lệ', 'Ba hộ QA-A, QA-B, QA-C. Dùng Quỹ khuyến học với hạn, danh sách hộ và giao dịch riêng cho mỗi ca.
Tạo một quỹ áp dụng cả ba hộ, một quỹ khác áp dụng riêng các hộ chọn. Đối chiếu danh sách phát sinh.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Tạo khoản ''Quỹ khuyến học'' với tên, thời hạn nộp, đối tượng áp dụng (tất cả hộ hoặc danh sách hộ chọn).
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'khoản thu xuất hiện trong danh mục với loại Tự nguyện.', 'Elicitation.xlsx · Acceptance Criteria · dòng 48'),
('AT-US14-2', 'ACCEPTANCE', 'Bấm Lưu', 'Java Swing và MySQL', 'BACKLOG', 'Chưa có luồng xác nhận cảnh báo hạn đã qua.', 'thời hạn nộp trước ngày hiện tại', 'Ba hộ QA-A, QA-B, QA-C. Dùng Quỹ khuyến học với hạn, danh sách hộ và giao dịch riêng cho mỗi ca.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Bấm Lưu.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống hiển thị cảnh báo thời hạn đã qua và yêu cầu xác nhận.', 'Elicitation.xlsx · Acceptance Criteria · dòng 49'),
('AT-US14-3', 'ACCEPTANCE', 'Xem công nợ của hộ', 'Java Swing và MySQL', 'READY', NULL, 'khoản đóng góp tự nguyện', 'Ba hộ QA-A, QA-B, QA-C. Dùng Quỹ khuyến học với hạn, danh sách hộ và giao dịch riêng cho mỗi ca.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Xem công nợ của hộ.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'khoản tự nguyện không bị tính vào số nợ đọng bắt buộc.', 'Elicitation.xlsx · Acceptance Criteria · dòng 50'),
('AT-US14-4', 'ACCEPTANCE', 'Bấm Xóa', 'Java Swing và MySQL', 'BACKLOG', 'Chưa có trạng thái đóng khoản quỹ qua giao diện.', 'khoản thu đã có người nộp', 'Ba hộ QA-A, QA-B, QA-C. Dùng Quỹ khuyến học với hạn, danh sách hộ và giao dịch riêng cho mỗi ca.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Bấm Xóa.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống chặn xóa và chỉ cho phép Đóng khoản thu (ngừng nhận).', 'Elicitation.xlsx · Acceptance Criteria · dòng 51'),
('AT-US15-1', 'ACCEPTANCE', 'Chọn ''Sao chép sang kỳ mới'' cho kỳ 10/2026', 'Java Swing và MySQL', 'BACKLOG', 'Chức năng này chưa có luồng tương ứng trong bản Desktop hiện tại.', 'danh mục kỳ 09/2026 đã có', 'Kỳ 2026-09 đã có hai phí bắt buộc và một quỹ; có biên lai. Chuẩn bị kỳ đích 2026-10.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Chọn ''Sao chép sang kỳ mới'' cho kỳ 10/2026.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'kỳ 10/2026 có cùng khoản thu và đơn giá hiện hành, chưa có số liệu nộp.', 'Elicitation.xlsx · Acceptance Criteria · dòng 52'),
('AT-US15-2', 'ACCEPTANCE', 'Thực hiện sao chép', 'Java Swing và MySQL', 'BACKLOG', 'Chức năng này chưa có luồng tương ứng trong bản Desktop hiện tại.', 'kỳ đích đã có danh mục', 'Kỳ 2026-09 đã có hai phí bắt buộc và một quỹ; có biên lai. Chuẩn bị kỳ đích 2026-10.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Thực hiện sao chép.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống cảnh báo và không ghi đè khi chưa được xác nhận.', 'Elicitation.xlsx · Acceptance Criteria · dòng 53'),
('AT-US15-3', 'ACCEPTANCE', 'Sửa đơn giá một khoản trong kỳ mới', 'Java Swing và MySQL', 'BACKLOG', 'Chức năng này chưa có luồng tương ứng trong bản Desktop hiện tại.', 'đã sao chép sang kỳ mới', 'Kỳ 2026-09 đã có hai phí bắt buộc và một quỹ; có biên lai. Chuẩn bị kỳ đích 2026-10.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Sửa đơn giá một khoản trong kỳ mới.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'kỳ cũ không bị thay đổi.', 'Elicitation.xlsx · Acceptance Criteria · dòng 54'),
('AT-US16-1', 'ACCEPTANCE', 'Chạy tính phí kỳ tháng', 'Java Swing và MySQL', 'READY', NULL, 'hộ có diện tích 80 m², phí dịch vụ 5.000 đ/m², phí quản lý 7.000 đ/m²', 'Hộ QA-1203 diện tích 80 m². Phí dịch vụ 5.000 đ/m², phí quản lý 7.000 đ/m². Ghi lại số dòng trước mỗi thao tác.
80 × 5.000 = 400.000 đ; 80 × 7.000 = 560.000 đ. Tổng hai khoản là 960.000 đ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Chạy tính phí kỳ tháng.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'phí dịch vụ = 400.000 đ, phí quản lý = 560.000 đ, tổng = 960.000 đ.', 'Elicitation.xlsx · Acceptance Criteria · dòng 55'),
('AT-US16-2', 'ACCEPTANCE', 'Chạy ''Tính phí kỳ'' (kể cả chạy lại)', 'Java Swing và đối chiếu SQL', 'PARTIAL', 'Tạo khoản và phát sinh phí cùng lúc. Chạy lại bị chặn bằng khóa duy nhất; bản hiện tại lưu một dòng cho mỗi cặp khoản thu–hộ.', 'nhiều hộ trong hệ thống', 'Hộ QA-1203 diện tích 80 m². Phí dịch vụ 5.000 đ/m², phí quản lý 7.000 đ/m². Ghi lại số dòng trước mỗi thao tác.
Chạy hai lần cùng kỳ, đếm bản ghi theo (hộ, khoản thu). Mỗi cặp chỉ có một bản ghi.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Chạy ''Tính phí kỳ'' (kể cả chạy lại).
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'mỗi hộ có đúng một bản ghi phí cho kỳ đó, không tạo bản ghi trùng.', 'Elicitation.xlsx · Acceptance Criteria · dòng 56'),
('AT-US16-3', 'ACCEPTANCE', 'Chạy tính phí', 'Java Swing và MySQL', 'BACKLOG', 'Lược đồ hiện chặn diện tích không hợp lệ tại lúc lưu hộ; chưa có báo cáo loại hộ lỗi khi phát sinh phí.', 'hộ chưa có diện tích hợp lệ', 'Hộ QA-1203 diện tích 80 m². Phí dịch vụ 5.000 đ/m², phí quản lý 7.000 đ/m². Ghi lại số dòng trước mỗi thao tác.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Chạy tính phí.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống bỏ qua hộ đó và liệt kê trong danh sách lỗi.', 'Elicitation.xlsx · Acceptance Criteria · dòng 57'),
('AT-US16-4', 'ACCEPTANCE', 'Yêu cầu tính lại', 'Java Swing và MySQL', 'BACKLOG', 'Chưa có thao tác khóa kỳ hoặc tính lại kỳ riêng.', 'kỳ phí đã khóa', 'Hộ QA-1203 diện tích 80 m². Phí dịch vụ 5.000 đ/m², phí quản lý 7.000 đ/m². Ghi lại số dòng trước mỗi thao tác.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Yêu cầu tính lại.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống từ chối; số tiền đã thu không bị thay đổi.', 'Elicitation.xlsx · Acceptance Criteria · dòng 58'),
('AT-US17-1', 'ACCEPTANCE', 'Chọn một hộ và bấm In thông báo', 'Java Swing và MySQL', 'BACKLOG', 'Chức năng này chưa có luồng tương ứng trong bản Desktop hiện tại.', 'kỳ đã tính phí', 'Ít nhất ba hộ đã phát sinh phí cùng kỳ, gồm một hộ có chủ hộ tên dài để kiểm tra bố cục.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Chọn một hộ và bấm In thông báo.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'thông báo có tên chủ hộ, số phòng, kỳ, từng khoản và số tiền, tổng cộng, hạn nộp.', 'Elicitation.xlsx · Acceptance Criteria · dòng 59'),
('AT-US17-2', 'ACCEPTANCE', 'In hàng loạt', 'Java Swing và MySQL', 'BACKLOG', 'Chức năng này chưa có luồng tương ứng trong bản Desktop hiện tại.', 'nhiều hộ được chọn', 'Ít nhất ba hộ đã phát sinh phí cùng kỳ, gồm một hộ có chủ hộ tên dài để kiểm tra bố cục.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. In hàng loạt.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'xuất một file PDF, mỗi hộ một trang.', 'Elicitation.xlsx · Acceptance Criteria · dòng 60'),
('AT-US18-1', 'ACCEPTANCE', 'Thủ quỹ ghi nhận nộp đủ (số tiền, ngày nộp, hình thức tiền mặt/chuyển khoản)', 'Java Swing và MySQL', 'PARTIAL', 'Có ghi số tiền, hình thức, người thu và trạng thái. Ngày nhận được gán khi lưu.', 'hộ có phí kỳ 10/2026 ở trạng thái Chưa nộp', 'Kỳ 2026-10 có các khoản chưa nộp, nộp một phần và đã đủ. Kiểm tra số biên lai trước/sau.
Số phải thu 400.000 đ. Chạy lần lượt với hai khoản độc lập, một tiền mặt, một chuyển khoản.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Thủ quỹ ghi nhận nộp đủ (số tiền, ngày nộp, hình thức tiền mặt/chuyển khoản).
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'trạng thái chuyển Đã nộp và lưu tên người thu.', 'Elicitation.xlsx · Acceptance Criteria · dòng 61'),
('AT-US18-2', 'ACCEPTANCE', 'Ghi nhận nộp lần nữa cho cùng kỳ', 'Java Swing và MySQL', 'PARTIAL', 'Chặn ghi vượt dư nợ; giao diện chưa có nhánh xác nhận thu trùng.', 'khoản phí đã ở trạng thái Đã nộp', 'Kỳ 2026-10 có các khoản chưa nộp, nộp một phần và đã đủ. Kiểm tra số biên lai trước/sau.
Đã đủ 400.000 đ. Thử ghi thêm 400.000 đ và đối chiếu tổng tiền, số biên lai.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Ghi nhận nộp lần nữa cho cùng kỳ.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống cảnh báo trùng và không tạo giao dịch mới nếu chưa xác nhận.', 'Elicitation.xlsx · Acceptance Criteria · dòng 62'),
('AT-US18-3', 'ACCEPTANCE', 'Lọc ''Chưa nộp''', 'Java Swing và MySQL', 'BACKLOG', 'Chưa có bộ lọc trạng thái Chưa nộp trên bảng thu phí.', 'danh sách theo kỳ', 'Kỳ 2026-10 có các khoản chưa nộp, nộp một phần và đã đủ. Kiểm tra số biên lai trước/sau.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Lọc ''Chưa nộp''.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'chỉ hiển thị các hộ còn chưa nộp đủ.', 'Elicitation.xlsx · Acceptance Criteria · dòng 63'),
('AT-US18-4', 'ACCEPTANCE', 'Thực hiện ghi nhận nộp phí', 'UAT với giao diện BlueMoon', 'READY', NULL, 'Thủ quỹ đã chọn hộ cần thu', 'Kỳ 2026-10 có các khoản chưa nộp, nộp một phần và đã đủ. Kiểm tra số biên lai trước/sau.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Thực hiện ghi nhận nộp phí.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hoàn tất trong tối đa 3 lần bấm/chọn tính từ khi chọn hộ.', 'Elicitation.xlsx · Acceptance Criteria · dòng 64'),
('AT-US19-1', 'ACCEPTANCE', 'Nhận 500.000 đ', 'Java Swing và MySQL', 'PARTIAL', 'Hỗ trợ thu một phần trên từng khoản. Nếu tổng 960.000 đ là hai khoản, bản hiện tại cần phân bổ hai giao dịch.', 'hộ có phí kỳ 960.000 đ', 'Hộ QA-1203 có tổng phải thu 960.000 đ. Chuẩn bị các lần trả 500.000 đ, 460.000 đ và trường hợp trả 1.000.000 đ.
Còn phải thu ban đầu 960.000 đ. Nộp 500.000 đ; số dư yêu cầu 460.000 đ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Nhận 500.000 đ.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'trạng thái là Nộp một phần và còn nợ 460.000 đ.', 'Elicitation.xlsx · Acceptance Criteria · dòng 65'),
('AT-US19-2', 'ACCEPTANCE', 'Nhận thêm 460.000 đ', 'Java Swing và MySQL', 'PARTIAL', 'Có thể nộp thêm trên từng khoản; chưa gộp phân bổ nhiều khoản trong một thao tác.', 'hộ còn nợ 460.000 đ', 'Hộ QA-1203 có tổng phải thu 960.000 đ. Chuẩn bị các lần trả 500.000 đ, 460.000 đ và trường hợp trả 1.000.000 đ.
Từ ca trước, nộp tiếp 460.000 đ. Đối chiếu số dư và hai giao dịch.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Nhận thêm 460.000 đ.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'trạng thái chuyển Đã nộp và số nợ bằng 0.', 'Elicitation.xlsx · Acceptance Criteria · dòng 66'),
('AT-US19-3', 'ACCEPTANCE', 'Ghi nhận giao dịch', 'Java Swing và MySQL', 'BACKLOG', 'Bản hiện tại chặn vượt số dư. Số nộp trước và chuyển số dư sang kỳ sau thuộc backlog.', 'hộ nộp 1.000.000 đ cho khoản 960.000 đ', 'Hộ QA-1203 có tổng phải thu 960.000 đ. Chuẩn bị các lần trả 500.000 đ, 460.000 đ và trường hợp trả 1.000.000 đ.
Còn phải thu 960.000 đ. Nhận 1.000.000 đ; chênh lệch 40.000 đ cần đối chiếu ở kỳ sau.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Ghi nhận giao dịch.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'phần dư 40.000 đ được ghi là khoản nộp trước và hệ thống hỏi có chuyển sang kỳ sau hay không.', 'Elicitation.xlsx · Acceptance Criteria · dòng 67'),
('AT-US20-1', 'ACCEPTANCE', 'Bấm In biên lai', 'Java Swing và MySQL', 'PARTIAL', 'Biên lai có mã, thời điểm, hộ và người thu. Cần kiểm tra trường kỳ, hiện tách khỏi phần xem biên lai.', 'giao dịch nộp phí đã được ghi nhận', 'Khoản phí kỳ 2026-10 có biên lai hợp lệ 400.000 đ do qa_thuquy thu. Thiết lập máy in PDF để lưu bằng chứng.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Bấm In biên lai.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'biên lai có số biên lai duy nhất, ngày, tên chủ hộ, số phòng, kỳ, khoản thu, số tiền, người thu.', 'Elicitation.xlsx · Acceptance Criteria · dòng 68'),
('AT-US20-2', 'ACCEPTANCE', 'In lại', 'Java Swing và MySQL', 'PARTIAL', 'Có in lại biên lai gốc; chưa có nhãn Bản sao.', 'biên lai đã in', 'Khoản phí kỳ 2026-10 có biên lai hợp lệ 400.000 đ do qa_thuquy thu. Thiết lập máy in PDF để lưu bằng chứng.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. In lại.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'bản in ghi chú ''Bản sao'' và không tạo giao dịch mới.', 'Elicitation.xlsx · Acceptance Criteria · dòng 69'),
('AT-US20-3', 'ACCEPTANCE', 'Kiểm tra số biên lai', 'Java Swing và MySQL', 'PARTIAL', 'Mã sử dụng ID tự tăng, bảo đảm không trùng; số có thể bỏ quãng.', 'nhiều biên lai được tạo', 'Khoản phí kỳ 2026-10 có biên lai hợp lệ 400.000 đ do qa_thuquy thu. Thiết lập máy in PDF để lưu bằng chứng.
Tạo 10 biên lai thành công liên tiếp trong môi trường riêng; so sánh mã theo thứ tự phát hành.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Kiểm tra số biên lai.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'số biên lai tăng liên tục và không trùng nhau.', 'Elicitation.xlsx · Acceptance Criteria · dòng 70'),
('AT-US21-1', 'ACCEPTANCE', 'Admin hủy và nhập lý do', 'Java Swing và MySQL', 'READY', NULL, 'biên lai hợp lệ', 'Một khoản 400.000 đ có đúng một biên lai đang hợp lệ. Chuẩn bị phiên Admin và phiên Thủ quỹ.
Hủy biên lai 400.000 đ duy nhất của khoản đã đủ, lý do thử: Nhập nhầm hộ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Admin hủy và nhập lý do.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'biên lai chuyển Đã hủy, khoản phí liên quan quay về trạng thái chưa nộp và ghi audit log.', 'Elicitation.xlsx · Acceptance Criteria · dòng 71'),
('AT-US21-2', 'ACCEPTANCE', 'Thử hủy biên lai', 'Java Swing và MySQL', 'PARTIAL', 'Thủ quỹ bị chặn; chưa có luồng Thủ quỹ gửi yêu cầu để Admin xác nhận.', 'tài khoản Thủ quỹ', 'Một khoản 400.000 đ có đúng một biên lai đang hợp lệ. Chuẩn bị phiên Admin và phiên Thủ quỹ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Thử hủy biên lai.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'yêu cầu Admin xác nhận.', 'Elicitation.xlsx · Acceptance Criteria · dòng 72'),
('AT-US21-3', 'ACCEPTANCE', 'Xem lịch sử', 'Java Swing và MySQL', 'READY', NULL, 'biên lai đã hủy', 'Một khoản 400.000 đ có đúng một biên lai đang hợp lệ. Chuẩn bị phiên Admin và phiên Thủ quỹ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Xem lịch sử.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'biên lai vẫn hiển thị với trạng thái Đã hủy, không khôi phục hay xóa được.', 'Elicitation.xlsx · Acceptance Criteria · dòng 73'),
('AT-US22-1', 'ACCEPTANCE', 'Nhập 20.000 đ cho hộ A và 100.000 đ cho hộ B', 'Java Swing và MySQL', 'READY', NULL, 'khoản ''Quỹ vì người nghèo''', 'Quỹ vì người nghèo có hai hộ QA-A, QA-B và một hộ không góp. Tổng hợp theo kỳ của quỹ.
Hộ QA-A đóng 20.000 đ; QA-B đóng 100.000 đ. Đối chiếu từng hộ và tổng 120.000 đ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Nhập 20.000 đ cho hộ A và 100.000 đ cho hộ B.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống lưu số tiền riêng cho từng hộ.', 'Elicitation.xlsx · Acceptance Criteria · dòng 74'),
('AT-US22-2', 'ACCEPTANCE', 'Nhập số âm hoặc ký tự không phải số', 'Java Swing và MySQL', 'READY', NULL, 'ô số tiền', 'Quỹ vì người nghèo có hai hộ QA-A, QA-B và một hộ không góp. Tổng hợp theo kỳ của quỹ.
Thử -1 và abc, chụp số biên lai trước/sau mỗi lần.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Nhập số âm hoặc ký tự không phải số.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống báo lỗi và không lưu.', 'Elicitation.xlsx · Acceptance Criteria · dòng 75'),
('AT-US22-3', 'ACCEPTANCE', 'Để trống hoặc nhập 0', 'Java Swing và MySQL', 'PARTIAL', 'Dòng trống trong lưới được bỏ qua; số 0 bị từ chối. Quỹ không phát sinh công nợ.', 'hộ không đóng góp', 'Quỹ vì người nghèo có hai hộ QA-A, QA-B và một hộ không góp. Tổng hợp theo kỳ của quỹ.
Một hộ để trống, một hộ nhập 0. Đối chiếu cả giao dịch và công nợ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Để trống hoặc nhập 0.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'không tạo bản ghi nợ và hộ hiển thị ''Không đóng''.', 'Elicitation.xlsx · Acceptance Criteria · dòng 76'),
('AT-US22-4', 'ACCEPTANCE', 'Xem tổng quỹ', 'Java Swing và MySQL', 'READY', NULL, 'đã nhập số tiền cho nhiều hộ', 'Quỹ vì người nghèo có hai hộ QA-A, QA-B và một hộ không góp. Tổng hợp theo kỳ của quỹ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Xem tổng quỹ.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'tổng bằng tổng số tiền từng hộ.', 'Elicitation.xlsx · Acceptance Criteria · dòng 77'),
('AT-US23-1', 'ACCEPTANCE', 'Nhập số liệu', 'Java Swing và MySQL', 'PARTIAL', 'Có lưới nhập và lưu theo một quỹ mỗi lần. Kịch bản nhiều quỹ cùng lưới là phần chưa có.', 'lưới nhập (hàng = hộ, cột = các quỹ)', 'Danh sách 30 hộ và ba quỹ; dữ liệu TSV hoặc bảng Excel sao chép với số hợp lệ và một ô lỗi.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Nhập số liệu.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'di chuyển ô bằng Tab/Enter/phím mũi tên và lưu một lần cho tất cả.', 'Elicitation.xlsx · Acceptance Criteria · dòng 78'),
('AT-US23-2', 'ACCEPTANCE', 'Dán vào lưới', 'Java Swing và MySQL', 'BACKLOG', 'Chưa có dán khối Excel và tô màu ô lỗi.', 'dữ liệu sao chép từ Excel', 'Danh sách 30 hộ và ba quỹ; dữ liệu TSV hoặc bảng Excel sao chép với số hợp lệ và một ô lỗi.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Dán vào lưới.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'dữ liệu điền đúng thứ tự ô; ô lỗi được tô đỏ kèm lý do.', 'Elicitation.xlsx · Acceptance Criteria · dòng 79'),
('AT-US23-3', 'ACCEPTANCE', 'Thủ quỹ nhập thử khi UAT', 'UAT với giao diện BlueMoon', 'PARTIAL', 'Bản hiện tại nhập từng quỹ; cần ghi cách đo thời gian trên ba lượt nhập và tiêu chí gốc.', '30 hộ × 3 quỹ cần nhập', 'Danh sách 30 hộ và ba quỹ; dữ liệu TSV hoặc bảng Excel sao chép với số hợp lệ và một ô lỗi.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Thủ quỹ nhập thử khi UAT.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hoàn tất trong ≤ 5 phút.', 'Elicitation.xlsx · Acceptance Criteria · dòng 80'),
('AT-US23-4', 'ACCEPTANCE', 'Bấm Lưu', 'Java Swing và đối chiếu SQL', 'PARTIAL', 'Có rollback toàn lô khi lỗi, chưa liệt kê và đánh dấu toàn bộ dòng lỗi.', 'lô dữ liệu có dòng lỗi', 'Danh sách 30 hộ và ba quỹ; dữ liệu TSV hoặc bảng Excel sao chép với số hợp lệ và một ô lỗi.
Lô hai hộ: QA-A nhập 25.000 đ, QA-B nhập -1. Kiểm tra không có phiếu nào thuộc lần nhập này.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Bấm Lưu.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'toàn bộ lô không được lưu (all-or-nothing) và hiển thị danh sách dòng lỗi để sửa.', 'Elicitation.xlsx · Acceptance Criteria · dòng 81'),
('AT-US24-1', 'ACCEPTANCE', 'Đến ngày nhắc', 'Java Swing và MySQL', 'OUT_OF_SCOPE', 'Ưu tiên Won’t trong Product Backlog. Giữ ca để truy vết và lập kế hoạch cho bản sau.', 'hộ quá hạn nộp có SĐT/email', 'Sử dụng địa chỉ/số thử nghiệm hoặc bộ mô phỏng gửi thông báo. Tạo khoản quá hạn cho QA-A.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Đến ngày nhắc.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống gửi tin nhắn/email theo mẫu và ghi log gửi.', 'Elicitation.xlsx · Acceptance Criteria · dòng 82'),
('AT-US24-2', 'ACCEPTANCE', 'Xem log gửi', 'Java Swing và MySQL', 'OUT_OF_SCOPE', 'Ưu tiên Won’t trong Product Backlog. Giữ ca để truy vết và lập kế hoạch cho bản sau.', 'gửi thất bại', 'Sử dụng địa chỉ/số thử nghiệm hoặc bộ mô phỏng gửi thông báo. Tạo khoản quá hạn cho QA-A.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Xem log gửi.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'trạng thái Lỗi được hiển thị và cho phép gửi lại.', 'Elicitation.xlsx · Acceptance Criteria · dòng 83'),
('AT-US25-1', 'ACCEPTANCE', 'Nhập một phần tên chủ hộ (không phân biệt hoa/thường, có hoặc không dấu)', 'Java Swing và MySQL', 'READY', NULL, 'có ít nhất một hộ', 'Tên chủ hộ Nguyễn Văn An, phòng QA-1203, SĐT 0007000802. Chuẩn bị thêm hộ trùng một phần tên.
Thử Nguyễn Văn An, NGUYỄN VĂN và nguyen van. Đối chiếu cùng tập kết quả mong đợi.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Nhập một phần tên chủ hộ (không phân biệt hoa/thường, có hoặc không dấu).
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hiển thị danh sách các hộ khớp.', 'Elicitation.xlsx · Acceptance Criteria · dòng 84'),
('AT-US25-2', 'ACCEPTANCE', 'Nhập số phòng hoặc một phần SĐT', 'Java Swing và MySQL', 'READY', NULL, 'có ít nhất một hộ', 'Tên chủ hộ Nguyễn Văn An, phòng QA-1203, SĐT 0007000802. Chuẩn bị thêm hộ trùng một phần tên.
Tìm QA-1203 và 0802. Đối chiếu kết quả với hồ sơ QA-1203.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Nhập số phòng hoặc một phần SĐT.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hiển thị đúng các hộ khớp.', 'Elicitation.xlsx · Acceptance Criteria · dòng 85'),
('AT-US25-3', 'ACCEPTANCE', 'Tìm kiếm', 'Đo hiệu năng trên MySQL thử nghiệm', 'NEEDS_FIXTURE', 'Cần bộ dữ liệu tải lớn đạt ngưỡng ghi trong tiêu chí trước khi đo.', 'CSDL mẫu ≥ 500 hộ và ≥ 2.000 nhân khẩu', 'Tên chủ hộ Nguyễn Văn An, phòng QA-1203, SĐT 0007000802. Chuẩn bị thêm hộ trùng một phần tên.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Tìm kiếm.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'kết quả hiển thị trong ≤ 2 giây.', 'Elicitation.xlsx · Acceptance Criteria · dòng 86'),
('AT-US25-4', 'ACCEPTANCE', 'Tìm kiếm', 'Java Swing và MySQL', 'PARTIAL', 'Có trạng thái không có dữ liệu phù hợp; cần kiểm tra nội dung gợi ý theo AC.', 'không có hộ nào khớp', 'Tên chủ hộ Nguyễn Văn An, phòng QA-1203, SĐT 0007000802. Chuẩn bị thêm hộ trùng một phần tên.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Tìm kiếm.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hiển thị ''Không tìm thấy'' kèm gợi ý kiểm tra lại từ khóa.', 'Elicitation.xlsx · Acceptance Criteria · dòng 87'),
('AT-US25-5', 'ACCEPTANCE', 'Chọn một hộ', 'Java Swing và MySQL', 'PARTIAL', 'Tra cứu hộ và thu phí đang ở hai màn hình; chưa tự mở khoản kỳ hiện tại từ dòng kết quả.', 'danh sách kết quả', 'Tên chủ hộ Nguyễn Văn An, phòng QA-1203, SĐT 0007000802. Chuẩn bị thêm hộ trùng một phần tên.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Chọn một hộ.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'mở thông tin hộ cùng phí kỳ hiện tại để thu ngay.', 'Elicitation.xlsx · Acceptance Criteria · dòng 88'),
('AT-US26-1', 'ACCEPTANCE', 'Chọn năm 2026', 'Java Swing và MySQL', 'PARTIAL', 'Có xem biên lai theo khoản và kỳ; chưa có màn hình lịch sử cả năm của một hộ.', 'một hộ trong hệ thống', 'Một hộ có các biên lai năm 2026 gồm hai phiếu hợp lệ 100.000 đ và 250.000 đ, một phiếu hủy 50.000 đ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Chọn năm 2026.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hiển thị các khoản đã đóng (kỳ, khoản, số tiền, ngày nộp, số biên lai) và tổng cộng.', 'Elicitation.xlsx · Acceptance Criteria · dòng 89'),
('AT-US26-2', 'ACCEPTANCE', 'Bấm In/Xuất', 'Java Swing và MySQL', 'BACKLOG', 'Chưa có xuất hoặc in lịch sử cả năm theo hộ.', 'lịch sử đóng phí đang hiển thị', 'Một hộ có các biên lai năm 2026 gồm hai phiếu hợp lệ 100.000 đ và 250.000 đ, một phiếu hủy 50.000 đ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Bấm In/Xuất.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'in được lịch sử của hộ trên một trang A4.', 'Elicitation.xlsx · Acceptance Criteria · dòng 90'),
('AT-US26-3', 'ACCEPTANCE', 'Xem tổng cộng', 'Java Swing và MySQL', 'PARTIAL', 'Báo cáo loại trừ biên lai hủy; chưa có tổng riêng trên màn hình lịch sử cả năm của hộ.', 'có biên lai đã hủy', 'Một hộ có các biên lai năm 2026 gồm hai phiếu hợp lệ 100.000 đ và 250.000 đ, một phiếu hủy 50.000 đ.
100.000 + 250.000 = 350.000 đ. Không cộng phiếu 50.000 đ đã hủy.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Xem tổng cộng.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'tổng chỉ tính các biên lai hợp lệ.', 'Elicitation.xlsx · Acceptance Criteria · dòng 91'),
('AT-US27-1', 'ACCEPTANCE', 'Chọn tháng 10/2026 hoặc năm 2026', 'Java Swing và MySQL', 'READY', NULL, 'đã có dữ liệu thu', 'Kỳ 2026-10 và 2026-11. Tạo thu hợp lệ, biên lai hủy, khoản nợ và quỹ ở cả hai kỳ.
Kỳ phí 2026-10 có hai biên lai tháng 10, một biên lai tháng 11 và một biên lai hủy. Đối chiếu theo ngày nhận.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Chọn tháng 10/2026 hoặc năm 2026.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'tổng thu bằng tổng các giao dịch hợp lệ trong kỳ đã chọn.', 'Elicitation.xlsx · Acceptance Criteria · dòng 92'),
('AT-US27-2', 'ACCEPTANCE', 'Xem danh sách nợ đọng', 'Java Swing và MySQL', 'PARTIAL', 'Có danh sách các khoản quá hạn; chưa nhóm số kỳ nợ theo hộ, sắp xếp giảm dần và thêm SĐT theo AC.', 'kỳ đã chọn có hộ chưa nộp đủ', 'Kỳ 2026-10 và 2026-11. Tạo thu hợp lệ, biên lai hủy, khoản nợ và quỹ ở cả hai kỳ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Xem danh sách nợ đọng.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'liệt kê số phòng, chủ hộ, SĐT, số tiền nợ, số kỳ nợ, sắp xếp theo số nợ giảm dần.', 'Elicitation.xlsx · Acceptance Criteria · dòng 93'),
('AT-US27-3', 'ACCEPTANCE', 'Xem thống kê quỹ', 'Java Swing và MySQL', 'READY', NULL, 'một khoản đóng góp tự nguyện', 'Kỳ 2026-10 và 2026-11. Tạo thu hợp lệ, biên lai hủy, khoản nợ và quỹ ở cả hai kỳ.
Quỹ áp dụng cho 3 hộ. Hai hộ góp 50.000 đ và 75.000 đ. Kỳ vọng 2/3 hộ, 66,7% sau làm tròn và 125.000 đ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Xem thống kê quỹ.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hiển thị số hộ đã đóng/số hộ áp dụng (%) và tổng thu.', 'Elicitation.xlsx · Acceptance Criteria · dòng 94'),
('AT-US27-4', 'ACCEPTANCE', 'Bấm Xuất Excel', 'Java Swing và MySQL', 'PARTIAL', 'Có xuất CSV. Cần giữ ca XLSX theo AC để theo dõi định dạng chưa triển khai.', 'bảng thống kê đang hiển thị', 'Kỳ 2026-10 và 2026-11. Tạo thu hợp lệ, biên lai hủy, khoản nợ và quỹ ở cả hai kỳ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Bấm Xuất Excel.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'số liệu trong file khớp 100% với dữ liệu gốc khi đối chiếu mẫu.', 'Elicitation.xlsx · Acceptance Criteria · dòng 95'),
('AT-US28-1', 'ACCEPTANCE', 'Chọn ''Xuất theo mẫu UBND phường''', 'Java Swing và MySQL', 'BACKLOG', 'Chức năng này chưa có luồng tương ứng trong bản Desktop hiện tại.', 'khoản quỹ tự nguyện có số liệu', 'Dùng dữ liệu ba hộ góp quỹ và bản mẫu UBND phường đã xác nhận để đối chiếu tên cột, tổng tiền và bản in.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Chọn ''Xuất theo mẫu UBND phường''.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'file có đúng tiêu đề, thứ tự cột và định dạng theo mẫu đã được UBND phường xác nhận.', 'Elicitation.xlsx · Acceptance Criteria · dòng 96'),
('AT-US28-2', 'ACCEPTANCE', 'Xem file xuất', 'Java Swing và MySQL', 'BACKLOG', 'Chức năng này chưa có luồng tương ứng trong bản Desktop hiện tại.', 'danh sách hộ góp quỹ', 'Dùng dữ liệu ba hộ góp quỹ và bản mẫu UBND phường đã xác nhận để đối chiếu tên cột, tổng tiền và bản in.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Xem file xuất.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'mỗi hộ một dòng, số thứ tự liên tục, có tổng cộng từng quỹ ở cuối.', 'Elicitation.xlsx · Acceptance Criteria · dòng 97'),
('AT-US28-3', 'ACCEPTANCE', 'In thử', 'Java Swing và MySQL', 'BACKLOG', 'Chức năng này chưa có luồng tương ứng trong bản Desktop hiện tại.', 'file đã xuất', 'Dùng dữ liệu ba hộ góp quỹ và bản mẫu UBND phường đã xác nhận để đối chiếu tên cột, tổng tiền và bản in.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. In thử.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'vừa khổ giấy A4 ngang, không bị cắt cột.', 'Elicitation.xlsx · Acceptance Criteria · dòng 98'),
('AT-US29-1', 'ACCEPTANCE', 'Chọn ''Báo cáo công khai quý''', 'Java Swing và MySQL', 'BACKLOG', 'Chức năng này chưa có luồng tương ứng trong bản Desktop hiện tại.', 'quý 3/2026 đã có dữ liệu', 'Quý III/2026 có ba tháng thu. Chuẩn bị thống kê tháng làm đối chứng và một hộ có CCCD/SĐT giả.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Chọn ''Báo cáo công khai quý''.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hiển thị tổng thu từng khoản, số hộ đã nộp/chưa nộp và không lộ CCCD, SĐT.', 'Elicitation.xlsx · Acceptance Criteria · dòng 99'),
('AT-US29-2', 'ACCEPTANCE', 'Bấm In', 'Java Swing và MySQL', 'BACKLOG', 'Chức năng này chưa có luồng tương ứng trong bản Desktop hiện tại.', 'báo cáo công khai đang hiển thị', 'Quý III/2026 có ba tháng thu. Chuẩn bị thống kê tháng làm đối chứng và một hộ có CCCD/SĐT giả.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Bấm In.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'in được trên giấy A4 phù hợp để dán bảng tin.', 'Elicitation.xlsx · Acceptance Criteria · dòng 100'),
('AT-US29-3', 'ACCEPTANCE', 'Đối chiếu tổng', 'Java Swing và MySQL', 'BACKLOG', 'Chức năng này chưa có luồng tương ứng trong bản Desktop hiện tại.', 'báo cáo công khai và thống kê tháng', 'Quý III/2026 có ba tháng thu. Chuẩn bị thống kê tháng làm đối chứng và một hộ có CCCD/SĐT giả.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Đối chiếu tổng.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'số liệu khớp với US-27.', 'Elicitation.xlsx · Acceptance Criteria · dòng 101'),
('AT-US30-1', 'ACCEPTANCE', 'Đăng nhập và mở lịch sử phí', 'Java Swing và MySQL', 'OUT_OF_SCOPE', 'Ưu tiên Won’t trong Product Backlog. Giữ ca để truy vết và lập kế hoạch cho bản sau.', 'cư dân có tài khoản/mã hộ trên cổng cư dân', 'Tạo hai tài khoản cư dân giả lập, mỗi tài khoản liên kết một hộ khác nhau có lịch sử phí.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Đăng nhập và mở lịch sử phí.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'chỉ thấy lịch sử của hộ mình.', 'Elicitation.xlsx · Acceptance Criteria · dòng 102'),
('AT-US30-2', 'ACCEPTANCE', 'Cố truy cập dữ liệu của hộ khác', 'Java Swing và MySQL', 'OUT_OF_SCOPE', 'Ưu tiên Won’t trong Product Backlog. Giữ ca để truy vết và lập kế hoạch cho bản sau.', 'cư dân đã đăng nhập', 'Tạo hai tài khoản cư dân giả lập, mỗi tài khoản liên kết một hộ khác nhau có lịch sử phí.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Cố truy cập dữ liệu của hộ khác.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống từ chối.', 'Elicitation.xlsx · Acceptance Criteria · dòng 103'),
('AT-US31-1', 'ACCEPTANCE', 'Tính phí tháng', 'Java Swing và MySQL', 'OUT_OF_SCOPE', 'Ưu tiên Won’t trong Product Backlog. Giữ ca để truy vết và lập kế hoạch cho bản sau.', 'hộ đăng ký 1 xe máy và 1 ô tô', 'Hộ QA-1203 có một xe máy và một ô tô với biển số giả lập riêng. Chuẩn bị ngày thêm/ngừng giữa kỳ.
Xe máy 70.000 đ, ô tô 1.200.000 đ, cùng một kỳ. Kỳ vọng tổng 1.270.000 đ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Tính phí tháng.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'phí gửi xe = 70.000 + 1.200.000 = 1.270.000 đ.', 'Elicitation.xlsx · Acceptance Criteria · dòng 104'),
('AT-US31-2', 'ACCEPTANCE', 'Tính phí tháng đó', 'Java Swing và MySQL', 'OUT_OF_SCOPE', 'Ưu tiên Won’t trong Product Backlog. Giữ ca để truy vết và lập kế hoạch cho bản sau.', 'hộ thêm hoặc ngừng gửi xe giữa tháng', 'Hộ QA-1203 có một xe máy và một ô tô với biển số giả lập riêng. Chuẩn bị ngày thêm/ngừng giữa kỳ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Tính phí tháng đó.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'phí được tính theo quy tắc BQT đã xác nhận.', 'Elicitation.xlsx · Acceptance Criteria · dòng 105'),
('AT-US31-3', 'ACCEPTANCE', 'Đăng ký thêm xe cùng biển số', 'Java Swing và MySQL', 'OUT_OF_SCOPE', 'Ưu tiên Won’t trong Product Backlog. Giữ ca để truy vết và lập kế hoạch cho bản sau.', 'biển số xe đã đăng ký', 'Hộ QA-1203 có một xe máy và một ô tô với biển số giả lập riêng. Chuẩn bị ngày thêm/ngừng giữa kỳ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Đăng ký thêm xe cùng biển số.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống báo trùng và không lưu.', 'Elicitation.xlsx · Acceptance Criteria · dòng 106'),
('AT-US32-1', 'ACCEPTANCE', 'Thủ quỹ nhập số tiền và kỳ', 'Java Swing và MySQL', 'OUT_OF_SCOPE', 'Ưu tiên Won’t trong Product Backlog. Giữ ca để truy vết và lập kế hoạch cho bản sau.', 'thông báo tiền điện của hộ A là 350.000 đ', 'Hai hộ, hai nhà cung cấp mẫu, một thông báo tiền điện 350.000 đ và một dòng tiền nước.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Thủ quỹ nhập số tiền và kỳ.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'khoản ''Điện'' được ghi cho hộ A trong kỳ đó.', 'Elicitation.xlsx · Acceptance Criteria · dòng 107'),
('AT-US32-2', 'ACCEPTANCE', 'Xem thống kê thu hộ', 'Java Swing và MySQL', 'OUT_OF_SCOPE', 'Ưu tiên Won’t trong Product Backlog. Giữ ca để truy vết và lập kế hoạch cho bản sau.', 'đã thu hộ nhiều hộ', 'Hai hộ, hai nhà cung cấp mẫu, một thông báo tiền điện 350.000 đ và một dòng tiền nước.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Xem thống kê thu hộ.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'tổng thu hộ được thống kê riêng theo từng nhà cung cấp.', 'Elicitation.xlsx · Acceptance Criteria · dòng 108'),
('AT-US32-3', 'ACCEPTANCE', 'Dùng lưới nhập hàng loạt', 'Java Swing và MySQL', 'OUT_OF_SCOPE', 'Ưu tiên Won’t trong Product Backlog. Giữ ca để truy vết và lập kế hoạch cho bản sau.', 'nhiều hộ cần nhập', 'Hai hộ, hai nhà cung cấp mẫu, một thông báo tiền điện 350.000 đ và một dòng tiền nước.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Dùng lưới nhập hàng loạt.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'nhập được nhiều hộ cùng lúc như US-23.', 'Elicitation.xlsx · Acceptance Criteria · dòng 109'),
('AT-TS01-1', 'ACCEPTANCE', 'Đến giờ sao lưu đã cấu hình (mặc định 23:00 hằng ngày)', 'Sao lưu và khôi phục MySQL', 'PARTIAL', 'Có backup.ps1; giờ chạy cần cấu hình bằng Task Scheduler.', 'MySQL server đang hoạt động', 'Sử dụng MySQL thử nghiệm, thư mục lưu backup riêng và ít nhất một hộ, một khoản phải thu, một biên lai.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Đến giờ sao lưu đã cấu hình (mặc định 23:00 hằng ngày).
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'tạo file backup đầy đủ có tên chứa ngày giờ.', 'Elicitation.xlsx · Acceptance Criteria · dòng 110'),
('AT-TS01-2', 'ACCEPTANCE', 'Kiểm tra lưu trữ', 'Sao lưu và khôi phục MySQL', 'BACKLOG', 'Script hiện tạo tệp sao lưu; chưa có cơ chế giữ 30 bản và ghi nhật ký theo AC.', 'sao lưu hoàn tất', 'Sử dụng MySQL thử nghiệm, thư mục lưu backup riêng và ít nhất một hộ, một khoản phải thu, một biên lai.
Tạo 31 lần sao lưu thử nghiệm hoặc 31 tệp công cụ nhận diện. Đối chiếu tập bản lưu và nhật ký.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Kiểm tra lưu trữ.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'giữ ít nhất 30 bản gần nhất và ghi log thành công/thất bại.', 'Elicitation.xlsx · Acceptance Criteria · dòng 111'),
('AT-TS01-3', 'ACCEPTANCE', 'Admin đăng nhập lần kế tiếp', 'Sao lưu và khôi phục MySQL', 'BACKLOG', 'Chưa có thông báo lỗi sao lưu ở lần đăng nhập sau.', 'sao lưu thất bại', 'Sử dụng MySQL thử nghiệm, thư mục lưu backup riêng và ít nhất một hộ, một khoản phải thu, một biên lai.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Admin đăng nhập lần kế tiếp.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống hiển thị cảnh báo sao lưu lỗi.', 'Elicitation.xlsx · Acceptance Criteria · dòng 112'),
('AT-TS01-4', 'ACCEPTANCE', 'Khôi phục lên CSDL thử nghiệm', 'Sao lưu và khôi phục MySQL', 'READY', NULL, 'một bản backup', 'Sử dụng MySQL thử nghiệm, thư mục lưu backup riêng và ít nhất một hộ, một khoản phải thu, một biên lai.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Khôi phục lên CSDL thử nghiệm.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'dữ liệu khớp bản gốc (đã kiểm thử khôi phục ≥ 1 lần trước khi phát hành).', 'Elicitation.xlsx · Acceptance Criteria · dòng 113'),
('AT-TS02-1', 'ACCEPTANCE', 'Thao tác hoàn tất', 'Java Swing và đối chiếu SQL', 'PARTIAL', 'Có nhật ký thao tác chính; giá trị cũ/mới mới có ở một phần thao tác.', 'người dùng xóa hộ, sửa số tiền thu hoặc hủy biên lai', 'Phiên Admin và Thủ quỹ; ba thao tác mẫu ngừng hộ, ghi/hủy biên lai. Ghi số dòng nhật ký ban đầu.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Thao tác hoàn tất.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'ghi log gồm người thực hiện, thời gian, loại thao tác, đối tượng, giá trị cũ và mới.', 'Elicitation.xlsx · Acceptance Criteria · dòng 114'),
('AT-TS02-2', 'ACCEPTANCE', 'Lọc theo người, thời gian, loại thao tác', 'Java Swing và MySQL', 'BACKLOG', 'Nhật ký hiện tải danh sách gần đây; chưa có bộ lọc theo ba trường của AC.', 'Admin mở audit log', 'Phiên Admin và Thủ quỹ; ba thao tác mẫu ngừng hộ, ghi/hủy biên lai. Ghi số dòng nhật ký ban đầu.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Lọc theo người, thời gian, loại thao tác.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hiển thị đúng các bản ghi khớp bộ lọc.', 'Elicitation.xlsx · Acceptance Criteria · dòng 115'),
('AT-TS02-3', 'ACCEPTANCE', 'Tìm cách sửa hoặc xóa log từ giao diện', 'Java Swing và MySQL', 'READY', NULL, 'audit log đã có dữ liệu', 'Phiên Admin và Thủ quỹ; ba thao tác mẫu ngừng hộ, ghi/hủy biên lai. Ghi số dòng nhật ký ban đầu.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Tìm cách sửa hoặc xóa log từ giao diện.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'không có chức năng nào cho phép (kể cả Admin).', 'Elicitation.xlsx · Acceptance Criteria · dòng 116'),
('AT-TS02-4', 'ACCEPTANCE', 'Xuất thành công', 'Java Swing và MySQL', 'BACKLOG', 'Chưa có ghi nhật ký ứng dụng cho thao tác xuất báo cáo.', 'người dùng xuất báo cáo chứa dữ liệu cá nhân', 'Phiên Admin và Thủ quỹ; ba thao tác mẫu ngừng hộ, ghi/hủy biên lai. Ghi số dòng nhật ký ban đầu.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Xuất thành công.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'audit log ghi nhận lần xuất.', 'Elicitation.xlsx · Acceptance Criteria · dòng 117'),
('AT-TS03-1', 'ACCEPTANCE', 'Thao tác cần truy cập dữ liệu', 'Đo hiệu năng trên MySQL thử nghiệm', 'READY', NULL, 'mất kết nối tới MySQL server', 'MySQL thử nghiệm và biểu mẫu đang có dữ liệu giả lập. Gián đoạn rồi hồi phục kết nối trên máy thử.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Thao tác cần truy cập dữ liệu.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hiển thị hộp thoại tiếng Việt ''Không kết nối được máy chủ dữ liệu'' trong ≤ 10 giây và ứng dụng không treo.', 'Elicitation.xlsx · Acceptance Criteria · dòng 118'),
('AT-TS03-2', 'ACCEPTANCE', 'Bấm Thử lại', 'Java Swing và MySQL', 'PARTIAL', 'Có thể chạy lại thao tác khi kết nối phục hồi; chưa có nút Thử lại riêng.', 'kết nối đã khôi phục', 'MySQL thử nghiệm và biểu mẫu đang có dữ liệu giả lập. Gián đoạn rồi hồi phục kết nối trên máy thử.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Bấm Thử lại.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'tiếp tục làm việc được mà không phải khởi động lại.', 'Elicitation.xlsx · Acceptance Criteria · dòng 119'),
('AT-TS03-3', 'ACCEPTANCE', 'Thao tác Lưu thất bại', 'Java Swing và đối chiếu SQL', 'PARTIAL', 'Có giao dịch rollback. Cần kiểm tra dữ liệu đã gõ có còn sau khi lỗi form.', 'đang lưu dữ liệu thì mất kết nối', 'MySQL thử nghiệm và biểu mẫu đang có dữ liệu giả lập. Gián đoạn rồi hồi phục kết nối trên máy thử.
Tạo lô hai dòng, đặt gián đoạn trước COMMIT trên MySQL thử nghiệm. Sau kết nối lại, kiểm tra 0 dòng mới.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Thao tác Lưu thất bại.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'không ghi dữ liệu nửa chừng (rollback) và nội dung form vẫn còn để lưu lại.', 'Elicitation.xlsx · Acceptance Criteria · dòng 120'),
('AT-TS04-1', 'ACCEPTANCE', 'Chạy ≥ 50 lần tìm kiếm cư dân', 'Đo hiệu năng trên MySQL thử nghiệm', 'NEEDS_FIXTURE', 'Cần bộ dữ liệu tải lớn đạt ngưỡng ghi trong tiêu chí trước khi đo.', 'CSDL mẫu ≥ 500 hộ, ≥ 2.000 nhân khẩu, ≥ 12 kỳ phí', 'Dùng bộ tải tối thiểu 500 hộ, 2.000 nhân khẩu và 12 kỳ. Bộ demo_full.sql nhỏ hơn; không dùng nó để kết luận đạt tải này.
Chạy ít nhất 50 truy vấn với tên, số phòng và SĐT. Ghi số liệu từng lần, số truy vấn ≤ 2 giây và tỷ lệ.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Chạy ≥ 50 lần tìm kiếm cư dân.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'thời gian phản hồi ≤ 2 giây ở ≥ 95% số lần.', 'Elicitation.xlsx · Acceptance Criteria · dòng 121'),
('AT-TS04-2', 'ACCEPTANCE', 'Kiểm tra thiết kế CSDL', 'Java Swing và đối chiếu SQL', 'READY', NULL, 'các bảng hộ và nhân khẩu', 'Dùng bộ tải tối thiểu 500 hộ, 2.000 nhân khẩu và 12 kỳ. Bộ demo_full.sql nhỏ hơn; không dùng nó để kết luận đạt tải này.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Kiểm tra thiết kế CSDL.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'có chỉ mục trên tên chủ hộ, số phòng, SĐT, CCCD.', 'Elicitation.xlsx · Acceptance Criteria · dòng 122'),
('AT-TS04-3', 'ACCEPTANCE', 'Mở màn hình thống kê tháng', 'Đo hiệu năng trên MySQL thử nghiệm', 'NEEDS_FIXTURE', 'Cần bộ dữ liệu tải lớn đạt ngưỡng ghi trong tiêu chí trước khi đo.', 'CSDL mẫu như trên', 'Dùng bộ tải tối thiểu 500 hộ, 2.000 nhân khẩu và 12 kỳ. Bộ demo_full.sql nhỏ hơn; không dùng nó để kết luận đạt tải này.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Mở màn hình thống kê tháng.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hiển thị trong ≤ 5 giây (đề xuất của nhóm).', 'Elicitation.xlsx · Acceptance Criteria · dòng 123'),
('AT-TS05-1', 'ACCEPTANCE', 'Admin chọn Nhập dữ liệu', 'Java Swing và MySQL', 'BACKLOG', 'Chức năng này chưa có luồng tương ứng trong bản Desktop hiện tại.', 'file Excel theo mẫu (số phòng, diện tích, chủ hộ, SĐT)', 'Dùng workbook giả với tên cột chuẩn, một dòng hợp lệ, một dòng trùng phòng và một dòng diện tích sai.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Admin chọn Nhập dữ liệu.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống xem trước dữ liệu, báo dòng lỗi/trùng và chỉ nhập dòng hợp lệ sau khi xác nhận.', 'Elicitation.xlsx · Acceptance Criteria · dòng 124'),
('AT-TS05-2', 'ACCEPTANCE', 'Xem kết quả', 'Java Swing và MySQL', 'BACKLOG', 'Chức năng này chưa có luồng tương ứng trong bản Desktop hiện tại.', 'nhập xong', 'Dùng workbook giả với tên cột chuẩn, một dòng hợp lệ, một dòng trùng phòng và một dòng diện tích sai.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Xem kết quả.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hiển thị tóm tắt số dòng đã nhập, bỏ qua, lỗi và ghi audit log.', 'Elicitation.xlsx · Acceptance Criteria · dòng 125'),
('AT-TS05-3', 'ACCEPTANCE', 'Chọn nhập', 'Java Swing và MySQL', 'BACKLOG', 'Chức năng này chưa có luồng tương ứng trong bản Desktop hiện tại.', 'file thiếu cột bắt buộc', 'Dùng workbook giả với tên cột chuẩn, một dòng hợp lệ, một dòng trùng phòng và một dòng diện tích sai.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Chọn nhập.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hệ thống từ chối và hướng dẫn tải file mẫu.', 'Elicitation.xlsx · Acceptance Criteria · dòng 126'),
('AT-TS06-1', 'ACCEPTANCE', 'Thực hiện ''ghi nhận nộp phí''', 'UAT với giao diện BlueMoon', 'PARTIAL', 'Có luồng ghi thu. Đếm từ màn hình chính theo đúng AC, khác ca US-18 tính từ lúc chọn hộ.', 'màn hình chính', 'Chuẩn bị ít nhất hai thủ quỹ đại diện cho nhóm người dùng mục tiêu và kịch bản ghi nhận thao tác.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Thực hiện ''ghi nhận nộp phí''.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'mất tối đa 3 bước kể từ màn hình chính.', 'Elicitation.xlsx · Acceptance Criteria · dòng 127'),
('AT-TS06-2', 'ACCEPTANCE', 'Làm tác vụ chuẩn (tìm hộ → ghi nhận nộp → in biên lai)', 'UAT với giao diện BlueMoon', 'READY', NULL, '≥ 2 người dùng lớn tuổi tham gia UAT', 'Chuẩn bị ít nhất hai thủ quỹ đại diện cho nhóm người dùng mục tiêu và kịch bản ghi nhận thao tác.
Mỗi người chạy tìm hộ → ghi thu → in biên lai một lần. Ghi bảng thời gian, hỗ trợ cần dùng và phần trăm hoàn thành.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Làm tác vụ chuẩn (tìm hộ → ghi nhận nộp → in biên lai).
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', '≥ 80% hoàn thành không cần trợ giúp.', 'Elicitation.xlsx · Acceptance Criteria · dòng 128'),
('AT-TS06-3', 'ACCEPTANCE', 'Hệ thống thông báo', 'Java Swing và MySQL', 'PARTIAL', 'Thông báo nhập liệu có tiếng Việt; một số lỗi MySQL khác có mã kỹ thuật.', 'có lỗi nhập liệu', 'Chuẩn bị ít nhất hai thủ quỹ đại diện cho nhóm người dùng mục tiêu và kịch bản ghi nhận thao tác.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Hệ thống thông báo.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'thông báo bằng tiếng Việt dễ hiểu, nêu cách sửa, không hiển thị mã lỗi kỹ thuật.', 'Elicitation.xlsx · Acceptance Criteria · dòng 129'),
('AT-TS07-1', 'ACCEPTANCE', 'Lưu, hiển thị và xuất báo cáo', 'Java Swing và MySQL', 'READY', NULL, 'tên có dấu tiếng Việt', 'Nguyễn Thị Ánh, phòng QA-1203, số tiền 1.270.000, ngày 05/03/2026. Chuẩn bị CSV và máy in PDF nếu ca yêu cầu.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Lưu, hiển thị và xuất báo cáo.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'không bị mất dấu hoặc lỗi font (UTF-8, utf8mb4 trên MySQL).', 'Elicitation.xlsx · Acceptance Criteria · dòng 130'),
('AT-TS07-2', 'ACCEPTANCE', 'Hiển thị trên màn hình và biên lai', 'Java Swing và MySQL', 'READY', NULL, 'số tiền 1270000', 'Nguyễn Thị Ánh, phòng QA-1203, số tiền 1.270.000, ngày 05/03/2026. Chuẩn bị CSV và máy in PDF nếu ca yêu cầu.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Hiển thị trên màn hình và biên lai.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'hiển thị ''1.270.000 đ''; ngày hiển thị dd/MM/yyyy.', 'Elicitation.xlsx · Acceptance Criteria · dòng 131'),
('AT-TS07-3', 'ACCEPTANCE', 'Mở bằng Excel/trình đọc PDF', 'Java Swing và MySQL', 'PARTIAL', 'Có CSV và in qua máy in PDF; chưa có xuất XLSX/PDF riêng cho báo cáo.', 'báo cáo Excel/PDF được xuất', 'Nguyễn Thị Ánh, phòng QA-1203, số tiền 1.270.000, ngày 05/03/2026. Chuẩn bị CSV và máy in PDF nếu ca yêu cầu.', '1. Thiết lập điều kiện đầu và ghi lại trạng thái trước khi thử.
2. Mở bằng Excel/trình đọc PDF.
3. Đối chiếu kết quả mong đợi; lưu số liệu, log hoặc ảnh kiểm thử liên quan.', 'không lỗi font và không tràn cột.', 'Elicitation.xlsx · Acceptance Criteria · dòng 132'),
('TC01', 'REGRESSION', 'Đăng ký hợp lệ', 'MySQL + GUI', 'READY', NULL, 'Tên thuquy29 chưa tồn tại', 'Tên thuquy29 chưa tồn tại', 'Điền thông tin hợp lệ và bấm đăng ký', 'Hồ sơ Chờ duyệt, chưa đăng nhập được', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 5'),
('TC02', 'REGRESSION', 'Trùng tên đăng nhập', 'MySQL + GUI', 'READY', NULL, 'Có thuquy29', 'Có thuquy29', 'Đăng ký lại tên thuquy29', 'Từ chối lưu bản ghi trùng', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 6'),
('TC03', 'REGRESSION', 'Duyệt và đăng nhập', 'MySQL + GUI', 'READY', NULL, 'Tài khoản Chờ duyệt', 'Tài khoản Chờ duyệt', 'Admin chọn Thủ quỹ và Hoạt động; đăng nhập tài khoản mới', 'Thủ quỹ vào được hộ, khoản thu và thu phí', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 7'),
('TC04', 'REGRESSION', 'Khóa người dùng', 'MySQL + GUI', 'READY', NULL, 'Thủ quỹ đang hoạt động', 'Thủ quỹ đang hoạt động', 'Admin khóa thủ quỹ, thử truy vấn bằng phiên cũ và đăng nhập lại', 'Phiên cũ bị chặn ở thao tác kế tiếp; đăng nhập bị từ chối', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 8'),
('TC05', 'REGRESSION', 'Chặn ngoài quyền', 'MySQL', 'READY', NULL, 'Phiên Thủ quỹ', 'Phiên Thủ quỹ', 'Gọi chức năng quản trị tài khoản qua Store', 'Bị từ chối', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 9'),
('TC06', 'REGRESSION', 'Trùng phòng', 'MySQL + GUI', 'READY', NULL, 'Đã có A101', 'Đã có A101', 'Thêm một hộ khác phòng A101', 'Từ chối bản ghi trùng', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 10'),
('TC07', 'REGRESSION', 'Kiểm tra diện tích', 'Java', 'READY', NULL, 'Diện tích 0', 'Diện tích 0', 'Chạy kiểm tra area với 0', 'Từ chối giá trị 0', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 11'),
('TC08', 'REGRESSION', 'Ghi tạm vắng', 'MySQL + GUI', 'READY', NULL, 'Có nhân khẩu hợp lệ', 'Có nhân khẩu hợp lệ', 'Ghi tạm vắng hôm nay đến hai ngày sau; lọc hôm nay', 'Có nhân khẩu trong báo cáo tạm vắng', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 12'),
('TC09', 'REGRESSION', 'CCCD trùng', 'MySQL + GUI', 'READY', NULL, 'Đã dùng CCCD mẫu', 'Đã dùng CCCD mẫu', 'Tạo người mới với cùng CCCD', 'Từ chối và giữ hồ sơ cũ', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 13'),
('TC10', 'REGRESSION', 'Tính phí bắt buộc', 'Java', 'READY', NULL, 'Diện tích 65,50 m²; đơn giá 5.000', 'Diện tích 65,50 m²; đơn giá 5.000', 'Chạy hàm tính phí', '327.500 đ', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 14'),
('TC11', 'REGRESSION', 'Biên đơn giá', 'Java', 'READY', NULL, 'Phí dịch vụ 2.499 hoặc 16.501', 'Phí dịch vụ 2.499 hoặc 16.501', 'Chạy kiểm tra hai đơn giá', 'Từ chối cả hai', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 15'),
('TC12', 'REGRESSION', 'Trùng loại phí', 'MySQL + GUI', 'READY', NULL, 'Đã tạo phí dịch vụ tháng hiện tại', 'Đã tạo phí dịch vụ tháng hiện tại', 'Tạo một phí dịch vụ khác cùng kỳ', 'Ràng buộc kỳ và loại chặn trùng', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 16'),
('TC13', 'REGRESSION', 'Thu một phần và đủ', 'MySQL + GUI', 'READY', NULL, 'A101 còn phải nộp 400.000', 'A101 còn phải nộp 400.000', 'Thu 150.000 rồi 250.000', 'Còn 250.000 rồi 0; có hai phiếu hợp lệ', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 17'),
('TC14', 'REGRESSION', 'Thu vượt số dư', 'Java', 'READY', NULL, 'Phải nộp 800, đã thu 201', 'Phải nộp 800, đã thu 201', 'Kiểm tra thu thêm 600', 'Từ chối vì chỉ còn 599', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 18'),
('TC15', 'REGRESSION', 'Số tiền không hợp lệ', 'Java', 'READY', NULL, 'Nhập -100 hoặc 1,50', 'Nhập -100 hoặc 1,50', 'Chạy kiểm tra số tiền', 'Từ chối số âm và tiền lẻ', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 19'),
('TC16', 'REGRESSION', 'In và in lại biên lai', 'UAT + in PDF', 'READY', NULL, 'Đã thu phí phòng A101', 'Đã thu phí phòng A101', 'Mở Biên lai, xem và in thử PDF', 'Biên lai có mã, phòng, khoản, số tiền, người thu và giờ thu', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 20'),
('TC17', 'REGRESSION', 'Hủy biên lai', 'MySQL + GUI', 'READY', NULL, 'Đã thu 400.000, gồm một phiếu 150.000', 'Đã thu 400.000, gồm một phiếu 150.000', 'Admin hủy phiếu 150.000 kèm lý do', 'Còn nợ 150.000; phiếu và nhật ký hủy còn trong CSDL', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 21'),
('TC18', 'REGRESSION', 'Nhập lưới và rollback', 'MySQL + GUI', 'READY', NULL, 'Có quỹ và hai hộ', 'Có quỹ và hai hộ', 'Nhập một số tiền hợp lệ và một số âm; sửa lại rồi lưu', 'Lần đầu không có phiếu; lần sau đủ hai phiếu', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 22'),
('TC19', 'REGRESSION', 'Tỷ lệ quỹ và đối chiếu', 'MySQL + GUI', 'READY', NULL, 'Quỹ áp dụng ba hộ; hai hộ góp 50.000 và 75.000', 'Quỹ áp dụng ba hộ; hai hộ góp 50.000 và 75.000', 'Mở Thống kê, chọn kỳ', 'Quỹ 125.000 đ; 66,7%; không sinh nợ quỹ', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 23'),
('TC20', 'REGRESSION', 'Tách kỳ với ngày nhận', 'MySQL + GUI', 'READY', NULL, 'Khoản kỳ tháng trước, thu tháng này', 'Khoản kỳ tháng trước, thu tháng này', 'Xem hai kỳ tháng lần lượt', 'Khoản theo kỳ nằm ở tháng trước; thực thu hiện tháng này', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 24'),
('TC21', 'REGRESSION', 'Công nợ quá hạn', 'MySQL + GUI', 'READY', NULL, 'Khoản bắt buộc còn thiếu và hạn trước hôm nay', 'Khoản bắt buộc còn thiếu và hạn trước hôm nay', 'Tải Công nợ quá hạn', 'Có khoản bắt buộc còn thiếu; quỹ không xuất hiện', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 25'),
('TC22', 'REGRESSION', 'Sao lưu và phục hồi', 'MySQL + vận hành', 'READY', NULL, 'MySQL test và quyền sao lưu', 'MySQL test và quyền sao lưu', 'Chạy backup.ps1, nạp dump vào instance riêng', 'Đối chiếu được hộ, khoản và biên lai', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 26'),
('TC23', 'REGRESSION', 'Ổn định kết nối và tìm kiếm', 'MySQL + đo', 'READY', NULL, 'CSDL kiểm thử; số lượng bản ghi được ghi lại', 'CSDL kiểm thử; số lượng bản ghi được ghi lại', 'Ngắt kết nối thử; đo 20 truy vấn tìm kiếm đại diện', 'Giao diện vẫn phản hồi; ghi thời gian và tỷ lệ truy vấn ≤2 giây', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 27'),
('TC24', 'REGRESSION', 'Mật khẩu đúng và sai', 'Java', 'READY', NULL, 'Có chuỗi băm được tạo từ mật khẩu mẫu', 'Có chuỗi băm được tạo từ mật khẩu mẫu', 'Kiểm tra mật khẩu hợp lệ và sai', 'Đúng được chấp nhận, sai bị từ chối', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 28'),
('TC25', 'REGRESSION', 'Hai thủ quỹ cùng thu', 'MySQL + hai phiên', 'READY', NULL, 'Một khoản còn 400.000 đ, hai máy truy cập', 'Một khoản còn 400.000 đ, hai máy truy cập', 'Cả hai gửi phiếu 400.000 đ', 'Chỉ một phiếu hợp lệ, công nợ không âm', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 29')
ON DUPLICATE KEY UPDATE case_id = qa_case.case_id;


INSERT INTO qa_case_criterion (case_id, criterion_id, link_kind) VALUES
('AT-US01-1', 'AC-US01-1', 'PRIMARY'),
('AT-US01-2', 'AC-US01-2', 'PRIMARY'),
('AT-US01-3', 'AC-US01-3', 'PRIMARY'),
('AT-US02-1', 'AC-US02-1', 'PRIMARY'),
('AT-US02-2', 'AC-US02-2', 'PRIMARY'),
('AT-US02-3', 'AC-US02-3', 'PRIMARY'),
('AT-US03-1', 'AC-US03-1', 'PRIMARY'),
('AT-US03-2', 'AC-US03-2', 'PRIMARY'),
('AT-US03-3', 'AC-US03-3', 'PRIMARY'),
('AT-US03-4', 'AC-US03-4', 'PRIMARY'),
('AT-US04-1', 'AC-US04-1', 'PRIMARY'),
('AT-US04-2', 'AC-US04-2', 'PRIMARY'),
('AT-US04-3', 'AC-US04-3', 'PRIMARY'),
('AT-US05-1', 'AC-US05-1', 'PRIMARY'),
('AT-US05-2', 'AC-US05-2', 'PRIMARY'),
('AT-US05-3', 'AC-US05-3', 'PRIMARY'),
('AT-US05-4', 'AC-US05-4', 'PRIMARY'),
('AT-US06-1', 'AC-US06-1', 'PRIMARY'),
('AT-US06-2', 'AC-US06-2', 'PRIMARY'),
('AT-US06-3', 'AC-US06-3', 'PRIMARY'),
('AT-US07-1', 'AC-US07-1', 'PRIMARY'),
('AT-US07-2', 'AC-US07-2', 'PRIMARY'),
('AT-US07-3', 'AC-US07-3', 'PRIMARY'),
('AT-US07-4', 'AC-US07-4', 'PRIMARY'),
('AT-US08-1', 'AC-US08-1', 'PRIMARY'),
('AT-US08-2', 'AC-US08-2', 'PRIMARY'),
('AT-US08-3', 'AC-US08-3', 'PRIMARY'),
('AT-US08-4', 'AC-US08-4', 'PRIMARY'),
('AT-US09-1', 'AC-US09-1', 'PRIMARY'),
('AT-US09-2', 'AC-US09-2', 'PRIMARY'),
('AT-US09-3', 'AC-US09-3', 'PRIMARY'),
('AT-US09-4', 'AC-US09-4', 'PRIMARY'),
('AT-US10-1', 'AC-US10-1', 'PRIMARY'),
('AT-US10-2', 'AC-US10-2', 'PRIMARY'),
('AT-US10-3', 'AC-US10-3', 'PRIMARY'),
('AT-US10-4', 'AC-US10-4', 'PRIMARY'),
('AT-US11-1', 'AC-US11-1', 'PRIMARY'),
('AT-US11-2', 'AC-US11-2', 'PRIMARY'),
('AT-US12-1', 'AC-US12-1', 'PRIMARY'),
('AT-US12-2', 'AC-US12-2', 'PRIMARY'),
('AT-US13-1', 'AC-US13-1', 'PRIMARY'),
('AT-US13-2', 'AC-US13-2', 'PRIMARY'),
('AT-US13-3', 'AC-US13-3', 'PRIMARY'),
('AT-US13-4', 'AC-US13-4', 'PRIMARY'),
('AT-US14-1', 'AC-US14-1', 'PRIMARY'),
('AT-US14-2', 'AC-US14-2', 'PRIMARY'),
('AT-US14-3', 'AC-US14-3', 'PRIMARY'),
('AT-US14-4', 'AC-US14-4', 'PRIMARY'),
('AT-US15-1', 'AC-US15-1', 'PRIMARY'),
('AT-US15-2', 'AC-US15-2', 'PRIMARY'),
('AT-US15-3', 'AC-US15-3', 'PRIMARY'),
('AT-US16-1', 'AC-US16-1', 'PRIMARY'),
('AT-US16-2', 'AC-US16-2', 'PRIMARY'),
('AT-US16-3', 'AC-US16-3', 'PRIMARY'),
('AT-US16-4', 'AC-US16-4', 'PRIMARY'),
('AT-US17-1', 'AC-US17-1', 'PRIMARY'),
('AT-US17-2', 'AC-US17-2', 'PRIMARY'),
('AT-US18-1', 'AC-US18-1', 'PRIMARY'),
('AT-US18-2', 'AC-US18-2', 'PRIMARY'),
('AT-US18-3', 'AC-US18-3', 'PRIMARY'),
('AT-US18-4', 'AC-US18-4', 'PRIMARY'),
('AT-US19-1', 'AC-US19-1', 'PRIMARY'),
('AT-US19-2', 'AC-US19-2', 'PRIMARY'),
('AT-US19-3', 'AC-US19-3', 'PRIMARY'),
('AT-US20-1', 'AC-US20-1', 'PRIMARY'),
('AT-US20-2', 'AC-US20-2', 'PRIMARY'),
('AT-US20-3', 'AC-US20-3', 'PRIMARY'),
('AT-US21-1', 'AC-US21-1', 'PRIMARY'),
('AT-US21-2', 'AC-US21-2', 'PRIMARY'),
('AT-US21-3', 'AC-US21-3', 'PRIMARY'),
('AT-US22-1', 'AC-US22-1', 'PRIMARY'),
('AT-US22-2', 'AC-US22-2', 'PRIMARY'),
('AT-US22-3', 'AC-US22-3', 'PRIMARY'),
('AT-US22-4', 'AC-US22-4', 'PRIMARY'),
('AT-US23-1', 'AC-US23-1', 'PRIMARY'),
('AT-US23-2', 'AC-US23-2', 'PRIMARY'),
('AT-US23-3', 'AC-US23-3', 'PRIMARY'),
('AT-US23-4', 'AC-US23-4', 'PRIMARY'),
('AT-US24-1', 'AC-US24-1', 'PRIMARY'),
('AT-US24-2', 'AC-US24-2', 'PRIMARY'),
('AT-US25-1', 'AC-US25-1', 'PRIMARY'),
('AT-US25-2', 'AC-US25-2', 'PRIMARY'),
('AT-US25-3', 'AC-US25-3', 'PRIMARY'),
('AT-US25-4', 'AC-US25-4', 'PRIMARY'),
('AT-US25-5', 'AC-US25-5', 'PRIMARY'),
('AT-US26-1', 'AC-US26-1', 'PRIMARY'),
('AT-US26-2', 'AC-US26-2', 'PRIMARY'),
('AT-US26-3', 'AC-US26-3', 'PRIMARY'),
('AT-US27-1', 'AC-US27-1', 'PRIMARY'),
('AT-US27-2', 'AC-US27-2', 'PRIMARY'),
('AT-US27-3', 'AC-US27-3', 'PRIMARY'),
('AT-US27-4', 'AC-US27-4', 'PRIMARY'),
('AT-US28-1', 'AC-US28-1', 'PRIMARY'),
('AT-US28-2', 'AC-US28-2', 'PRIMARY'),
('AT-US28-3', 'AC-US28-3', 'PRIMARY'),
('AT-US29-1', 'AC-US29-1', 'PRIMARY'),
('AT-US29-2', 'AC-US29-2', 'PRIMARY'),
('AT-US29-3', 'AC-US29-3', 'PRIMARY'),
('AT-US30-1', 'AC-US30-1', 'PRIMARY'),
('AT-US30-2', 'AC-US30-2', 'PRIMARY'),
('AT-US31-1', 'AC-US31-1', 'PRIMARY'),
('AT-US31-2', 'AC-US31-2', 'PRIMARY'),
('AT-US31-3', 'AC-US31-3', 'PRIMARY'),
('AT-US32-1', 'AC-US32-1', 'PRIMARY'),
('AT-US32-2', 'AC-US32-2', 'PRIMARY'),
('AT-US32-3', 'AC-US32-3', 'PRIMARY'),
('AT-TS01-1', 'AC-TS01-1', 'PRIMARY'),
('AT-TS01-2', 'AC-TS01-2', 'PRIMARY'),
('AT-TS01-3', 'AC-TS01-3', 'PRIMARY'),
('AT-TS01-4', 'AC-TS01-4', 'PRIMARY'),
('AT-TS02-1', 'AC-TS02-1', 'PRIMARY'),
('AT-TS02-2', 'AC-TS02-2', 'PRIMARY'),
('AT-TS02-3', 'AC-TS02-3', 'PRIMARY'),
('AT-TS02-4', 'AC-TS02-4', 'PRIMARY'),
('AT-TS03-1', 'AC-TS03-1', 'PRIMARY'),
('AT-TS03-2', 'AC-TS03-2', 'PRIMARY'),
('AT-TS03-3', 'AC-TS03-3', 'PRIMARY'),
('AT-TS04-1', 'AC-TS04-1', 'PRIMARY'),
('AT-TS04-2', 'AC-TS04-2', 'PRIMARY'),
('AT-TS04-3', 'AC-TS04-3', 'PRIMARY'),
('AT-TS05-1', 'AC-TS05-1', 'PRIMARY'),
('AT-TS05-2', 'AC-TS05-2', 'PRIMARY'),
('AT-TS05-3', 'AC-TS05-3', 'PRIMARY'),
('AT-TS06-1', 'AC-TS06-1', 'PRIMARY'),
('AT-TS06-2', 'AC-TS06-2', 'PRIMARY'),
('AT-TS06-3', 'AC-TS06-3', 'PRIMARY'),
('AT-TS07-1', 'AC-TS07-1', 'PRIMARY'),
('AT-TS07-2', 'AC-TS07-2', 'PRIMARY'),
('AT-TS07-3', 'AC-TS07-3', 'PRIMARY'),
('TC01', 'AC-US04-1', 'RELATED'),
('TC02', 'AC-US04-2', 'RELATED'),
('TC03', 'AC-US04-3', 'RELATED'),
('TC04', 'AC-US03-3', 'RELATED'),
('TC05', 'AC-US03-2', 'RELATED'),
('TC05', 'AC-US03-4', 'RELATED'),
('TC06', 'AC-US06-1', 'RELATED'),
('TC07', 'AC-US05-1', 'RELATED'),
('TC08', 'AC-US09-1', 'RELATED'),
('TC09', 'AC-US06-2', 'RELATED'),
('TC10', 'AC-US16-1', 'RELATED'),
('TC11', 'AC-US13-1', 'RELATED'),
('TC12', 'AC-US16-2', 'RELATED'),
('TC13', 'AC-US18-1', 'RELATED'),
('TC13', 'AC-US19-1', 'RELATED'),
('TC13', 'AC-US19-2', 'RELATED'),
('TC14', 'AC-US18-2', 'RELATED'),
('TC15', 'AC-US22-2', 'RELATED'),
('TC16', 'AC-US20-1', 'RELATED'),
('TC16', 'AC-US20-2', 'RELATED'),
('TC17', 'AC-US21-1', 'RELATED'),
('TC17', 'AC-US21-3', 'RELATED'),
('TC18', 'AC-US23-4', 'RELATED'),
('TC19', 'AC-US27-3', 'RELATED'),
('TC19', 'AC-US22-4', 'RELATED'),
('TC20', 'AC-US27-1', 'RELATED'),
('TC21', 'AC-US27-2', 'RELATED'),
('TC22', 'AC-TS01-4', 'RELATED'),
('TC23', 'AC-TS03-1', 'RELATED'),
('TC23', 'AC-TS04-1', 'RELATED'),
('TC24', 'AC-US01-1', 'RELATED'),
('TC24', 'AC-US01-2', 'RELATED'),
('TC25', 'AC-US18-2', 'RELATED')
ON DUPLICATE KEY UPDATE case_id = qa_case_criterion.case_id;


INSERT INTO qa_nfr_criterion (nfr_id, criterion_id) VALUES
('NFR-001', 'AC-US01-3'),
('NFR-001', 'AC-US03-2'),
('NFR-001', 'AC-US03-4'),
('NFR-001', 'AC-US10-4'),
('NFR-001', 'AC-US21-2'),
('NFR-002', 'AC-TS01-1'),
('NFR-002', 'AC-TS01-2'),
('NFR-002', 'AC-TS01-3'),
('NFR-002', 'AC-TS01-4'),
('NFR-003', 'AC-US18-4'),
('NFR-003', 'AC-US23-3'),
('NFR-003', 'AC-TS06-1'),
('NFR-003', 'AC-TS06-2'),
('NFR-003', 'AC-TS06-3'),
('NFR-004', 'AC-US05-2'),
('NFR-004', 'AC-US05-3'),
('NFR-004', 'AC-US08-4'),
('NFR-004', 'AC-US21-1'),
('NFR-004', 'AC-TS02-1'),
('NFR-004', 'AC-TS02-3'),
('NFR-004', 'AC-TS02-4'),
('NFR-005', 'AC-US25-3'),
('NFR-005', 'AC-TS04-1'),
('NFR-005', 'AC-TS04-2'),
('NFR-006', 'AC-US06-1'),
('NFR-006', 'AC-US06-2'),
('NFR-006', 'AC-US06-3'),
('NFR-006', 'AC-US07-2'),
('NFR-006', 'AC-US16-2'),
('NFR-007', 'AC-TS03-1'),
('NFR-007', 'AC-TS03-2'),
('NFR-007', 'AC-TS03-3'),
('NFR-008', 'AC-TS07-1'),
('NFR-008', 'AC-TS07-2'),
('NFR-008', 'AC-TS07-3'),
('NFR-009', 'AC-US01-1'),
('NFR-009', 'AC-TS04-2'),
('NFR-009', 'AC-TS07-1')
ON DUPLICATE KEY UPDATE nfr_id = qa_nfr_criterion.nfr_id;


INSERT INTO qa_run (external_ref, case_id, result, environment, executed_at, actual_result, evidence_ref) VALUES
('LEGACY-TC07', 'TC07', 'PASS', 'Java · bản kiểm thử trước', NULL, 'Kết quả Đạt được ghi trong workbook kiểm thử gốc.', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 11'),
('LEGACY-TC10', 'TC10', 'PASS', 'Java · bản kiểm thử trước', NULL, 'Kết quả Đạt được ghi trong workbook kiểm thử gốc.', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 14'),
('LEGACY-TC11', 'TC11', 'PASS', 'Java · bản kiểm thử trước', NULL, 'Kết quả Đạt được ghi trong workbook kiểm thử gốc.', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 15'),
('LEGACY-TC14', 'TC14', 'PASS', 'Java · bản kiểm thử trước', NULL, 'Kết quả Đạt được ghi trong workbook kiểm thử gốc.', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 18'),
('LEGACY-TC15', 'TC15', 'PASS', 'Java · bản kiểm thử trước', NULL, 'Kết quả Đạt được ghi trong workbook kiểm thử gốc.', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 19'),
('LEGACY-TC24', 'TC24', 'PASS', 'Java · bản kiểm thử trước', NULL, 'Kết quả Đạt được ghi trong workbook kiểm thử gốc.', 'Test_cases_BlueMoon.xlsx · Ca kiểm thử · dòng 28')
ON DUPLICATE KEY UPDATE external_ref = qa_run.external_ref;


COMMIT;


SELECT
    (SELECT COUNT(*) FROM qa_story WHERE story_kind = 'USER') AS user_stories,
    (SELECT COUNT(*) FROM qa_story WHERE story_kind = 'TECHNICAL') AS technical_stories,
    (SELECT COUNT(*) FROM qa_nfr) AS nonfunctional_requirements,
    (SELECT COUNT(*) FROM qa_criterion) AS acceptance_criteria,
    (SELECT COUNT(*) FROM qa_case WHERE case_kind = 'ACCEPTANCE') AS acceptance_cases,
    (SELECT COUNT(*) FROM qa_case WHERE case_kind = 'REGRESSION') AS regression_cases,
    (SELECT COUNT(*) FROM qa_run) AS recorded_runs;
