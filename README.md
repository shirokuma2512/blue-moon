# Cài đặt BlueMoon từ đầu trên Windows

Cần **JDK 17 trở lên**, **Maven 3.9 trở lên** và **MySQL Server** đang chạy ở `localhost:3306`. Hướng dẫn dưới đây dùng MySQL Workbench để nạp SQL.

## 1. Tải mã nguồn

Chọn **Code → Download ZIP** trên GitHub, giải nén rồi mở PowerShell trong thư mục chứa `pom.xml`. Nếu dùng Git, chạy hai lệnh sau.

```powershell
git clone https://github.com/shirokuma2512/blue-moon.git
cd blue-moon
```

## 2. Tạo database và nạp dữ liệu mẫu

Trong **MySQL Workbench**, kết nối bằng MySQL `root`. Chọn **File → Open SQL Script**, mở [db/bluemoon.sql](db/bluemoon.sql) và dùng nút tia sét đầu tiên để chạy toàn bộ tệp. Tệp này tạo đầy đủ database `bluemoon` trong một lần.

Nếu muốn chạy thử với 120 hộ và 480 nhân khẩu mẫu, chạy tiếp [db/demo_full.sql](db/demo_full.sql). Chỉ nạp dữ liệu mẫu vào môi trường demo.

## 3. Tạo tài khoản kết nối MySQL

Mở tab SQL mới bằng `root`. Thay `<mat-khau-MySQL>` bằng mật khẩu bạn đặt cho `bluemoon_app` rồi chạy cả khối.

```sql
CREATE USER IF NOT EXISTS 'bluemoon_app'@'localhost' IDENTIFIED BY '<mat-khau-MySQL>';
GRANT SELECT ON bluemoon.* TO 'bluemoon_app'@'localhost';
GRANT UPDATE (owner, phone, active) ON bluemoon.household TO 'bluemoon_app'@'localhost';
GRANT INSERT, UPDATE ON bluemoon.app_user TO 'bluemoon_app'@'localhost';
GRANT INSERT, UPDATE, DELETE ON bluemoon.account_custom_role TO 'bluemoon_app'@'localhost';
GRANT INSERT ON bluemoon.access_role TO 'bluemoon_app'@'localhost';
GRANT INSERT ON bluemoon.access_grant TO 'bluemoon_app'@'localhost';
GRANT INSERT ON bluemoon.account_retirement TO 'bluemoon_app'@'localhost';
GRANT INSERT ON bluemoon.audit_log TO 'bluemoon_app'@'localhost';
GRANT INSERT, UPDATE ON bluemoon.resident TO 'bluemoon_app'@'localhost';
GRANT INSERT ON bluemoon.resident_event TO 'bluemoon_app'@'localhost';
GRANT INSERT, UPDATE, DELETE ON bluemoon.fee TO 'bluemoon_app'@'localhost';
GRANT INSERT, UPDATE, DELETE ON bluemoon.assessment TO 'bluemoon_app'@'localhost';
GRANT INSERT, UPDATE ON bluemoon.receipt TO 'bluemoon_app'@'localhost';
```

## 4. Tạo Admin và mở ứng dụng

Trong PowerShell tại thư mục chứa `pom.xml`, chạy lệnh build.

```powershell
mvn clean package dependency:copy-dependencies
```

Khi Maven báo `BUILD SUCCESS`, chạy lệnh tạo Admin.

```powershell
.\Run-BlueMoon.ps1 -InitAdmin
```

Nhập **mật khẩu MySQL của `bluemoon_app`** ở lời nhắc đầu tiên. Sau đó tạo **tài khoản Admin BlueMoon** và đặt mật khẩu từ 8 ký tự. PowerShell ẩn ký tự khi nhập mật khẩu. Chỉ dùng `-InitAdmin` khi database chưa có Admin.

Sau khi thấy `Đã tạo tài khoản Admin.`, mở phần mềm bằng lệnh sau. Dùng lệnh này cho những lần chạy tiếp theo.

```powershell
.\Run-BlueMoon.ps1
```

Nhập mật khẩu MySQL ở PowerShell. Trong cửa sổ BlueMoon, đăng nhập bằng Admin đã tạo. Nếu đã nạp dữ liệu mẫu, vào **Hộ gia đình** và tìm `DEMO-A0101`.

## Hai lỗi thường gặp

- **PowerShell báo `running scripts is disabled`**. Chạy `Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned -Force` trong cửa sổ hiện tại rồi thử lại. Nếu tệp từ ZIP vẫn bị báo `not digitally signed`, xác nhận nguồn gói rồi chạy `Unblock-File -LiteralPath .\Run-BlueMoon.ps1`.
- **MySQL báo lỗi `1045`**. Nhập mật khẩu MySQL của `bluemoon_app` tại PowerShell. Mật khẩu Admin BlueMoon được nhập ở cửa sổ ứng dụng.
