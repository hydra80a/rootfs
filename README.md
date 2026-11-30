# WinHub RootFS for DroidSpaces

ساختار کامل **RootFS** برگرفته از [`winhub-emu/winhub`](https://github.com/winhub-emu/winhub) (بخش `tools/linuxfs`)، بهینه‌سازی و آماده‌سازی‌شده برای اجرا روی **DroidSpaces** (اندروید و لینوکس).

## چه چیزهایی در این RootFS قرار دارد؟

- **پایه سیستم:** Arch Linux ARM (`aarch64`) همراه با `systemd` و `/sbin/init` (الزامی برای بوت شدن در DroidSpaces)
- **درایور گرافیکی Adreno Turnip (KGSL):** کامپایل‌شده از Mesa 26.2.2 با پچ‌های `turnip/kgsl-drm-node.patch` و `turnip/kgsl-no-calibrated-timestamps.patch` برای دسترسی مستقیم به `/dev/kgsl-3d0` در اندروید
- **موتور گرافیکی و نمایش:** `gamescope`، `xorg-xwayland`، `mesa` (Zink)، `vulkan-tools`، `wayland-utils`، `pcmanfm`، `foot`
- **پشتیبانی Steam بومی ARM64 و Proton:**
  - کتابخانه‌های `GTK 2` (از دبیان) برای رابط کاربری Steam
  - کتابخانه‌های `GStreamer` سازگار (`libnettle.so.8`، `libtheoradec.so.1`، `libvpx.so.9`) برای پخش ویدیو در Proton
  - اسکریپت‌های کامل `bannerlator-*` (از جمله `bannerlator-steam-install` برای نصب مستقیم Steam ARM64 از سرور Valve)
- **شیم‌های کرنل اندروید (`preload/`):**
  - `libblsysv-aarch64.so`، `libblsysv-i686.so`، `libblsysv-x86_64.so` (شبیه‌سازی System V IPC برای کرنل‌های اندروید که `CONFIG_SYSVIPC` ندارند)
  - `libblsession.so`
- **تنظیمات اختصاصی DroidSpaces (`rootfs/`):**
  - گروه‌های شبکه و گرافیک اندروید: `aid_inet` (3003)، `aid_net_raw` (3004)، `droidspaces-gpu` (3005)
  - کاربر پیش‌فرض `winhub` (UID 1000) با دسترسی `sudo` بدون پسورد
  - تنظیم `systemd-networkd` برای شبکه NAT در DroidSpaces و `journald` در حالت `volatile` (حداکثر 32MB در رم)
  - اسکریپت راه‌انداز `winhub-session` با پشتیبانی از **Termux-X11** و **Wayland**

## ساختار مخزن

```text
.
├── .github/workflows/build-droidspaces-rootfs.yml   # ساخت خودکار .tar.xz و انتشار Release در GitHub Actions
├── droidspaces/winhub.conf                          # فایل کانفیگ نمونه برای DroidSpaces CLI
├── preload/                                         # سورس شیم‌های WinHub (SysV IPC، DRM/KGSL، ...)
├── turnip/                                          # پچ‌های KGSL برای Mesa Turnip
├── rootfs/                                          # Overlay نهایی سیستم‌فایل برای DroidSpaces
│   ├── etc/profile.d/90-winhub-droidspaces.sh
│   ├── etc/systemd/journald.conf.d/10-droidspaces.conf
│   ├── etc/systemd/network/10-droidspaces.network
│   ├── etc/sudoers.d/winhub
│   └── usr/local/bin/{winhub-session,bannerlator-*}
├── scripts/
│   ├── build-droidspaces-rootfs.sh                  # اسکریپت اصلی ساخت RootFS (.tar.xz و اختیاری .img)
│   ├── build-turnip.sh                              # کراس‌کامپایل Mesa Turnip با بک‌اند KGSL
│   └── generate_rootfs_json.py                      # تولید فایل rootfs.json برای مخزن DroidSpaces
└── rootfs.json                                      # مانیفست مخزن برای DroidSpaces
```

## نحوه ساخت (Build)

### روش ۱: ساخت خودکار با GitHub Actions (پیشنهادی)
1. وارد تب **Actions** در همین ریپازیتوری شوید.
2. ورک‌فلوی **Build WinHub DroidSpaces RootFS** را انتخاب کرده و روی **Run workflow** کلیک کنید.
3. اگر می‌خواهید مستقیماً در **Releases** منتشر شود، یک تگ (مثلاً `v1.0.0`) در فیلد `release_tag` وارد کنید.
4. خروجی `winhub-droidspaces-aarch64.tar.xz` به همراه `rootfs.json` آماده دانلود خواهد بود.

### روش ۲: ساخت لوکال روی سیستم لینوکس (Ubuntu/Debian)
```bash
./scripts/build-droidspaces-rootfs.sh /tmp/winhub-work ./out/winhub-droidspaces-aarch64.tar.xz
```
برای ساخت هم‌زمان ایمیج `ext4` (مناسب برای `--rootfs-img` در DroidSpaces):
```bash
./scripts/build-droidspaces-rootfs.sh /tmp/winhub-work ./out/winhub-droidspaces-aarch64.tar.xz \
  --img ./out/winhub-rootfs.img 4096
```

## نصب و اجرا در DroidSpaces

### در اپلیکیشن اندروید DroidSpaces:
1. فایل `winhub-droidspaces-aarch64.tar.xz` را به گوشی منتقل کنید.
2. گزینه **Install from file** را بزنید و فایل `.tar.xz` را انتخاب کنید.
3. در تنظیمات کانتینر، گزینه‌های زیر را فعال کنید:
   - **Use Sparse Image** (توصیه‌شده)
   - **GPU Mode** (`enable_gpu_mode=1`)
   - **Termux X11** (`enable_termux_x11=1`)
   - **Android Storage** (`enable_android_storage=1`)

### اجرای Steam یا محیط دسکتاپ داخل کانتینر:
```bash
# بررسی درایور Vulkan Turnip KGSL
winhub-session vkinfo

# نصب (در اولین اجرا) و اجرای Steam بومی ARM64 با Gamescope
winhub-session steam

# اجرای محیط فایل‌منیجر / دسکتاپ سبک
winhub-session desktop
```
