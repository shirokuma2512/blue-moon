# BlueMoon · Phần mềm quản lý thu phí chung cư

Dự án môn Nhập môn Công nghệ phần mềm, nhóm 29. Ứng dụng chạy trên Java Swing, lưu dữ liệu trên MySQL.

## Bắt đầu từ repository

Sau khi clone hoặc giải nén gói mã nguồn, mở PowerShell trong thư mục chứa `pom.xml`.
Dùng [Huong_dan_cai_dat_BlueMoon.pdf](docs/Huong_dan_cai_dat_BlueMoon.pdf) để chọn quy trình
cài mới hoặc nâng cấp MySQL. Bước giải nén gói nộp của nhóm trong PDF chỉ áp dụng
khi lấy mã từ gói nộp.

- `src/` chứa mã Java Swing và kịch bản kiểm thử.
- `db/` chứa schema, migration và dữ liệu mô phỏng.
- [BlueMoon_QA.sql](qa/BlueMoon_QA.sql) tạo schema `bluemoon_qa` để tra cứu ca kiểm thử.

## Nâng cấp database đang sử dụng

Đóng các phiên BlueMoon cũ, sao lưu schema và chạy `upgrade_v2.sql` trên đúng schema. Script bổ sung bảng vai trò, thông tin xóa tài khoản và ràng buộc cho căn hộ, khoản thu. Chạy lại script trong thời gian bảo trì nếu cần. Lệnh dưới dùng MySQL 26.10 và schema mặc định.

```powershell
$mysql = 'C:\Program Files\MySQL\MySQL Server 26.10\bin\mysql.exe'
& $mysql --commands --skip-reconnect --default-character-set=utf8mb4 -u root -p -D bluemoon -e "source db/upgrade_v2.sql"
```

Nếu `bluemoon_app` đã có `SELECT, INSERT, UPDATE` trên schema, cấp thêm quyền đúng ba bảng dưới. Dùng tài khoản DBA trong MySQL và thay tên schema hoặc tài khoản nếu cấu hình khác.

```sql
GRANT DELETE ON bluemoon.fee TO 'bluemoon_app'@'localhost';
GRANT DELETE ON bluemoon.assessment TO 'bluemoon_app'@'localhost';
GRANT DELETE ON bluemoon.account_custom_role TO 'bluemoon_app'@'localhost';
```

Sau khi biên dịch lại bằng `mvn package dependency:copy-dependencies`, chạy `.\Run-BlueMoon.ps1` rồi đăng nhập với tài khoản BlueMoon hiện có. Không chạy lại bước tạo Admin nếu schema đã có Admin.

## Cài đặt và chạy

1. Cài JDK 17 trở lên, Maven 3.9 và MySQL Server. Kiểm tra bằng `java -version`, `mvn -v` và `mysql --version`.
2. Mở terminal từ thư mục chứa `pom.xml`. Import dưới đây bằng tài khoản có quyền tạo cơ sở dữ liệu. Có thể mở và chạy các script qua MySQL Workbench.

   ```powershell
   mysql --commands -u root -p --default-character-set=utf8mb4 -e "source db/bluemoon.sql"
   mysql --commands -u root -p --default-character-set=utf8mb4 -D bluemoon -e "source db/upgrade_v2.sql"
   mysql --commands -u root -p --default-character-set=utf8mb4 -e "source db/demo.sql"
   ```

   `demo.sql` tạo ba hộ giả lập. Với một chung cư thật, DBA nạp danh mục căn hộ đã xác nhận khi thiết lập schema.

3. Trong MySQL, tạo một tài khoản JDBC riêng cho ứng dụng. Thay chuỗi mật khẩu ví dụ bằng mật khẩu riêng. Cấp quyền trên đúng cơ sở dữ liệu cho ứng dụng.

   ```sql
   CREATE USER 'bluemoon_app'@'localhost' IDENTIFIED BY '<mat-khau-MySQL>';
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

4. Thiết lập cấu hình kết nối trong phiên PowerShell. Mật khẩu ở đây là mật khẩu JDBC. Tài khoản Admin đăng nhập ứng dụng được tạo ở bước kế tiếp.

   ```powershell
   mvn package dependency:copy-dependencies
   .\Run-BlueMoon.ps1 -InitAdmin
   .\Run-BlueMoon.ps1
   ```

   Khi được hỏi, đặt tài khoản Admin và mật khẩu ứng dụng. Mật khẩu MySQL của tài khoản JDBC được nhập riêng. Lệnh khởi tạo chỉ thành công khi schema chưa có Admin.

## Chạy các database tách biệt

Mỗi phiên ứng dụng dùng một schema cùng tài khoản MySQL được cấp quyền riêng. Ví dụ chạy demo độc lập bằng `.\Run-BlueMoon.ps1 -Database bluemoon_demo -DbUser bluemoon_demo_app`. Tạo `bluemoon_demo` với cấu trúc tương tự bằng cách đổi tên trong hai dòng `CREATE DATABASE` và `USE` của bản sao `db/bluemoon.sql`. Khi dùng tệp dữ liệu mẫu, đổi dòng `USE bluemoon;` trong bản sao `demo.sql` hoặc `demo_full.sql` cho đúng schema, rồi chạy `upgrade_v2.sql` trên schema đó.

Có thể truyền trực tiếp `BLUEMOON_DB_URL`, `BLUEMOON_DB_USER` và `BLUEMOON_DB_PASSWORD` cho tiến trình Java. Khi dùng MySQL trên máy khác, cấu hình xác thực chứng chỉ và hostname bằng `sslMode=VERIFY_IDENTITY`. `bluemoon_qa` là schema quản lý ca kiểm thử theo backlog gốc. Dùng `ScenarioTest` để kiểm chứng các quy tắc mới trong bản cập nhật này.

## Chức năng theo mô đun

| Mô đun | Thao tác và ghi chú | Điểm vào mã nguồn |
| --- | --- | --- |
| Căn hộ | Sửa liên hệ, ngừng và tiếp tục hoạt động. Diện tích và mã phòng cố định. Hộ ngừng vẫn giữ công nợ, biên lai và lịch sử; khoản mới áp dụng cho hộ đang hoạt động. | `App.homes`, `Store.saveHome`, `Store.setHomeActive`, trigger trong `upgrade_v2.sql` |
| Cư trú | Lọc theo căn và khoảng ngày của tạm trú/tạm vắng, xem trước rồi xuất XLSX. CCCD chỉ xuất khi chọn, được ghi dưới dạng chữ để giữ số 0 đầu. | `App.residentReport`, `Store.residentReport`, `Exports.workbook` |
| Tài khoản và vai trò | Admin tạo vai trò bằng cách chọn quyền rồi gán vào tài khoản. Quyền quản trị tài khoản dành cho Admin. Xóa loại bỏ khả năng đăng nhập và giữ khóa tham chiếu trong nhật ký, biên lai. Mật khẩu được băm PBKDF2-HMAC-SHA256, 600.000 vòng với salt riêng. | `App.accounts`, `Store.createRole`, `Store.deleteAccount`, `Rules.passwordHash` |
| Khoản thu | Tạo, sửa tên/hạn/đơn giá hoặc xóa khoản chưa có biên lai. Khi sửa đơn giá, tính lại từ diện tích đã chốt. Một biên lai từng phát hành, kể cả đã hủy, khóa sửa và xóa. | `App.fees`, `Store.createFees`, `Store.editFee`, `Store.deleteFee` |
| Thu phí | Nhập theo lưới, dán từ Excel hoặc đọc CSV. Kiểm tra số dư trong giao dịch. PDF khổ A5 xuất trực tiếp, có kỳ thu và trạng thái biên lai. | `App.batch`, `Store.batch`, `Exports.receipt` |
| Thống kê | Đối chiếu thực thu, đóng góp tự nguyện và công nợ theo kỳ. | `App.statistics`, `Store.statistics` |
| Nhật ký | Lọc theo từ ngày, đến ngày và thao tác, xuất kết quả đang xem. | `App.audit`, `Store.logs` |

**Nhập danh mục khoản thu** dùng cột `ten,loai,ky,han,dongia`. Loại là `SERVICE`, `MANAGEMENT` hoặc `VOLUNTARY`. Kỳ theo `yyyy-MM`, hạn theo `dd/MM/yyyy`. Các dòng nhập áp dụng cho tất cả hộ đang hoạt động. Ví dụ:

```csv
ten,loai,ky,han,dongia
Phí dịch vụ,SERVICE,2026-12,31/12/2026,5000
Quỹ khuyến học,VOLUNTARY,2026-12,31/12/2026,
```

**Nhập thu hàng loạt** chọn khoản thu trước rồi dùng hai cột `phong,sotien`. Lô có lỗi sẽ được hoàn tác toàn bộ. Đối chiếu xem trước rồi bấm lưu một lần cho mỗi lô.

## Nạp bộ dữ liệu mô phỏng mở rộng

`db/demo_full.sql` bổ sung 120 hộ và 480 nhân khẩu tại ba tòa giả lập, cùng biến động cư trú, phí dịch vụ, phí quản lý, quỹ tự nguyện, công nợ, biên lai và nhật ký trong 12 kỳ thu. Dữ liệu có các trường hợp đóng đủ, đóng một phần, đóng nhiều đợt, chưa đóng và hủy biên lai. Số điện thoại, CCCD, tên và các giao dịch đều là dữ liệu mô phỏng.

Chạy sau khi đã tạo bảng bằng `db/bluemoon.sql`. Từ thư mục chứa `pom.xml`, dùng tài khoản DBA để nạp danh mục cố định. Với MySQL Server 26.10 trên Windows, lệnh dưới đây bật xử lý lệnh `source` của trình khách.

```powershell
$mysql = 'C:\Program Files\MySQL\MySQL Server 26.10\bin\mysql.exe'
& $mysql --commands --skip-reconnect --default-character-set=utf8mb4 -u root -p -e "source db/demo_full.sql"
```

Nếu dùng MySQL Workbench, mở `db/demo_full.sql` và chạy toàn bộ tệp trong cùng một phiên. Khi import thành công, dòng cuối hiển thị `OK`, kỳ thu mẫu gần nhất và số lượng bản ghi. Tìm `DEMO-` trên màn hình **Hộ gia đình** hoặc nhập `DEMO-A0101` ở màn hình **Thu phí**. Chọn kỳ được hiển thị ở cột `latest_demo_period` khi xem thống kê.

Script có thể chạy lại mà không nhân đôi dữ liệu. Các kỳ đã có phí bắt buộc cùng loại sẽ giữ khoản phí hiện hữu. Tài khoản `demo.*` phục vụ minh họa trạng thái tài khoản và lịch sử giao dịch. Dùng Admin hoặc Thủ quỹ bạn đã tạo để đăng nhập.

## Kịch bản trình bày với ba hộ mẫu

Kịch bản dưới đây áp dụng cho cơ sở dữ liệu chỉ nạp `db/demo.sql`. Khi dùng bộ dữ liệu mở rộng, mở các khoản `DEMO ·` đã tạo sẵn và đối chiếu theo kỳ thu thay cho tổng minh họa 525.000 đ của kịch bản ba hộ.

1. Chọn **Đăng ký tài khoản**, điền thông tin thủ quỹ và thử đăng nhập trước khi duyệt. Đăng nhập Admin, mở **Tài khoản → Duyệt / đổi quyền**, chọn Thủ quỹ và Hoạt động. Đăng xuất rồi đăng nhập thủ quỹ.
2. Vào **Khoản thu**, chọn kỳ hiện tại và tạo phí dịch vụ 5.000 đ/m², phí quản lý 7.000 đ/m², cùng một đợt **Quỹ khuyến học**. Hộ A101 có 80 m² nên phát sinh 400.000 đ phí dịch vụ và 560.000 đ phí quản lý. Hai khoản bắt buộc tách riêng.
3. Vào **Thu phí**, nhập phòng A101 và tra cứu. Ghi 150.000 đ cho phí dịch vụ, rồi thu 250.000 đ còn lại. Mở **Biên lai → Xuất PDF**. Mở **Nhập thu hàng loạt** cho đợt Quỹ khuyến học và ghi lần lượt 50.000 đ, 75.000 đ tại A101 và A102. Số liệu này là dữ liệu minh họa.
4. Đăng nhập Admin, mở **Thống kê** và chọn **Xem**. Nếu mới nhập đúng các khoản trên trong tháng hiện tại, thực thu là 525.000 đ, đóng góp quỹ là 125.000 đ và tỷ lệ tham gia quỹ là 2/3, tức 66,7%. Báo cáo công nợ chỉ hiển thị khoản bắt buộc còn dư đã qua hạn. Nút **Xuất CSV** xuất bảng đang xem.
5. Mở **Hộ gia đình → Tìm** để tải danh sách hoặc lọc theo phòng, chủ hộ và SĐT. Admin có thể quản lý nhân khẩu, ghi biến động, xuất danh sách tạm trú/vắng và xem nhật ký. Hộ ngừng hoạt động không phát sinh khoản mới. Biên lai và số tiền đã phát sinh được bảo toàn.

## Sao lưu

Tạo login path bằng `mysql_config_editor set --login-path=bluemoon_backup --host=localhost --user=<user-sao-luu> --password`. Dùng tài khoản sao lưu có quyền đọc phù hợp. Chạy thử `powershell -NoProfile -File backup.ps1 -Destination D:\BlueMoonBackups`, rồi đặt tác vụ hằng ngày qua Task Scheduler dưới cùng tài khoản Windows đã tạo login path. Khôi phục thử tệp SQL trên một máy chủ hoặc instance MySQL riêng vì tệp dump chứa chỉ thị dùng cơ sở dữ liệu bluemoon.

## Kiểm thử

```powershell
mvn test-compile
java -cp "target/classes;target/test-classes;target/dependency/*" bluemoon.ScenarioTest
```

Để chạy kiểm thử JDBC, tạo schema sạch `bluemoon_test` bằng bản sao `db/bluemoon.sql`, áp dụng `db/upgrade_v2.sql`, cấp quyền ứng dụng và chèn trước hai căn đang hoạt động `QA-A01` (80 m²) và `QA-B01` (68,5 m²). Thiết lập URL tới `bluemoon_test` và thêm `--mysql` vào lệnh `ScenarioTest`.

## Quy ước bản demo

Mỗi kỳ có tối đa một phí dịch vụ và một phí quản lý. Hộ và diện tích được chốt khi tạo khoản thu. Quỹ có thể áp dụng cho toàn bộ hộ đang hoạt động hoặc một hộ được chọn. Khoản bắt buộc nhận nhiều lần đến khi hết số dư. Khoản tự nguyện không sinh công nợ. Báo cáo theo kỳ theo dõi khoản đã lập trong kỳ, còn tổng thực thu lọc theo ngày trên biên lai hợp lệ. CSV dùng UTF-8 có dấu BOM để mở thuận tiện trong Excel. Mẫu xuất cư trú là mẫu nội bộ. Các khoản v2.0 gồm phí xe và thu hộ điện, nước, internet.

