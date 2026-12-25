USE bluemoon;

-- Dữ liệu giả lập dùng để chạy kịch bản minh họa.
INSERT INTO household(room, area, owner, phone) VALUES
('A101', 80.00, 'Nguyễn An', '0900000001'),
('A102', 65.50, 'Trần Bình', '0900000002'),
('B201', 92.00, 'Lê Chi', '0900000003')
ON DUPLICATE KEY UPDATE id = household.id;

INSERT INTO resident(household_id, full_name, birth, citizen_id, relation)
SELECT id, owner, '1985-06-15', '000000000101', 'Chủ hộ'
FROM household WHERE room='A101'
AND NOT EXISTS (SELECT 1 FROM resident WHERE citizen_id='000000000101');
