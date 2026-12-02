# LiteTune iOS — เบราว์เซอร์เปิดเพลงประหยัดเครื่องสำหรับ iPhone / iPad

แอป iOS แท้ (SwiftUI + `WKWebView` + `WKContentRuleList`) ออกแบบเฉพาะสำหรับการเปิดเพลงฟังระหว่างเล่นเกมมือถือ

## ฟีเจอร์เด่น
- **`● GameMix` (เปิดไว้เป็นค่าเริ่มต้น):** ใช้ `AVAudioSession (.playback + .mixWithOthers)` ทำให้เปิดเพลงเล่นพร้อมเกมมือถือ (RoV / PUBG / Genshin ฯลฯ) ได้โดยเพลงไม่ตัด และปิดจอก็ยังเล่นต่อได้ *(แตะสลับเป็น `○ LockCtrl` หากต้องการขึ้นปุ่มควบคุมบนหน้าจอล็อก)*
- **หลายเพลย์ลิสต์ + กด `+ Save` เก็บเพลงทันที:** ผสมเพลงจาก YouTube, YouTube Music, SoundCloud และ Radio ในลิสต์เดียวกันได้ พร้อมเล่นต่ออัตโนมัติ, `Shuffle`, `Repeat`, ลากเรียงลำดับ และปัดลบ
- **บล็อกโฆษณา & ประหยัดเครื่องระดับ Native:** ใช้ `WKContentRuleList` ของ Apple (กินแบต/RAM ต่ำมาก) + ปุ่ม **`● Audio`** (ซ่อนวิดีโอ + บังคับ 144p + ปิดอนิเมชัน + ป้องกัน YouTube หยุดตอนพับจอ) และ **`○ No-Img`** (บล็อกรูปภาพประหยัด RAM/เน็ตขั้นสุด)
- **แถบเลื่อนปรับเสียงแนวตั้งละเอียด 1% (`Vol XX% ▴`):** ลากขึ้น-ลงละเอียดทีละ 1% (ละเอียดกว่าปุ่มข้างเครื่อง iPhone 6 เท่า) พร้อมปุ่ม `+` / `−` ทีละ 1% และปุ่ม **Mute เฉพาะเสียงเพลงในแอป**
- **`Radio` ในตัว:** สถานีวิทยุสตรีมตรง 24 ชม. ไม่มีโฆษณา + เปิดไฟล์เพลงจากแอป Files ใน iPhone ได้

---

## วิธีบิลด์ไฟล์ `LiteTune.ipa` ฟรี (ไม่ต้องมีเครื่อง Mac)

### ขั้นที่ 1: อัปโหลดโฟลเดอร์ `LiteTune-iOS` ขึ้น GitHub
1. สร้าง Repository ใหม่บน [github.com](https://github.com/new) (ตั้งชื่อเช่น `LiteTune-iOS` จะเปิด Public หรือ Private ก็ได้)
2. เปิด PowerShell ในโฟลเดอร์ `LiteTune-iOS` แล้วรัน:
   ```powershell
   git init
   git add .
   git commit -m "Initial LiteTune iOS"
   git branch -M main
   git remote add origin https://github.com/<ชื่อผู้ใช้ของคุณ>/LiteTune-iOS.git
   git push -u origin main
   ```

### ขั้นที่ 2: โหลดไฟล์ `LiteTune.ipa` จาก GitHub Actions
1. เข้าหน้าเว็บ GitHub ของ Repo -> กดแท็บ **Actions**
2. รอเวิร์กโฟลว์ **Build LiteTune iOS (.ipa)** รันเสร็จ (ประมาณ 2–3 นาที จะขึ้นเครื่องหมายถูกสีเขียว)
3. กดเข้าไปดู -> เลื่อนลงมาที่ส่วน **Artifacts** -> กดดาวน์โหลด **`LiteTune-iOS-IPA`** แล้วแตกไฟล์จะได้ **`LiteTune.ipa`**

---

## วิธีลง `LiteTune.ipa` เข้า iPhone จากเครื่อง Windows

### วิธีที่ง่ายสุด: ใช้ Sideloadly (ฟรี)
1. ดาวน์โหลด [Sideloadly](https://sideloadly.io/) บน Windows (และติดตั้ง iTunes เวอร์ชันเว็บ Apple หากยังไม่มี)
2. เสียบสาย iPhone เข้าคอมพิวเตอร์ -> กด **Trust** บนหน้าจอ iPhone
3. เปิด Sideloadly -> ลากไฟล์ **`LiteTune.ipa`** ใส่ -> กรอก Apple ID -> กด **Start**
4. บน iPhone เข้า **การตั้งค่า (Settings) → ทั่วไป (General) → VPN และการจัดการอุปกรณ์ (VPN & Device Management)** -> แตะ Apple ID ของคุณ -> กด **เชื่อถือ (Trust)**
5. เปิดใช้งานแอป **LiteTune** ได้เลย!

*(หมายเหตุ: Apple ID ฟรีจะใช้งานได้รอบละ 7 วันแล้วกดต่ออายุใหม่ หรือใช้ **SideStore** เพื่อต่ออายุอัตโนมัติบน iPhone ผ่าน Wi-Fi โดยไม่ต้องเสียบคอม)*
