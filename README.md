<p align="center">
  <img src="Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" width="110" style="border-radius:24px" alt="KONG_TUBE Icon" />
</p>

<h1 align="center">KONG_TUBE iOS 🦍🎧</h1>

<p align="center">
  <strong>เบราว์เซอร์เปิดเพลง & ดูวิดีโอไร้โฆษณา สไตล์ YouTube สำหรับ iPhone / iPad</strong><br/>
  ออกแบบเฉพาะสำหรับสายเล่นเกมและฟังเพลงยาว ๆ — เล่นพร้อมเกมไม่ตัด, จอดำ OLED ประหยัดแบต, คุมเสียงละเอียด 1% และอัปเดตสด OTA จาก GitHub ได้ทันที
</p>

---

## ✨ ฟีเจอร์หลักทั้งหมด

### 🎨 UX / UI สไตล์ YouTube แท้
- โทนสี **YouTube Pure Dark (`#0F0F0F`)** ตัดด้วย **แดงกอริลลา (`#F9243C`)** ซ่อนแถบ URL รกตาและซ่อนแถบล่างของเว็บ YouTube ไม่ให้ซ้อนกัน 2 ชั้น
- **Floating Mini-Player** พร้อมเส้น Progress สีแดงเรียลไทม์ + **Bottom Tab Bar 4 แท็บ** (`Home`, `Radio`, `Library`, `Menu`) สลับจัดการเพลย์ลิสต์หรือตั้งค่าได้โดยเพลงไม่สะดุด
- **สลับ `📺 Video HD` ↔ `🎧 Audio-Only` ใน 1 แตะ** — ดูวิดีโอ HD เต็มจอ / จอลอย `PiP` แบบไม่มีโฆษณา หรือสลับเป็นโหมดฟังเสียงล้วน (144p Audio Stream) เพื่อประหยัดแบตสูงสุด

### 🛡️ KONG SHIELD — ระบบบล็อกโฆษณา 5 ชั้น + ตรวจจับโฆษณาหลุดอัตโนมัติ (Leak Lab)
- **Layer 1 — Deep YouTube JSON API Pruner:** ตัด `adPlacements`, `playerAds`, `adSlots`, `endscreen` ออกจากข้อมูลสตรีม YouTube / YT Music ตั้งแต่ก่อนเล่น (ไม่มีโฆษณาต้นคลิป กลางคลิป และหลังจบคลิป)
- **Layer 2 — Native WebKit C++ Content Blocker:** บล็อก 80+ เครือข่ายโฆษณาและตัวติดตามระดับ Native ของ Apple กินแบตแทบเป็น 0%
- **Layer 3 — Post-Roll & Anti-AdBlock Killer:** ลบหน้าโฆษณาคั่น *"Visit Advertiser"*, การ์ด Endscreen หลังจบวิดีโอ, และหน้าต่างแจ้งเตือนบังคับปิด AdBlock พร้อมข้ามโฆษณา 16x ทุก 0.45 วิ
- **Layer 4 — Cosmetic & Annoyance Cleaner:** ซ่อนแบนเนอร์ Premium, แถบ Cookie และมีสวิตช์ซ่อน YouTube Shorts (เลือกความแรงได้ 3 ระดับ: `Standard` / `Aggressive` / `Nuclear`)
- **Layer 5 — 🔍 Leak Lab (ตรวจจับโฆษณาหลุดอัตโนมัติ):**
  - สแกนหาโฆษณาแบบใหม่ที่หลุดรอดการบล็อก (`DOM-AD`, `SPONSOR-BADGE`, `VIDEO-LEAK`, `NET-LEAK`) แล้วเก็บลิสต์พร้อม CSS Selector / โดเมนไว้ให้
  - กด **`⚡ บล็อกเลย`** เพื่อบล็อกโฆษณาหลุดนั้นได้ทันที หรือกด **`ก๊อปรายงาน / แชร์ JSON`** ส่งกลับมาอัปเดตฐานข้อมูลต่อได้

### 🎵 เพลย์ลิสต์ & ฟีเจอร์สำหรับสายเกม
- **เล่นเพลงพร้อมเกมมือถือไม่ตัด (`● GameMix`):** ใช้ `AVAudioSession (.playback + .mixWithOthers)` เปิด RoV / PUBG / Genshin พร้อมฟังเพลงและปิดจอก็ยังเล่นต่อได้ *(หรือสลับเป็น `○ LockCtrl` เพื่อแสดงปุ่มคุมบนหน้าจอล็อก)*
- **หลายเพลย์ลิสต์ (`Library`):** ผสมเพลงจาก YouTube, YT Music, SoundCloud และ Radio ในลิสต์เดียวกัน เล่นต่ออัตโนมัติ, `Shuffle`, `Repeat`, ลากเรียงลำดับ และปัดลบ
- **Import เพลย์ลิสต์ YouTube ทีเดียวทั้งลิสต์** + **Export / Import `playlists.json`** ย้ายเพลย์ลิสต์ข้ามเครื่องระหว่าง **KONG_TUBE Windows ↔ iPhone** ได้
- **แถบเลื่อนปรับเสียงแนวตั้งละเอียดทีละ 1% (`🔊 XX%`)** พร้อมปุ่ม `+` / `−` และ **Mute เฉพาะเสียงเพลงในแอป**
- **โหมดจอดำ OLED (`Blackout / Pocket Mode`):** ดับพิกเซลจอ OLED เป็นสีดำสนิท ลดแสงจออัตโนมัติ เหลือเฉพาะปุ่มใหญ่ ๆ และกดค้างเพื่อปลดล็อกกันมือลั่น
- **Sleep Timer** (`15 / 30 / 45 / 60 นาที` หรือ `จบเพลงนี้`), **ปรับความเร็วเพลง (`0.50x – 2.00x`)**, **สลับโหมด `Auto / Desktop / Mobile`**, **ล้างแคชคืน RAM (`Clean`)**, และ **KONG_TUBE Radio 24 ชม. + เปิดไฟล์เพลงในเครื่อง**

---

## 🔄 ระบบอัปเดต 2 รูปแบบ

### 1. อัปเดตสดในแอปโดยตรง (OTA Hot-Update — ไม่ต้องลง `.ipa` ใหม่!)
- เข้าแท็บ **`Menu`** หรือ **`KONG SHIELD`** → กด **`อัปเดตสดในแอป (OTA)`**
- แอปจะดึงไฟล์ล่าสุดจากโฟลเดอร์ [`ota/`](ota/) บน GitHub มาอัปเดตทันทีใน 1 วินาที:
  - [`ota/shield-rules.json`](ota/shield-rules.json) — รายชื่อโดเมนและกฎบล็อกโฆษณาเพิ่มเติม
  - [`ota/kong-patch.js`](ota/kong-patch.js) — สคริปต์แก้ทางโฆษณา YouTube แบบใหม่
  - [`ota/config.json`](ota/config.json) — ค่า User-Agent และ CSS ซ่อนโฆษณาเพิ่มเติม
  - [`ota/litetune-radio.html`](ota/litetune-radio.html) — หน้าวิทยุและสถานีใหม่ ๆ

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
