# PokeBrawl trên iPhone — tạo .ipa nhanh nhất

Game đã có sẵn điều khiển cảm ứng (2 stick + nút 1-4/A/B/L/V + tạm dừng), tự hiện
trên điện thoại/máy tính bảng và tự tránh notch. Việc còn lại là **ký số**: một file
.ipa cài được trên iPhone bắt buộc có chữ ký Apple + provisioning profile, và việc
ký này chỉ làm được trên **macOS với Xcode** (không làm được trên Windows).

Loadly cũng vậy: theo tài liệu của Loadly, file tải lên phải là .ipa đã ký do Xcode
Archive/Export tạo ra (kèm mobileprovision). Loadly không ký hộ.

## Cách 1 — Nhanh nhất, không cần máy Mac (GitHub Actions)

1. Push repo này lên GitHub (fork cũng được).
2. Tab **Actions** → **Build iOS IPA** → **Run workflow** (~10 phút, máy Mac đám mây).
3. Tải artifact **PokeBrawl-unsigned-ipa** → được `PokeBrawl-unsigned.ipa`.
4. Cắm iPhone vào Windows/Mac, mở **SideLoadly** (miễn phí) → đăng nhập Apple ID →
   kéo file .ipa vào → **Start**. Game cài thẳng lên máy.
   Hạn ký của Apple ID miễn phí là 7 ngày; hết hạn thì ký lại bằng đúng 3 bước trên.

## Cách 2 — Có máy Mac

```bash
./tools/build_ios_ipa.sh                 # PokeBrawl-unsigned.ipa, ký bằng SideLoadly
TEAM_ID=ABCDE12XYZ ./tools/build_ios_ipa.sh   # PokeBrawl-signed.ipa (Xcode đã đăng nhập Apple ID)
```

Hoặc mở Xcode project đã export sẵn trong `game/build/ios/PokeBrawl.xcodeproj`,
chọn team ở Signing & Capabilities, **Product → Archive → Distribute App**.

## Cách 3 — Cài qua Loadly

1. Tạo .ipa đã ký như Cách 2 (bản ký bằng tài khoản Apple Developer trả phí,
   hoặc chứng chỉ Ad-Hoc có UDID máy của bạn).
2. Vào loadly.io → Upload → chọn file .ipa → gửi link cài đặt cho iPhone đã
   đăng ký UDID → mở link trên iPhone → Install → tin cậy nhà phát triển trong
   Cài đặt nếu máy hỏi.

Lưu ý: `application/app_store_team_id` trong `game/export_presets.cfg` đang là
placeholder `ABCDE12XYZ`. Khi ký thật, thay bằng Team ID 10 ký tự của bạn
(hoặc đặt trực tiếp trong Xcode).

## Chơi online 1 vs 1 trên iPhone

- Menu chính → **Online**: một người **Host game**, người kia **Join** và nhập IP
  của host. Cả hai cần cùng một phiên bản build.
- Hai máy cùng Wi-Fi/LAN là chơi được. Khác mạng: host cần mở cổng **7777 UDP**
  trên router (hoặc hai máy cùng mạng VPN như Tailscale/Radmin VPN rồi nhập IP VPN).
- Trên iPhone, ô nhập IP dùng bàn phím của iOS.
