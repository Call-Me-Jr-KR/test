# ประวัติการพัฒนาและคู่มือนักพัฒนา — KONG_TUBE iOS (ตั้งแต่ Commit แรกจนถึงปัจจุบัน)

> เอกสารนี้จัดทำขึ้นเพื่อให้เพื่อนร่วมทีมสามารถเข้ามาอ่านภาพรวมสถาปัตยกรรม, ประวัติการเปลี่ยนแปลงทุก Commit ตั้งแต่จุดเริ่มต้นของโปรเจกต์ (`d3e35d7` → `0976ac2`), โครงสร้างไฟล์ทั้ง 25 ไฟล์ Swift, ข้อควรระวังสำคัญ และขั้นตอนการช่วยพัฒนาต่อได้ทันที

---

## 1. ภาพรวมโปรเจกต์ (Project Overview)

- **ชื่อแอป:** `KONG_TUBE` (Bundle ID: `com.litetune.browser`)
- **แพลตฟอร์ม & ภาษา:** iOS 16.0+ / Swift 5.9 / SwiftUI / `AVFoundation` / `WebKit` / XcodeGen (`project.yml`)
- **CI/CD อัตโนมัติ:** Push ขึ้น `main` → GitHub Actions (`.github/workflows/build-ios.yml`) สร้าง `.xcodeproj` ด้วย XcodeGen → คอมไพล์ unsigned ARM64 `KONG_TUBE.ipa` + `apps.json` (SideStore/AltStore) → ปล่อยเป็น GitHub Release `v1.0.<run_number>` อัตโนมัติ
  - *(หมายเหตุ: การแก้ไขเฉพาะไฟล์ `.md` หรือ `ota/**` จะไม่ทริกเกอร์การบิลด์ `.ipa` เพราะตั้งค่า `paths-ignore` ไว้แล้ว)*
- **สถาปัตยกรรมปัจจุบัน (Hybrid Native + Web Fallback):**
  1. **Native YouTube Search & Feed:** ยิง YouTube Innertube API ตรง (`/youtubei/v1/search`, `/youtubei/v1/next`, `/youtubei/v1/player`) ไม่พึ่งเซิร์ฟเวอร์กลาง
  2. **Native `AVPlayer` Engine:** เล่นเสียง M4A / วิดีโอ HLS / MP4 / วิทยุ / ไฟล์ออฟไลน์แบบ Native (ประหยัดแบต ปิดจอล็อกหน้าจอได้)
  3. **Clean WebView Fallback + KONG SHIELD 5 ชั้น:** สลับอัตโนมัติเมื่อ YouTube ไม่ส่งลิงก์สตรีมตรงให้ `AVPlayer` (หรือเมื่อเปิดเว็บทั่วไปในแท็บ Browser) พร้อมบล็อกโฆษณาด้วย `WKContentRuleList` + JS Deep JSON Pruner + CSS Cosmetic Filter + Leak Lab
  4. **Offline Downloader & Built-in Browser:** ดาวน์โหลด M4A / MP4 (รวมภาพ H.264 + เสียง AAC ด้วย `AVMutableComposition` แบบ lossless) แยกโฟลเดอร์ `YouTube` และ `Browser`
  5. **OTA Hot-Update (`ota/`):** อัปเดต Innertube client config, กฎบล็อกโฆษณา, และ JS patch สดจาก GitHub โดยไม่ต้องลง `.ipa` ใหม่

---

## 2. สรุปประวัติการเปลี่ยนแปลงตั้งแต่ Git แรก (Chronological History — 29 Commits)

### ระยะที่ 1: กำเนิดโปรเจกต์ LiteTune → รีแบรนด์เป็น KONG_TUBE & สร้างระบบ KONG SHIELD (2026-12-03)

| # | Commit | สรุปการเปลี่ยนแปลง |
|---|---|---|
| 1 | `d3e35d7` | **Initial Commit — LiteTune iOS v1.0:** สร้างโปรเจกต์ SwiftUI + `WKWebView` + XcodeGen (`project.yml`) + GitHub Actions บิลด์ `.ipa` อัตโนมัติ 22 ไฟล์เริ่มต้น พร้อมฟีเจอร์หลัก 8 อย่าง (Safari 18 UA, `AudioSessionManager` GameMix, `PlaylistStore` รองรับ import/export JSON, `BlackoutOverlayView` จอดำ OLED, `VerticalVolumeOverlay` ปรับเสียง 1%, `YouTubePlaylistImporter`, `AppUpdater`, หน้าวิทยุ `litetune-radio.html`, ไอคอน Gorilla) |
| 2 | `85aa1a2` | ปรับ `EcoUserScripts.swift` ให้ยังคง transition ของ UI บน iOS ที่ลื่นไหล ขณะที่ยังประหยัดแบตในโหมดเสียงล้วน |
| 3 | `3d3765b` | **Rename เป็น `KONG_TUBE`:** เปลี่ยนชื่อแอป, ชื่อไฟล์ `.ipa`, metadata ใน `Info.plist`, `project.yml`, `build-ios.yml`, `AudioSessionManager`, `AppUpdater` |
| 4 | `a736fa8` | **Redesign UI สไตล์ YouTube Dark + Gorilla Crimson:** เพิ่ม `BrandLogo`, ปรับ `ContentView`, `PlaylistSheetView`, `ToolsSheetView`, `VerticalVolumeOverlay`, `BlackoutOverlayView` และเพิ่มปุ่มสลับโหมดวิดีโอ HD / Fullscreen ใน 1 แตะ |
| 5 | `e8a71ed` | **เพิ่มระบบ KONG SHIELD 5-Layer Zero-Ad Engine:** เพิ่มหน้า `AdShieldView.swift` (Dashboard + Presets: Standard / Aggressive / Nuclear), ขยาย `ContentBlockerRules.swift` (บล็อกโดเมนโฆษณา/Tracker ระดับ C++ WebKit) และเพิ่ม YouTube JSON Ad Pruner + Anti-AdBlock Killer + 16x Ad-Skip ใน `EcoUserScripts.swift` |
| 6 | `446726c` | เพิ่มการลบโฆษณาหลังจบคลิป (post-roll ads), หน้าคั่นผู้ลงโฆษณา (interstitial) และ endscreen overlay ใน `EcoUserScripts.swift` |
| 7 | `350a0ae` | **เพิ่มระบบ OTA Hot-Update & Leak Lab:** เพิ่ม `OTAManager.swift`, `UnblockedAdStore.swift`, โฟลเดอร์ `ota/` (`manifest.json`, `config.json`, `shield-rules.json`, `kong-patch.js`, `litetune-radio.html`) และระบบตรวจจับโฆษณาหลุด + ปุ่มบล็อกทันที (Quick Block) |
| 8 | `df43b22`, `67054d2`, `fe12039`–`45e133c` | *(ช่วงอัปโหลดไฟล์ผ่านหน้าเว็บ GitHub พลาดทับไฟล์เก่าจนบิลด์ `#12`–`#15` เสีย — ได้รับการกู้คืนสมบูรณ์ใน Commit ถัดไป)* |

---

### ระยะที่ 2: กู้คืนโค้ด + เปลี่ยนสถาปัตยกรรมเป็น Native YouTube & AVPlayer v2.0 (2026-12-04)

| # | Commit | สรุปการเปลี่ยนแปลง |
|---|---|---|
| 9 | `5f849f0` | **กู้คืนโค้ดทั้ง 20 ไฟล์ + แก้เพลงดับตอนปิดจอ & หมุนค้างตอนจบเพลง:** เพิ่ม Silent Audio Keep-Alive ใน `AudioSessionManager`, เอา rule บล็อก `googlevideo.com/.*ctier=L` ออก, ดัก `/get_midroll_info` และ `/youtubei/v1/ad_break` ตอบ `200 {}` ทันที (0ms), หยุดยิง `setPlaybackQuality('tiny')` ซ้ำทุก 450ms, แก้ `UnblockedAdStore` ISO-8601 date decoding, แคชไฟล์ export และแก้ workflow re-run |
| 10 | `5a23374` | **Major Architecture Upgrade — Native YouTube Search + Native `AVPlayer` Engine:** เพิ่ม `YouTubeModels.swift`, `YouTubeNativeService.swift`, `NativePlayerController.swift`, `HomeFeedView.swift`, `NowPlayingSheetView.swift`, `RadioNativeView.swift` — เปลี่ยนหน้าหลักจากการเปิดเว็บ YouTube เป็น Native SwiftUI Feed + Autocomplete + หมวดหมู่เพลง + ประวัติการฟัง (`HistoryStore`) เล่นผ่าน Native `AVPlayer` (ดึงสตรีมผ่าน Innertube `IOS` / `ANDROID_VR` + Preload เพลงถัดไป) และสลับเข้า WebView Fallback อัตโนมัติเมื่อดึงสตรีมตรงไม่ได้ |
| 11 | `0de466a` | สร้าง `CHANGELOG.md` และอัปเดต `README.md` สำหรับสถาปัตยกรรม Native v2.0 |
| 12 | `431f111` | **รองรับ YouTube Playlist & Mix บนหน้า Home:** แสดงการ์ด `PLAYLIST`, ดึงเพลงทั้งเพลย์ลิสต์ (100+ เพลง) เข้าคิว `AVPlayer`, วางลิงก์เพลย์ลิสต์เพื่อเล่นได้ทันที และบันทึกทั้งลิสต์เข้า Library ใน 1 แตะ |
| 13 | `7ef4e18` | **เพิ่มระบบดาวน์โหลดออฟไลน์ & แท็บ Web Browser + Media Sniffer:** เพิ่ม `DownloadManager.swift`, `DownloadsSheetView.swift`, `WebBrowserTabView.swift` — ขยายแถบล่างเป็น 5 แท็บ (`Home`, `Browser`, `Radio`, `Library`, `Menu`), โหลดเสียง M4A / วิดีโอ MP4 ลงเครื่องเก็บในแอป Files และสแกนดักลิงก์วิดีโอ/เสียง (`.mp4`, `.m3u8`, `.mp3`, `.m4a`) บนหน้าเว็บอัตโนมัติ |
| 14 | `15b36dd` | แยกหมวดหมู่การดาวน์โหลดชัดเจนระหว่างแท็บ **YouTube** (`Downloads/YouTube`) และแท็บ **Browser** (`Downloads/Browser`) |
| 15 | `c4ce990` | เพิ่ม **Clean Player Mode** สำหรับ Web Fallback (ซ่อนแถบ YouTube / ปุ่มเปิดแอป / ปุ่มแตะเพื่อเปิดเสียง / ชื่อคลิปซ้ำด้านล่าง) และเปลี่ยนมาใช้ `AVURLAssetHTTPUserAgentKey` มาตรฐาน iOS 16+ |
| 16 | `f9b90d5` | แก้แถบเลื่อนเวลา (Seek Slider) ใน `NowPlayingSheetView` ให้เลื่อนแม่นยำทั้งโหมด `AVPlayer` และ `Web Fallback` |

---

### ระยะที่ 3: แก้ระบบดาวน์โหลดบนเครื่องจริง, Lock Screen / Control Center & Full Codebase Audit (2026-12-04)

| # | Commit | สรุปการเปลี่ยนแปลง |
|---|---|---|
| 17 | `7e95a0b` | **แก้ระบบดาวน์โหลดให้ใช้งานได้จริงบน iPhone:** ย้ายไฟล์ `tempURL` แบบ synchronous ภายใน callback ของ `URLSession.downloadTask` (แก้ iOS ลบไฟล์ temp ก่อนย้าย), ทดสอบสตรีมก่อนโหลด (`extractVerifiedDownloadStream`), รวมภาพ H.264 720p + เสียง AAC เป็น MP4 ด้วย `AVMutableComposition` แบบ lossless, และแนบ `WKHTTPCookieStore` + `Referer`/`Origin` ตอนโหลดจาก Browser |
| 18 | `4120a8e` | **แก้ Lock Screen & Control Center (`v1.0.18`):** แก้กด Pause จากหน้าจอล็อก/Control Center แล้วไม่ยอมหยุด (จำกัดหน้าต่าง Auto-Resume เฉพาะตอนเข้า background 1.8 วิแรก), และเปลี่ยนปุ่ม `-10 วิ / +10 วิ` เป็นปุ่ม **เพลงก่อนหน้า (`⏮`) / เพลงถัดไป (`⏭`)** ทั้งฝั่ง `MPRemoteCommandCenter` และดัก `navigator.mediaSession` |
| 19 | `72ece13` | **แก้จบเพลงตอนล็อกหน้าจอแล้วไม่เล่นเพลงถัดไป:** ดึงคิว Up Next ให้ทำงานทั้งใน `AVPlayer` และ `Web Fallback`, คง Background Keep-Alive + `beginBackgroundTask` ข้ามช่วงเปลี่ยนเพลง, และให้ `WKWebView.didFinish` สั่งเริ่มเล่นเพลงใหม่อัตโนมัติขณะล็อกหน้าจอ |
| 20 | `fb4bc52` | **Full Codebase Audit & Hardening (`v1.0.19` — แก้ครบทั้ง 33 ไฟล์):** ตรวจโค้ดทุกบรรทัดและแก้บั๊กครบทุกระดับ ได้แก่: แก้ compile error `currentDownloadedItemId: UUID?`, แก้ปุ่ม Mute สลับซ้ำ 2 รอบ, แก้เสียงเบาลงแบบยกกำลังสอง (`LockCtrl` vs `GameMix`), ตั้งค่าเริ่มต้น `mixWithGames = false`, จัดการสายเข้า/ถอดหูฟัง/media services reset, แก้ `document.hidden` spoof ขัด Auto-Resume ตัวเอง, แก้ Regex `|` ใน WebKit Content Blocker (`[:/]`, `[&?]`), อุดช่องโหว่ Cookie/Scheme/Path Traversal/Race Condition ใน `DownloadManager`, ใช้ UTF-8 byte scanner ใน `YouTubePlaylistImporter`, ย้ายไฟล์ระบบภายในไป `Application Support`, รวม `.sheet(item: $activeSheet)` เดียวกัน `.sheet` ชนบน iOS 16, และใช้ `ZStack` รักษาสถานะทุกแท็บ |
| 21 | `aaa8d4e` | **แก้จอดำ & ค้างเชื่อมต่อ (`v1.0.20`):** เพิ่ม `isActiveHost` ใน `LiteWebViewRepresentable` กันแท็บ Browser ที่ซ่อนอยู่แย่ง `WKWebView` ออกจาก `NowPlayingSheetView`, ซิงก์ `isAppBackgrounded` จาก `UIApplication.shared.applicationState`, แก้ ID `<style>` (`litetune-eco-style`), และเพิ่ม 6-second `AVPlayer` stall watchdog |
| 22 | `0976ac2` | **แก้ค้าง `"กำลังเชื่อมต่อสตรีม..."` & Web Fallback จอดำแบบครบวงจร (`v1.0.21`):** รีเซ็ต `userRequestedPause` ผ่าน `prepareForWebFallback`, เพิ่ม `hasPlayedOnce` กัน YouTube initial pause ไม่ให้ poison `userPaused = true`, เปลี่ยน `LiteWebViewRepresentable` เป็น `WebViewHostContainer` แบบ Frame-based (`layoutSubviews`), เพิ่มเกราะกันบล็อกโดเมน/CSS หลักของ YouTube (`isProtectedDomain` / `isUnsafeHiddenSelector`), เพิ่มตัวกู้ navigation error 104 / WebContent process crash, ให้โหมด Video HD ลองไคลเอนต์ถัดไปหาก `IOS` ไม่มีลิงก์วิดีโอ, และแสดงสถานะสตรีมจริงพร้อมปุ่ม **"ลองใหม่"** ใน `NowPlayingSheetView` |
| 23 | `e3ec69f` | **แก้เพลงดับตอนปิดหน้าจอ/ปัดออก & เล่นเพลงถัดไปอัตโนมัติ + รองรับ Apple CarPlay (`v2.2.0`):** เพิ่ม `didEnterBackground`/`willEnterForeground` lifecycle + ถอด `AVPlayerViewController.player` และปิด video tracks ชั่วคราวตอนแบ็กกราวด์ (Apple QA1668), คง Silent Audio Keep-Alive ตลอดช่วงแบ็กกราวด์, ใช้ Native Audio-Only + Multi-Client Retry ก่อนตกไป WebView ตอนล็อกจอ, อุด Race Condition `pause`-before-`didEnterBackground` ใน `EcoUserScripts`/`WebBrowserStore` + Native Web-End Watchdog, และเพิ่มการรองรับ **Apple CarPlay** ครบทั้ง Now Playing / พวงมาลัยรถยนต์ (Shuffle/Repeat/Speed/Like/Queue/Auto-Start) และหน้าแอป Native CarPlay 4 แท็บ (`CarPlaySceneDelegate.swift` + `AppContainer.shared`) |
| 24 | `pending` | **Clean UI Revamp (`v2.3.0`):** ปรับหน้าตาทั้งแอปให้สะอาดและใช้งานง่ายสำหรับผู้ใช้ทั่วไป — แถบหัวแอปเหลือ 2 ปุ่ม (`ฟังเสียง/ดูวิดีโอ` + `ระดับเสียง`), แถบเมนูล่างภาษาไทย 5 หมวด (`หน้าแรก / คลังเพลง / วิทยุ / เว็บ / ตั้งค่า`), รวม `เพลย์ลิสต์ / ดาวน์โหลด / ไฟล์ในเครื่อง` ไว้ใน `คลังเพลง`, ซ่อนลิงก์ดิบในเพลย์ลิสต์, พับช่องลิงก์วิทยุและตั้งค่าขั้นสูง/OTA/UA, ลดปุ่มตัวเล่นเต็มจอเหลือ 4 ปุ่มหลัก, และเพิ่มกล่องยืนยันก่อนล้างประวัติ |

---

## 3. โครงสร้างไฟล์ทั้งหมดในโปรเจกต์ (Architecture Map)

```text
E:\git\test\
├── project.yml                              # สเปก XcodeGen (iOS 16.0, Swift 5.9, targets, Info.plist)
├── .github/workflows/build-ios.yml          # CI/CD บิลด์ unsigned KONG_TUBE.ipa + SideStore apps.json
├── Resources/
│   ├── Info.plist                           # สิทธิ์ Background Audio, ATS, File Sharing, SideStore schemes
│   ├── litetune-radio.html                  # หน้าวิทยุสำรอง (Offline HTML)
│   └── Assets.xcassets/                     # AppIcon-1024 + BrandLogo
├── ota/                                     # ไฟล์อัปเดตสด OTA จาก GitHub (ไม่ต้องลง .ipa ใหม่)
│   ├── manifest.json                        # เลขเวอร์ชัน OTA และ path ไฟล์
│   ├── config.json                          # Innertube Clients, Safari UAs, Extra CSS Selectors
│   ├── shield-rules.json                    # โดเมน/path บล็อกโฆษณาเพิ่มเติม
│   ├── kong-patch.js                        # JS Hot-patch สำหรับแก้ทางโฆษณา YouTube แบบใหม่
│   └── litetune-radio.html                  # หน้าวิทยุเวอร์ชัน OTA
└── Sources/                                 # ซอร์สโค้ด Swift ทั้งหมด 26 ไฟล์
    ├── LiteTuneApp.swift                    # @main Entry Point + AppContainer.shared (DI ถือ Store ทั้งหมด)
    ├── AudioSessionManager.swift            # AVAudioSession, Silent Keep-Alive, Now Playing, CarPlay Route & Remote Commands
    ├── CarPlay/
    │   └── CarPlaySceneDelegate.swift       # Native Apple CarPlay 4-Tab UI (ล่าสุด/เพลย์ลิสต์/ออฟไลน์/วิทยุ) + Up Next Queue
    ├── Models/
    │   ├── PlaylistModels.swift             # AppStoragePaths, PlaylistStore, AppSettings (UserDefaults)
    │   └── YouTubeModels.swift              # YouTubeVideoItem, ExtractedStream, MusicCategory, RadioStation, HistoryStore
    ├── Player/
    │   ├── NativePlayerController.swift     # ศูนย์กลางควบคุมการเล่น (AVPlayer + Web Fallback + Queue + Sleep Timer)
    │   └── DownloadManager.swift            # ดาวน์โหลด YouTube (M4A/MP4 + AVMutableComposition mux) & Browser Media
    ├── Web/
    │   ├── YouTubeNativeService.swift       # Innertube API (/search, /next, /player), WebView SAPISIDHASH Auth & Probing
    │   ├── YouTubePlaylistImporter.swift    # ดึงรายการเพลงจากลิงก์ YouTube Playlist (UTF-8 byte scanner)
    │   ├── SponsorBlockService.swift        # ข้ามช่วงสปอนเซอร์ / ช่วงพูดนอกเรื่องใน MV (sponsor.ajay.app)
    │   ├── LyricsService.swift              # ดึงเนื้อเพลงซิงก์เวลา LRC และ Plain Text (lrclib.net)
    │   ├── VideoStatsService.swift          # Return YouTube Dislike API (ยอดถูกใจ / ไม่ถูกใจ)
    │   ├── WebBrowserStore.swift            # เจ้าของ WKWebView, Navigation/Script Delegates, WebViewHostContainer
    │   ├── EcoUserScripts.swift             # JS ที่ฉีดเข้า WKWebView (Ad Pruner, Auto-Skip, MediaSession, Sniffer)
    │   ├── ContentBlockerRules.swift        # สร้าง JSON กฎ WebKit Content Blocker + เกราะกันบล็อกโดเมนหลัก
    │   ├── OTAManager.swift                 # ดึง/ตรวจสอบ/แคชไฟล์ OTA จาก GitHub
    │   ├── UnblockedAdStore.swift           # เก็บประวัติโฆษณาที่หลุด (Leak Lab)
    │   └── AppUpdater.swift                 # เช็คเวอร์ชัน .ipa ใหม่จาก GitHub Releases + ลิงก์ SideStore/AltStore
    └── Views/
        ├── ContentView.swift                # โครงหลัก 5 แท็บ (ZStack), Top Bar, Mini Player, Single .sheet(item:)
        ├── HomeFeedView.swift               # หน้า Home ค้นหา YouTube, Autocomplete, หมวดหมู่, ประวัติล่าสุด
        ├── NowPlayingSheetView.swift        # หน้าตัวเล่นเต็มจอ (Native Video / Artwork / Web Fallback / Up Next)
        ├── WebBrowserTabView.swift          # แท็บ Browser + Media Sniffer Floating Button
        ├── RadioNativeView.swift            # แท็บ Radio 24 ชม. + Custom URL + เปิดไฟล์เพลงจากแอป Files
        ├── PlaylistSheetView.swift          # แท็บ Library จัดการเพลย์ลิสต์, Import YouTube, Export/Import JSON
        ├── DownloadsSheetView.swift         # หน้าจัดการไฟล์ดาวน์โหลด (แยกแท็บ YouTube / Browser + แชร์/เล่นออฟไลน์)
        ├── ToolsSheetView.swift             # แท็บ Menu (Sleep Timer, Speed, OTA Sync, App Update, Cache Clean)
        ├── AdShieldView.swift               # หน้า KONG SHIELD Dashboard + Leak Lab + Custom Domains/Selectors
        ├── BlackoutOverlayView.swift        # โหมดจอดำ OLED ประหยัดแบต + กันมือลั่น
        └── VerticalVolumeOverlay.swift      # ป๊อปอัปปรับเสียงแนวตั้งละเอียดทีละ 1%
```

---

## 4. ข้อควรระวังสำคัญสำหรับเพื่อนร่วมทีม (Development Rules & Gotchas)

1. **ต้องรองรับ iOS 16.0 และ Swift 5.9 เสมอ:**
   - ห้ามใช้ API ที่เพิ่งมีใน iOS 17+ (เช่น `onChange(of:) { old, new in }` แบบ 2 พารามิเตอร์ ให้ใช้แบบ 1 พารามิเตอร์ หรือ `.contentMargins` ฯลฯ)
   - ห้ามเรียก property ที่เป็น `@MainActor` ภายใน `deinit` (ให้ใช้ `nonisolated` หรือจัดการผ่าน weak wrapper / `NotificationCenter` token)
2. **กฎเหล็กของ WebKit Content Blocker (`ContentBlockerRules.swift` & `ota/shield-rules.json`):**
   - WebKit Content Blocker **ไม่รองรับ** Regex token เหล่านี้: `|`, `{`, `}`, `(?`, `\d`, `\w`, `\s`, `\b` — หากใส่ไปแม้แต่จุดเดียว กฎทั้งชุดจะคอมไพล์ไม่ผ่าน!
   - ห้ามบล็อกโดเมนหลัก (`youtube.com`, `googlevideo.com`, `ytimg.com`, `ggpht.com`) — มีฟังก์ชัน `ContentBlockerRules.isProtectedDomain` ป้องกันไว้อยู่แล้ว
3. **การย้าย `WKWebView` ข้าม View (`LiteWebViewRepresentable`):**
   - แอปใช้ `WKWebView` ตัวเดียว (`browser.webView`) ร่วมกันระหว่าง `WebBrowserTabView`, `NowPlayingSheetView`, และ off-screen keep-alive ใน `ContentView`
   - ต้องส่ง `isActiveHost: Bool` ให้ถูกต้องเสมอ และใช้ `WebViewHostContainer` (frame-based) เพื่อไม่ให้แท็บที่ซ่อนอยู่ (`opacity(0)`) แย่ง `webView` ออกมาจากหน้าจอที่แสดงอยู่
4. **SwiftUI `.sheet` บน iOS 16:**
   - ห้ามแปะ `.sheet` หลายอันซ้อนกันใน View เดียว — ให้เพิ่ม case ใน `ActiveSheet` enum ใน `ContentView.swift` แล้วเรียก `presentSheet(...)` แทน
5. **โครงสร้างไฟล์ที่เก็บในเครื่องผู้ใช้:**
   - ไฟล์ข้อมูลภายใน (`playlists.json`, `recent_history.json`, `ad_leaks.json`, `ota/`, `local_audio/`) เก็บใน **`Application Support/KONG_TUBE/`** (`AppStoragePaths`)
   - โฟลเดอร์ `Documents/Downloads/{YouTube,Browser}` เท่านั้นที่เปิดให้ผู้ใช้เห็นผ่านแอป **Files**
6. **YouTube Innertube API เปลี่ยนแปลงได้ตลอดเวลา:**
   - หาก YouTube บล็อก `IOS` หรือ `ANDROID_VR` client version เดิม สามารถอัปเดต client version ใหม่ใน [`ota/config.json`](ota/config.json) และเพิ่มเลขเวอร์ชันใน [`ota/manifest.json`](ota/manifest.json) เพื่อให้ผู้ใช้กดอัปเดตสด (OTA) ในแอปได้ทันทีโดยไม่ต้องบิลด์ `.ipa` ใหม่

---

## 5. ขั้นตอนการร่วมพัฒนา (How to Contribute & Build)

1. **โคลนโปรเจกต์:**
   ```bash
   git clone https://github.com/Call-Me-Jr-KR/test.git
   cd test
   ```
2. **สร้างและเปิดใน Xcode (บน macOS):**
   ```bash
   brew install xcodegen
   xcodegen generate
   open KONG_TUBE.xcodeproj
   ```
3. **หากพัฒนาบน Windows (ไม่มี macOS / Xcode):**
   - แก้ไขโค้ดใน `Sources/` และตรวจสอบไวยากรณ์ JS ใน `EcoUserScripts.swift` + JSON ใน `ota/` ให้เรียบร้อย
   - อัปเดต `CHANGELOG.md` และ `DEVELOPMENT_HISTORY.md`
   - `git push origin main` → GitHub Actions (`macos-latest`) จะคอมไพล์และออกไฟล์ `KONG_TUBE.ipa` ใหม่ให้ภายใน ~2 นาทีที่หน้า [GitHub Releases](https://github.com/Call-Me-Jr-KR/test/releases)
