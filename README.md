# Nuddle+

Mạng xã hội theo phong cách giao diện **Google+ 2011** (nhánh `2011`): thanh đen trên cùng, logo nhiều màu, bố cục 3 cột (sidebar, Stream, Circles / Hangouts), bài viết có **+1 · Comment · Share**, Circles, và mục **SolBank**.

**Bản chạy công khai:** https://nuddle-fykfju.freebuff.site

## Nhánh trong kho

| Nhánh | Nội dung |
| --- | --- |
| `main` | Bản giao diện cũ — giữ nguyên, không thay đổi |
| `2011` | Bản giao diện mới kiểu Google+ 2011 + SolBank |

## Các tệp

| Tệp | Nội dung |
| --- | --- |
| `index.html` | Khung trang: thanh đen trên cùng, header logo Nuddle+, sidebar, Stream, cột phải Circles / Hangouts, mục SolBank, khung đăng nhập, khung camera |
| `styles.css` | Giao diện theo phong cách Google+ 2011 (3 cột, thanh đỏ/đen, thẻ bài viết) + giao diện SolBank + giao diện điện thoại |
| `app.js` | Logic: đăng nhập, đăng bài, ảnh, +1, bình luận, Circles, SolBank, tìm kiếm |
| `config.js` | Địa chỉ và `anon key` công khai của Supabase |
| `avatar-placeholder.svg` | Ảnh đại diện mặc định khi tạo tài khoản |
| `supabase-schema.sql` | Toàn bộ bảng, quyền và bảo mật của Nuddle+ trên Supabase (gồm 6 bảng `nuddle_solbank_*`) |
| `solbank-bridge.mjs` | Script Node đọc dữ liệu SolBank qua JSON-RPC rồi ghi vào DB Nuddle+ |
| `solbank-manifest.json` | Danh sách ví, tài khoản, giao dịch SolBank đã đồng bộ (chỉ dữ liệu công khai, không có khóa ví) |

## Chạy thử trên máy

```bash
python3 -m http.server 8080
```

Rồi mở `http://localhost:8080`. Mở bằng `https` hoặc `localhost` để camera hoạt động.

## Supabase

Project **ThongFamliy's Project** (`cuivzzfegzezmctjkdfi`). Mọi bảng đều có tiền tố `nuddle_` để không đụng bảng `profiles`, `user_roles` và "Family Database" dùng chung project.

| Bảng | Nội dung |
| --- | --- |
| `nuddle_profiles` | hồ sơ: tên hiển thị, màu avatar, ảnh đại diện |
| `nuddle_posts` | bài viết: nội dung, cộng đồng, tác giả, thời gian, ảnh |
| `nuddle_likes` | lượt +1 (mỗi người một lượt cho mỗi bài) |
| `nuddle_comments` | bình luận |
| `nuddle_circles` | Circles do từng người tự tạo (chỉ chủ tài khoản thấy) |
| `nuddle_circle_members` | ai thuộc vòng tròn nào |
| `nuddle_solbank_wallets` | ví SolBank, nối với hồ sơ Nuddle+ qua `user_id` |
| `nuddle_solbank_pools` | quỹ thanh khoản |
| `nuddle_solbank_accounts` | tài khoản gửi / vay / thế chấp |
| `nuddle_solbank_tx` | giao dịch đã ghi trên chuỗi |
| `nuddle_solbank_nodes` | máy xác thực (validator) |
| `nuddle_solbank_network` | trạng thái mạng |

Ảnh nằm trong kho `nuddle-media` (Storage): ai cũng xem được, chỉ người đã đăng nhập mới tải lên được, ảnh thu nhỏ tối đa 1600px, giới hạn 5 MB/tệp.

## Bảo mật

- Row Level Security bật trên toàn bộ bảng. Ai cũng đọc được bảng tin; chỉ ghi/xoá dữ liệu mang tên mình. Circles là dữ liệu riêng tư.
- 6 bảng `nuddle_solbank_*`: trang web chỉ **đọc** bằng `anon key`; ghi chỉ thực hiện bằng `service_role key` trong script đồng bộ. Đã thử ghi bằng `anon key` từ ngoài: bị chặn (HTTP 401).
- `service_role key` và khóa ví SolBank **không** nằm trong kho này. Chúng chỉ nằm trong biến môi trường khi chạy script và trong thư mục `solbank-run/` trên máy chạy.

## SolBank

Đã tích hợp repo https://github.com/ThongFamliy/solbank (blockchain kiểu Solana, có ngân hàng phi tập trung) vào DB Nuddle+:

- Mỗi hồ sơ Nuddle+ hiện có một ví SolBank riêng trên chuỗi, nối với `nuddle_profiles` qua `user_id`.
- Quỹ “vnd”: lãi vay 1% mỗi 10 slot, tỷ lệ thế chấp 150%, thưởng thanh lý 5%.
- 27 giao dịch thật đã chạy trên chuỗi: nhận SOL thử nghiệm, chuyển tiền, tạo quỹ, mở tài khoản, gửi tiền, nộp thế chấp, vay (có 1 lệnh vượt hạn mức bị từ chối), thanh lý, rút tiền.
- Giao diện Nuddle+ có mục **SolBank** để xem trạng thái mạng, quỹ, ví và tài khoản, lịch sử giao dịch, máy xác thực.

### Đồng bộ lại dữ liệu SolBank

```bash
SOLBANK_RPC=http://127.0.0.1:8899 \
SUPABASE_URL=https://cuivzzfegzezmctjkdfi.supabase.co \
SUPABASE_SERVICE_ROLE_KEY=<service_role key của project> \
node solbank-bridge.mjs
```

### Lưu ý

- SolBank là bản MVP **chưa được kiểm toán, không dùng cho tiền thật**. SOL trong các bảng này là tiền thử nghiệm của chuỗi SolBank.
- Mạng SolBank chạy cục bộ nên trang hiển thị **ảnh chụp dữ liệu lần đồng bộ gần nhất** (có ghi thời gian đồng bộ), không tự cập nhật liên tục.
- Hồ sơ Nuddle+ đăng ký mới sau này chưa tự động có ví SolBank; cần tạo ví bằng `solbank-cli`, thêm vào `solbank-manifest.json` rồi chạy lại script đồng bộ.

## Tạo tài khoản

Mở trang Nuddle+, nhập email + mật khẩu → **Tạo tài khoản**. Project đã tắt xác nhận email nên vào thẳng. Cấu hình email (SMTP) cũ trong project còn sai nên chức năng “quên mật khẩu” chưa gửi được thư.
