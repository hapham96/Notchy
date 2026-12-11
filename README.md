# Notchy

App macOS nhỏ biến notch thành bảng điều khiển, chạy hoàn toàn trên máy.

- **Nhạc**: bài đang phát của Spotify / Apple Music, ảnh bìa, tua, play/pause/next.
- **Claude**: token và chi phí ước tính (phiên 5 giờ, hôm nay, 7 ngày, dự án) đọc từ `~/.claude/projects`, không gọi mạng.
- **Jira**: sprint đang chạy của board (mặc định `rs2-dev`) — tên sprint, deadline, số task todo, task giao cho bạn, task bạn đang làm kèm hạn. Ai @mention bạn trong comment (3 ngày gần nhất) thì notch tự mở tab Jira kèm âm báo, notch thu gọn hiện @ xanh tới khi bạn xem. Kiểm tra mỗi 2 phút. Bấm "Kết nối Jira" rồi nhập site (`congty.atlassian.net`), e-mail và API token (id.atlassian.com › Security › API tokens); token lưu trong Keychain, chỉ gửi tới site Jira đó.
- **Hệ thống**: CPU, RAM, pin, ổ đĩa, mạng, nhiệt. Chỉ đo khi tab đang mở.
- **Duyệt quyền Claude Code**: khi Claude xin chạy lệnh/sửa file, notch tự mở thẻ.
  ⌃⌥Y cho phép · ⌃⌥N từ chối · ⌃⌥A luôn cho phép (theo quy tắc Claude gợi ý).
  Tắt Notchy thì hook trả về ngay và terminal hỏi như bình thường.

## Dùng

```bash
scripts/build.sh      # build ra build/Notchy.app
scripts/install.sh    # chép vào ~/Applications, thêm hook PermissionRequest vào ~/.claude/settings.json (có sao lưu)
scripts/uninstall.sh  # gỡ hook và app
```

**Hạn mức theo tài khoản**: % đã dùng của phiên 5 giờ và tuần cho từng tài khoản Claude đã đăng nhập Claude Code (lấy từ Anthropic bằng thông tin đăng nhập Claude Code trong Keychain), cùng Codex (đọc `~/.codex/sessions`). Khi token trong Keychain hết hạn — Claude Code CLI chỉ tự làm mới khi bạn chạy `claude` — Notchy làm mới giống hệt cách CLI làm và ghi token mới lại vào đúng mục Keychain đó; nếu CLI vừa làm mới trước thì giữ bản của CLI. Token chỉ gửi tới Anthropic, không ghi log.

**Cảnh báo credits**: với tài khoản bật "dùng thêm" (usage credits), khi phiên 5 giờ hoặc tuần đạt 90% notch hiện ⚠ cam; khi chạm 100% hoặc credits tăng, hiện $ đỏ nhấp nháy, thú cưng cầm đồng xu, và notch tự mở tab Claude một lần (kèm âm báo). Tự kiểm tra mỗi 5 phút (2 phút khi đã quá 80%).

**Giao diện**: 5 kiểu — Mặc định, Pixel, Cassette, Cực quang, Giấy. Bấm biểu tượng bảng màu ở góc phải notch để đổi.

**Thú cưng làm việc cùng agent**: khi Antigravity hoặc Claude Code đang chạy, thú cưng ngồi gõ laptop (logo xanh = Antigravity, cam = Claude), góc trên hiện tool đang dùng (terminal, đọc file, sửa file, web, MCP…) hoặc "…" khi đang nghĩ, ⌛ khi Antigravity chờ tác vụ nền. Xong lượt thì nhảy mừng kèm dấu ✓ xanh; lượt dài từ 45 giây trở lên có thêm âm báo. Chỉ đọc transcript trên máy (`~/.gemini/antigravity/brain`, `~/.claude/projects`), không gọi mạng. Xem nhanh trạng thái: `Notchy.app/Contents/MacOS/Notchy agents`.

**Thú cưng**: mỗi giao diện một bạn — Mochi, Bit, Cú, Sứa, Hạc. Ngồi cạnh notch, mắt nhìn theo chuột, nhún theo nhạc, đeo tai nghe khi âm thanh ra AirPods/tai nghe, ngủ khi bạn rời máy, giơ dấu ! khi Claude Code hỏi. Kéo đi đâu cũng được, bấm để vuốt ve, bấm đôi để về chỗ cũ, bật/tắt trong tab Giao diện.

Rê chuột lên notch để mở, rời chuột để thu lại. Nút ⏻ góc phải để thoát.
Lần đầu mở tab Nhạc, macOS sẽ hỏi quyền Automation cho Spotify/Music.

Một số phần của giao diện Pixel/Cassette phỏng theo [Roost](https://github.com/letoan1/notch-app) (MIT) — xem THIRD_PARTY_NOTICES.md.

## Mở lần đầu

Notchy chưa được Apple notarize (build ad-hoc trên máy). Nếu bạn tải bản build sẵn hoặc chép `Notchy.app` từ máy khác, lần đầu mở macOS sẽ chặn:

1. Mở `Notchy.app` một lần (sẽ bị chặn).
2. Vào **System Settings › Privacy & Security**, kéo xuống, bấm **Open Anyway**.
3. Mở lại `Notchy.app` và chọn **Open**.

Tự build bằng `scripts/build.sh` trên chính máy mình thì thường không bị chặn. Mỗi lần build lại, chữ ký ad-hoc đổi nên macOS có thể hỏi lại quyền Automation (Spotify/Music).

## Giấy phép

MIT, xem [LICENSE](LICENSE). Phần phỏng theo Roost giữ giấy phép MIT riêng trong THIRD_PARTY_NOTICES.md.
