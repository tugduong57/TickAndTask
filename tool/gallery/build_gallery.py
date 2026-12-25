"""Builds docs/screenshots/index.html: every screenshot with a caption,
grouped and filterable. Open it in a browser to review screenshots.

    python3 tool/gallery/build_gallery.py
"""
import html
import os

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SHOTS = os.path.join(ROOT, 'docs', 'screenshots')

# file stem -> (caption, new this round, mock-up)
CAPTIONS = {
    'mobile_01_hom_nay': ('Hôm nay: một danh sách việc hôm nay, việc đã xong nằm cuối cùng chỗ', True, False),
    'mobile_03_widget_mo_phong': ('Widget "Hôm nay": chỉ việc hôm nay, như tab Hôm nay', True, True),
    'mobile_04_lich': ('Lịch tháng: chấm theo màu trạng thái (xanh lá Success, đỏ quá hạn/Failed, xám Pass); ngày có Note ngày được khoanh tròn', True, False),
    'mobile_33_note_ngay': ('Note ngày: không phải Task, ngày được khoanh tròn bằng màu tự chọn', True, False),
    'mobile_34_sua_note_ngay': ('Viết Note ngày và chọn màu khoanh; ô nhập đẩy lên khi bàn phím mở', True, False),
    'mobile_35_widget_lich_mo_phong': ('Widget "Lịch" trên màn hình chính: chấm, màu, khoanh tròn; xem nhanh ngày, tick, + thêm Task hoặc Note ngày', True, True),
    'mobile_05_lich_ngay': ('Lịch thu thành dải tuần khi chọn ngày', False, False),
    'mobile_06_chi_tiet': ('Chi tiết Task, chế độ đọc: thanh đáy chỉ còn Success', True, False),
    'mobile_07_chi_tiet_cuon': ('Chi tiết Task, cuộn xuống', False, False),
    'mobile_08_chi_tiet_sua': ('Sửa Task: tay cầm ⋮⋮ để kéo đổi thứ tự Link', True, False),
    'mobile_09_hen_tin_nhan': ('Hẹn tin nhắn theo Deadline', False, False),
    'mobile_10_doi_deadline': ('Đổi Deadline, mở từ menu ⋮ → Dời ngày…', True, False),
    'mobile_11_them_task': ('Thêm Task với Nhập nhanh', False, False),
    'mobile_12_tim_khong_dau': ('Tab Task: tìm kiếm không dấu theo tiêu đề, ghi chú, link và tin nhắn', True, False),
    'mobile_13_project': ('Project và thống kê', False, False),
    'mobile_14_cai_dat_nhac_nho': ('Cài đặt: nhắc nhở', False, False),
    'mobile_15_toi': ('Theme tối', False, False),
    'mobile_16_co_lon': ('Cỡ giao diện Lớn', False, False),
    'mobile_17_chao_mung': ('Lần đầu mở app', False, False),
    'mobile_18_bong_bong_chat': ('Bong bóng chat: tin đã đến bên trái, tin hẹn sắp gửi bên phải, ô soạn tin', True, True),
    'mobile_19_bong_bong_success': ('Bong bóng sau khi bấm Success, sắp tự đóng', True, True),
    'mobile_20_lich_am': ('Lịch âm bật: ngày âm dưới số ngày, mùng 1 và rằm tô màu', True, False),
    'mobile_21_cai_dat_bong_bong': ('Cài đặt: bật/tắt bong bóng, trạng thái Android cho phép', True, False),
    'mobile_22_chia_se_vao_app': ('Chia sẻ từ Chrome vào app: Thêm Task điền sẵn', True, False),
    'mobile_23_chu_he_thong_lon': ('Cỡ chữ hệ thống ×1,3', True, False),
    'mobile_24_dong_bo_nhat_ky': ('Cài đặt khi đã đăng nhập: đã đồng bộ, nhật ký đồng bộ', True, False),
    'mobile_25_nhat_ky_dong_bo': ('Nhật ký đồng bộ: trong app và đồng bộ nền', True, False),
    'mobile_27_bong_bong_soan_task': ('Bong bóng: gõ "In hợp đồng t6 10h" ở chế độ Task mới, ngày giờ tự nhận', True, True),
    'mobile_28_bong_bong_da_hen': ('Bong bóng: đã tạo Task mới và hẹn tin nhắn cho ngày mai 9h', True, True),
    'mobile_29_menu_doi_ngay': ('Chi tiết: Dời ngày nằm trong menu ⋮', True, False),
    'mobile_30_bong_bong_menu_doi': ('Bong bóng: Dời 1 giờ, sang mai, ngày khác nằm trong menu ⋮', True, True),
    'mobile_26_dang_ket_noi': ('Vừa mở app: "Đang kết nối"', True, False),
    'desktop_01_lich_3_cot': ('Lịch 3 cột: ô ngày hiển thị chấm trạng thái và Note ngày', True, False),
    'desktop_02_chi_tiet_tin_nhan': ('Chi tiết có tin nhắn hẹn giờ; kéo đổi thứ tự Link', True, False),
    'desktop_03_ctrl_k': ('Bảng lệnh Ctrl+K', False, False),
    'desktop_04_dan_nhieu_dong': ('Dán nhiều dòng thành nhiều Task', False, False),
    'desktop_05_hen_tin_nhan': ('Hẹn tin nhắn', False, False),
    'desktop_06_chon_nhieu': ('Ctrl+click chọn nhiều Task', False, False),
    'desktop_07_doi_ten_f2': ('F2 đổi tên tại chỗ', False, False),
    'desktop_08_doi_deadline': ('Đổi Deadline, mở bằng chuột phải → Dời ngày…', True, False),
    'desktop_09_tab_task': ('Tab Task', False, False),
    'desktop_10_project_thong_ke': ('Project và thống kê tuần', False, False),
    'desktop_11_cai_dat': ('Cài đặt', False, False),
    'desktop_12_cai_dat_du_lieu': ('Cài đặt: dữ liệu và sao lưu', False, False),
    'desktop_13_toi': ('Theme tối', False, False),
    'desktop_14_2_cot': ('Cửa sổ vừa: 2 cột', False, False),
    'desktop_15_phim_tat': ('Phím tắt', False, False),
    'desktop_16_chao_mung': ('Lần đầu mở app', False, False),
    'desktop_17_lich_am': ('Lịch âm ở góc ô ngày', True, False),
    'desktop_18_hom_nay': ('Tab Hôm nay trên Desktop: danh sách việc hôm nay và chi tiết Task', True, False),
    'desktop_19_tab_task_group': ('Tab Task hiển thị nhãn Group theo màu của từng Project', True, False),
    'desktop_20_tao_group': ('Tạo Group mới trong Project', True, False),
    'desktop_21_chat_messenger_task': ('Chat Messenger theo Task trên Desktop', True, False),
    'mobile_31_project_group': ('Quản lý Project và các Group theo màu trên điện thoại', True, False),
    'mobile_32_chon_group': ('Chọn Group khi thêm hoặc chỉnh sửa Task', True, False),
    'mobile_36_chat_messenger_task': ('Chat Messenger theo Task trên điện thoại', True, False),
    'mobile_37_chat_menu_tin_nhan': ('Menu thao tác trên tin nhắn Task', True, False),
}

STYLE = """
<title>Ảnh chụp Tick and Task</title>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Be+Vietnam+Pro:wght@400;500;700;800&family=JetBrains+Mono:wght@400&display=swap">
<style>
/* Layout: review sheet. Header + filter chips, then phone shots in a dense
   grid and Desktop shots in a wide grid; tap a shot to see it full size. */
:root {
  --bg: #F6F4F1; --surface: #FFFFFF; --line: #E6E2DD;
  --ink: #1F1F1F; --muted: #67625C; --accent: #C24A14; --accent-soft: #FBE7DD;
  --new: #2E7D32; --new-soft: #E3F1E4;
  --font-ui: "Be Vietnam Pro", "Segoe UI", Roboto, system-ui, sans-serif;
  --font-mono: "JetBrains Mono", ui-monospace, Consolas, monospace;
}
@media (prefers-color-scheme: dark) { :root:not([data-theme="light"]) {
  --bg: #161514; --surface: #201E1D; --line: #3A3735;
  --ink: #F2EFEC; --muted: #A39E99; --accent: #F59A70; --accent-soft: #3A2A22;
  --new: #8FD694; --new-soft: #1F3321; color-scheme: dark } }
:root[data-theme="dark"] {
  --bg: #161514; --surface: #201E1D; --line: #3A3735;
  --ink: #F2EFEC; --muted: #A39E99; --accent: #F59A70; --accent-soft: #3A2A22;
  --new: #8FD694; --new-soft: #1F3321; color-scheme: dark }
body { background: var(--bg); color: var(--ink); font-family: var(--font-ui);
  font-size: 15px; line-height: 1.5; margin: 0; }
.wrap { max-width: 1400px; margin: 0 auto;
  padding-block: 28px 64px;
  padding-left: max(16px, env(safe-area-inset-left, 0px));
  padding-right: max(16px, env(safe-area-inset-right, 0px)); }
header { display: flex; flex-direction: column; gap: 6px; margin-bottom: 20px; }
h1 { font-size: clamp(26px, 4vw, 36px); font-weight: 800; margin: 0;
  letter-spacing: -0.01em; text-wrap: balance; }
h1 .tick { display: inline-grid; place-items: center; width: 1.1em; height: 1.1em;
  background: var(--accent); color: #fff; border-radius: 0.28em; font-size: 0.8em;
  vertical-align: 0.08em; margin-right: 0.3em; }
.meta { color: var(--muted); font-variant-numeric: tabular-nums; }
.filters { display: flex; flex-wrap: wrap; gap: 8px; margin: 8px 0 28px; }
.filters button { font: inherit; font-weight: 500; font-size: 14px; cursor: pointer;
  border: 1px solid var(--line); background: var(--surface); color: var(--ink);
  padding: 8px 14px; border-radius: 10px; min-height: 40px; }
.filters button[aria-pressed="true"] { background: var(--ink); color: var(--bg);
  border-color: var(--ink); }
.filters button:focus-visible, figure button:focus-visible { outline: 2px solid var(--accent);
  outline-offset: 2px; }
section { margin-bottom: 40px; }
h2 { font-size: 13px; font-weight: 700; text-transform: uppercase;
  letter-spacing: 0.08em; color: var(--muted); margin: 0 0 14px; }
.grid { display: grid; gap: 22px 18px; }
.phone { grid-template-columns: repeat(auto-fill, minmax(180px, 1fr)); }
.desk { grid-template-columns: repeat(auto-fill, minmax(min(100%, 440px), 1fr)); }
figure { margin: 0; display: flex; flex-direction: column; gap: 8px; min-width: 0; }
figure button { all: unset; cursor: zoom-in; display: block; border-radius: 12px;
  overflow: hidden; border: 1px solid var(--line); background: var(--surface); }
figure img { display: block; width: 100%; height: auto; }
figcaption { display: flex; flex-direction: column; gap: 3px; font-size: 14px; }
figcaption .file { font-family: var(--font-mono); font-size: 11.5px; color: var(--muted);
  overflow-wrap: anywhere; }
.tags { display: flex; gap: 6px; flex-wrap: wrap; }
.tag { font-size: 11px; font-weight: 700; letter-spacing: 0.04em; padding: 2px 7px;
  border-radius: 6px; }
.tag.new { background: var(--new-soft); color: var(--new); }
.tag.mock { background: var(--accent-soft); color: var(--accent); }
dialog { border: none; padding: 0; background: transparent; max-width: 96vw; max-height: 94vh; }
dialog::backdrop { background: rgba(10, 9, 8, 0.82); }
dialog img { display: block; max-width: 96vw; max-height: 86vh; width: auto; height: auto;
  border-radius: 10px; }
dialog p { color: #F2EFEC; margin: 10px 4px 0; font-size: 14px; }
.note { color: var(--muted); font-size: 13.5px; max-width: 70ch; }
@media (prefers-reduced-motion: no-preference) {
  figure button img { transition: transform 160ms ease; }
  figure button:hover img { transform: scale(1.015); }
}
</style>
"""

SCRIPT = """
<script>
(function () {
  var buttons = document.querySelectorAll('.filters button');
  var figures = document.querySelectorAll('figure');
  var sections = document.querySelectorAll('section');
  function apply(kind) {
    buttons.forEach(function (b) { b.setAttribute('aria-pressed', String(b.dataset.kind === kind)); });
    figures.forEach(function (f) {
      f.hidden = !(kind === 'all' || (kind === 'new' && f.dataset.new === '1') || f.dataset.device === kind);
    });
    sections.forEach(function (s) {
      s.hidden = !s.querySelector('figure:not([hidden])');
    });
  }
  buttons.forEach(function (b) { b.addEventListener('click', function () { apply(b.dataset.kind); }); });
  var dialog = document.getElementById('zoom');
  var big = dialog.querySelector('img');
  var cap = dialog.querySelector('p');
  document.querySelectorAll('figure button').forEach(function (b) {
    b.addEventListener('click', function () {
      var img = b.querySelector('img');
      big.src = img.src; big.alt = img.alt; cap.textContent = img.alt;
      dialog.showModal();
    });
  });
  dialog.addEventListener('click', function () { dialog.close(); });
  apply('all');
})();
</script>
"""


def figure(stem):
    caption, _, mock = CAPTIONS.get(stem, (stem, False, False))
    device = 'phone' if stem.startswith('mobile') else 'desk'
    tags = '<span class="tag mock">MÔ PHỎNG</span>' if mock else ''
    return (
        f'<figure data-device="{device}">'
        f'<button type="button" aria-label="Phóng to: {html.escape(caption)}">'
        f'<img src="{stem}.png" alt="{html.escape(caption)}" loading="lazy"></button>'
        f'<figcaption><span>{html.escape(caption)}</span>'
        f'<span class="file">{stem}.png</span>'
        f'{"<span class=\"tags\">" + tags + "</span>" if tags else ""}</figcaption></figure>'
    )


def body():
    stems = sorted(f[:-4] for f in os.listdir(SHOTS) if f.endswith('.png'))
    phone = [s for s in stems if s.startswith('mobile')]
    desk = [s for s in stems if s.startswith('desktop')]
    return f"""
<div class="wrap">
<header>
  <h1><span class="tick" aria-hidden="true">✓</span>Ảnh chụp Tick and Task</h1>
  <div class="meta">{len(stems)} ảnh · {len(phone)} điện thoại, {len(desk)} Desktop · Phiên bản 1.0.0 · Flutter 3.50.0</div>
  <p class="note">Ảnh được vẽ bằng engine test của Flutter từ dữ liệu mẫu. Ảnh gắn nhãn Mô phỏng là phần do Android tự vẽ (widget màn hình chính, khung bong bóng), được dựng quanh giao diện thật của app. Chạm vào ảnh để phóng to.</p>
</header>
<div class="filters" role="group" aria-label="Lọc ảnh">
  <button type="button" data-kind="all" aria-pressed="true">Tất cả</button>
  <button type="button" data-kind="phone" aria-pressed="false">Điện thoại</button>
  <button type="button" data-kind="desk" aria-pressed="false">Desktop</button>
</div>
<section><h2>Điện thoại</h2><div class="grid phone">{''.join(figure(s) for s in phone)}</div></section>
<section><h2>Desktop</h2><div class="grid desk">{''.join(figure(s) for s in desk)}</div></section>
</div>
<dialog id="zoom" aria-label="Ảnh phóng to"><img src="" alt=""><p></p></dialog>
"""


def main():
    page = body()
    full = ('<!doctype html>\n<html lang="vi">\n<head>\n<meta charset="utf-8">\n'
            '<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">\n'
            + STYLE + '</head>\n<body>\n' + page + SCRIPT + '</body>\n</html>\n')
    with open(os.path.join(SHOTS, 'index.html'), 'w', encoding='utf-8') as f:
        f.write(full)


if __name__ == '__main__':
    main()
