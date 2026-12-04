<p align="center">
  <img src="Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" width="110" style="border-radius:24px" alt="KONG_TUBE Icon" />
</p>

<h1 align="center">KONG_TUBE iOS 🦍🎧</h1>

<p align="center">
  <strong>แอปค้นหา & เล่นเพลง/วิดีโอ YouTube แบบ Native ไร้โฆษณา สำหรับ iPhone / iPad</strong><br/>
  ออกแบบเฉพาะสำหรับสายเล่นเกมและฟังเพลงยาว ๆ — เล่นผ่าน Native AVPlayer ปิดจอไม่ดับ, เปลี่ยนเพลงทันทีไม่หมุนค้าง, เล่นพร้อมเกมไม่ตัด, จอดำ OLED ประหยัดแบต และคุมเสียงละเอียด 1%
</p>

---

## ✨ ฟีเจอร์หลักทั้งหมด

### 🚀 Native YouTube Search + Native AVPlayer (พร้อม WebView Fallback อัตโนมัติ)
- **ค้นหาวิดีโอแบบ Native SwiftUI** — ดึงผลการค้นหา, คำแนะนำอัตโนมัติ (Autocomplete), หมวดหมู่เพลงแนะนำ (`เพลงไทยฮิต`, `สากลฮิต`, `Lo-Fi`, `Gaming / EDM`, `K-Pop`, `Hip-Hop`, `Live 24 ชม.`) และ **ประวัติการฟังล่าสุด** แสดงผลเป็นการ์ด Native ลื่นและเบา ไม่มีโฆษณาในฟีด
- **เล่นผ่าน Native `AVPlayer` เป็นหลัก:**
  - **ปิดจอ / สลับแอปเล่นต่อ 100%** พร้อมปกเพลงและแถบเลื่อนเวลาบนหน้าจอล็อก
  - **Preload เพลงถัดไปล่วงหน้า** เปลี่ยนเพลงทันทีไม่หมุนรอ
  - **สลับ `📺 Video HD` ↔ `🎧 Audio-Only` ใน 1 แตะ** — โหมด Audio ดึงสตรีมเสียง M4A 128kbps ล้วนประหยัดแบตสูงสุด โหมด HD เล่นสตรีม HLS พร้อม **Fullscreen HD / PiP / AirPlay** แท้
- **Auto-Fallback + KONG SHIELD 5 ชั้น:** หากวิดีโอใดดึงสตรีมตรงไม่ได้ (หรือเปิดลิงก์เว็บอื่น เช่น SoundCloud) แอปจะสลับไปเล่นผ่าน `WKWebView` พร้อมระบบบล็อกโฆษณา **KONG SHIELD** และ **Leak Lab** ให้อัตโนมัติ

### ⬇️ ดาวน์โหลดเพลง/วิดีโอ & เว็บเบราว์เซอร์ดูดวิดีโอ
- **ดาวน์โหลดเก็บไว้ฟังออฟไลน์ (`M4A / MP3 / MP4`):** โหลดเสียงหรือวิดีโอ MP4 จาก YouTube และจากเว็บไซต์ต่าง ๆ เก็บไว้เล่นออฟไลน์ในแอป แชร์ออกได้ทันที และเข้าถึงไฟล์ได้จากแอป **Files → On My iPhone → KONG_TUBE → Downloads**
- **แท็บ `Browser` + Media Sniffer:** เปิดเว็บไซต์ต่าง ๆ พร้อม KONG SHIELD บล็อกโฆษณา ตรวจจับลิงก์วิดีโอ/เสียง (`.mp4`, `.m3u8`, `.mp3`, `.m4a`) บนหน้าเว็บอัตโนมัติแล้วกดดาวน์โหลดได้ทันทีใน 1 แตะ

### 🎵 เพลย์ลิสต์, วิทยุ 24 ชม. & ฟีเจอร์สำหรับสายเกม
- **เล่นเพลงพร้อมเกมมือถือไม่ตัด (`● GameMix`):** ใช้ `AVAudioSession (.playback + .mixWithOthers)` เปิด RoV / PUBG / Genshin พร้อมฟังเพลงและปิดจอก็ยังเล่นต่อได้ *(หรือสลับเป็น `○ LockCtrl` เพื่อแสดงปุ่มคุมเต็มรูปแบบบนหน้าจอล็อก)*
- **หลายเพลย์ลิสต์ (`Library`):** เก็บเพลงจาก YouTube / Radio / URL, เล่นต่ออัตโนมัติ, `Shuffle`, `Repeat`, ลากเรียงลำดับ และปัดลบ
- **Import เพลย์ลิสต์ YouTube ทีเดียวทั้งลิสต์** + **Export / Import `playlists.json`** ย้ายเพลย์ลิสต์ข้ามเครื่องระหว่าง **Windows ↔ iPhone** ได้
- **KONG_TUBE Radio แบบ Native:** สถานีวิทยุสตรีมตรง 24 ชม. (SomaFM, Nightride FM, Radio Paradise), ลิงก์สตรีมตรง (MP3/AAC/Icecast/M3U8) และเปิดไฟล์เพลงใน iPhone จากแอป Files (`MP3 / M4A / FLAC / WAV`)
- **แถบเลื่อนปรับเสียงแนวตั้งละเอียดทีละ 1% (`🔊 XX%`)** พร้อมปุ่ม `+` / `−` และ **Mute**
- **โหมดจอดำ OLED (`Blackout / Pocket Mode`):** ดับพิกเซลจอ OLED เป็นสีดำสนิท ลดแสงจออัตโนมัติ คืนแสงเมื่อสลับแอป และกดค้างเพื่อปลดล็อกกันมือลั่น
- **Sleep Timer** (`15 / 30 / 45 / 60 นาที` หรือ `จบเพลงนี้`), **ปรับความเร็ว (`0.50x – 2.00x`)**, **ล้างแคชคืน RAM (`Clean`)**

---

## 📝 บันทึกการอัปเดต & คู่มือนักพัฒนา
- อ่านรายละเอียดการแก้ไขและปรับปรุงรายเวอร์ชันได้ที่ [CHANGELOG.md](CHANGELOG.md)
- อ่าน **ประวัติการพัฒนาตั้งแต่ Commit แรก + โครงสร้างไฟล์ทั้งหมด + คู่มือสำหรับผู้ร่วมพัฒนา** ได้ที่ [DEVELOPMENT_HISTORY.md](DEVELOPMENT_HISTORY.md)

---

## 🔄 ระบบอัปเดต 2 รูปแบบ

### 1. อัปเดตสดในแอปโดยตรง (OTA Hot-Update — ไม่ต้องลง `.ipa` ใหม่!)
- เข้าแท็บ **`Menu`** หรือ **`KONG SHIELD`** → กด **`อัปเดตสดในแอป (OTA)`**
- แอปจะดึงไฟล์ล่าสุดจากโฟลเดอร์ [`ota/`](ota/) บน GitHub มาอัปเดตทันที:
  - [`ota/config.json`](ota/config.json) — ค่า Innertube Client (สำหรับ Native `AVPlayer`), User-Agent และ CSS เสริม
  - [`ota/shield-rules.json`](ota/shield-rules.json) — รายชื่อโดเมนและกฎบล็อกโฆษณาเพิ่มเติม
  - [`ota/kong-patch.js`](ota/kong-patch.js) — สคริปต์แก้ทางโฆษณา YouTube แบบใหม่สำหรับโหมด Web Fallback
  - [`ota/litetune-radio.html`](ota/litetune-radio.html) — หน้าวิทยุสำรอง

### 2. อัปเดตเวอร์ชัน `.ipa` เต็ม (GitHub Releases + SideStore / AltStore)
- **ดาวน์โหลด `.ipa` ล่าสุด:** https://github.com/Call-Me-Jr-KR/test/releases/latest
- **ลิงก์ Source สำหรับ SideStore / AltStore (อัปเดตในมือถือได้เลย):**
  ```
  https://github.com/Call-Me-Jr-KR/test/releases/latest/download/apps.json
  ```

---

## 📱 วิธีติดตั้งลง iPhone

### วิธีที่ 1: Sideloadly (ง่ายสุดจาก Windows)
1. โหลด **`KONG_TUBE.ipa`** จากหน้า [Releases ล่าสุด](https://github.com/Call-Me-Jr-KR/test/releases/latest)
2. เปิด [Sideloadly](https://sideloadly.io/) → เสียบสาย iPhone → ลาก `KONG_TUBE.ipa` วาง → กรอก Apple ID → กด **Start**
3. บน iPhone เข้า **Settings → General → VPN & Device Management** → แตะ Apple ID → กด **Trust**
4. *(ทิปป้องกันหมดอายุ 7 วัน)* เปิด **Wi-Fi Refresh** ใน Sideloadly เพื่อให้ต่ออายุอัตโนมัติเมื่อคอมกับ iPhone อยู่ Wi-Fi เดียวกัน

### วิธีที่ 2: SideStore + แอป Shortcuts (ไม่ต้องเสียบคอมอีกเลย!)
1. ติดตั้ง **SideStore** บน iPhone → เพิ่ม Source:
   `https://github.com/Call-Me-Jr-KR/test/releases/latest/download/apps.json`
2. ติดตั้ง **`KONG_TUBE`** จากหน้า Source
3. ตั้ง Automation ในแอป **Shortcuts** บน iPhone: *"ทุกวันเวลา 03:00 น. → รันคำสั่ง Refresh All Apps ของ SideStore"* เพื่อต่ออายุอัตโนมัติผ่าน Wi-Fi ตลอดชีพ
