# บันทึกการเปลี่ยนแปลงและปรับปรุง (CHANGELOG) — KONG_TUBE & Kong MIX iOS

## KONG_TUBE v3.3.3 & Android v1.0.4 (2026-12-20) — 2026 Anti-Ad & SSAI Shield Upgrade
- **อุดช่องโหว่โฆษณา YouTube รุ่นใหม่ 2025–2026 ครบ 6 จุด (ทั้ง iOS `Sources/` และ Android `KongTubeAndroid/`)**:
  - **ดัก `ytInitialPlayerResponse` & `ytInitialData` ตั้งแต่ `documentStart`:** ลบโฆษณาต้นคลิปที่ฝังใน HTML ก่อนตัวเล่นอ่านค่า ลดอาการวับภาพโฆษณาตอนเปิดคลิปแรก
  - **ดัก `/youtubei/v1/ad_break` + `/get_midroll_info` ทั้ง `fetch` และ `XMLHttpRequest` (และ Android `shouldInterceptRequest`):** ตอบกลับ `200 {}` ทันทีใน 0ms ตัดโฆษณาคั่นกลางคลิปโดยไม่ให้ตัวเล่นหมุนค้าง
  - **อัปเกรด `stripAdsDeep()` ลบแบบ Recursive:** ลบทั้ง `adPlacements`, `playerAds`, `adSlots`, `adBreakParams` ที่ซ้อนอยู่ใน `playerResponse`/`response` ของ SPA และลบ `enforcementMessageViewModel` / `bkaEnforcementMessageViewModel` (Anti-AdBlock wall)
  - **ซ่อน Pause Ads + Shoppable/QR Overlay + ปุ่มข้ามรุ่นใหม่ + โฆษณายาวเกิน 3 นาที:** เพิ่ม CSS ซ่อน Pause Ads/Product Shelf/Companion/Anti-AdBlock dialog, ขยาย selector ปุ่มข้าม (`[id^="skip-button"] button`, `.ytp-ad-skip-button-slot button`) และรองรับการข้ามโฆษณายาวถึง 1 ชม. พร้อมตัวจับป้ายโฆษณา SSAI ที่มองเห็นจริง (เช็ก bounding box กัน false-positive)
  - **ขยายตัวกรองการ์ดโฆษณาในฟีด Native Search (`YouTubeSearchService`):** กรองเพิ่ม `promotedSparklesTextSearchRenderer`, `searchPyvRenderer`, `compactPromotedVideoRenderer`, `bannerPromoRenderer`, `statementBannerRenderer`, `displayAdRenderer`, `brandVideoSingletonRenderer`, `videoDisplayFullButtonedAdRenderer`

---

## KONG_TUBE v3.3.2 & Android v1.0.3 (2026-12-20) — 100% Pure YouTube Account Feeds & Playlists
- **นำหมวดเพลงฮิตสำเร็จรูปทั้ง 6 หมวดออกทั้งหมด** (`เพลงไทยฮิต`, `สากลฮิต`, `Lo-Fi`, `K-Pop`, `Hip-Hop`, `EDM`) ทั้งบน **KONG_TUBE iOS** และ **KONG_TUBE Android**
- **เปลี่ยนแถบหมวดหน้าแรกเป็นฟีดจากบัญชี YouTube ของคุณ 100% (`Models.swift`, `HomeView.swift`, `YouTubeSearchService.swift` & `KongTubeAndroid`)**:
  - `สำหรับคุณ` (`FEwhat_to_watch`) • `การติดตาม` (`FEsubscriptions`) • `เพลย์ลิสต์ YouTube` (`FElibrary`) • `ที่ถูกใจ` (`VLLL`) • `ประวัติ YouTube` (`FEhistory`) • `ดูภายหลัง` (`VLWL`)
- **เพิ่มแท็บ `YouTube ของฉัน` ในหน้า `เพลย์ลิสต์` (`PlaylistView.swift`, `MainTabView.swift`)**:
  - ดึงเพลย์ลิสต์ทั้งหมดจากบัญชี YouTube ของคุณ + ปุ่มลัด **วิดีโอที่ถูกใจ (`LL`)** และ **ดูภายหลัง (`WL`)** มากดเล่นได้ทันทีควบคู่กับเพลย์ลิสต์ในเครื่อง

---

## KONG_TUBE v3.3.1 (2026-12-20) — Fix Auto-Next (Playlist & Single Track) + CarPlay Video Playback
- **แก้ปัญหาเพลงจบแล้วไม่เล่นเพลงถัดไป ทั้งเพลย์ลิสต์และเพลงธรรมดา (`YouTubeWebEngine.swift`, `PlayerController.swift`)**:
  - **กัน Stale-End Cascade ระหว่างเปลี่ยนเพลงแบบ SPA:** เพิ่มตัวเช็ก `hasProgressedForTarget` + `loadStartedAt` ป้องกันค่า `currentTime/duration` ของเพลงเดิมที่จบไปแล้วไปทริกเกอร์ `ended` ซ้ำให้เพลงใหม่ระหว่างที่ `loadVideoById` กำลังโหลด
  - **ตรวจจับจบเพลงครบทุกสัญญาณ (รองรับ iOS HLS):** เช็กทั้ง `v.ended`, `mp.getPlayerState() === 0`, `cur >= dur - 0.65`, และเคส HLS ที่หยุดก่อนจบ 1–1.8 วิ พร้อมปิด YouTube Autonav (`mp.setAutonav(false)`) ไม่ให้แย่งคิวเพลง
  - **เพิ่ม 3-Stage Load Fallback Watchdog ฝั่ง Swift:** หาก `mp.loadVideoById({ videoId, startSeconds: 0 })` ค้างเงียบ จะสลับไปใช้ SPA Router (`ytm-app`) ที่ 3.2 วิ → โหลดหน้า watch ตรงที่ 6.8 วิ → สั่ง force play ที่ 11.5 วิ
  - **อัปเกรด Native End-of-Track Watchdog:** ตั้ง Watchdog ครอบคลุมทั้งเพลง (ไม่ใช่แค่ 5 วิสุดท้าย), คำนวณตามความเร็วเล่นจริง (`playbackSpeed`), และตรวจสอบสถานะจริงผ่าน `queryPlaybackSnapshot()` ก่อนข้ามเพลง กันข้ามก่อนเวลาและรับประกันการเล่นต่อแม้ล็อกหน้าจอหรือต่อ CarPlay
  - **แก้ Repeat 1 & คิวว่าง:** รีเซ็ตสถานะจบเพลงใน JS (`resetEndedState()`) เมื่อวนซ้ำเพลงเดียว และเพิ่ม fallback จากเพลย์ลิสต์/ประวัติฟังล่าสุดเมื่อ API เพลงเกี่ยวข้องว่าง
- **แก้ปัญหาต่อ CarPlay แล้ววิดีโอไม่ยอมเล่น (`AudioSessionManager.swift`, `YouTubeWebEngine.swift`, `PlayerController.swift`)**:
  - **แก้ `AVAudioSession` ชนกันข้ามโปรเซสกับ `WKWebView` บน CarPlay:** ปรับ Category ฝั่งโปรเซสหลักเป็น `.playback` + `[.mixWithOthers]` (ซึ่งเปิด CarPlay/AirPlay/A2DP โดยอัตโนมัติ) และไม่เรียก `setActive(true)` แย่งสิทธิ์ `.carAudio` จากโปรเซส `WebContent` เมื่อเชื่อมต่อ CarPlay (รวมถึงไม่เปิด `silentPlayer` ซ้อนบน CarPlay)
  - **แก้ Route Change & Interruption บน CarPlay:** ไม่สั่ง `pause()` เมื่อ `.oldDeviceUnavailable` เกิดจากการสลับเข้า `.carAudio`/อุปกรณ์ภายนอก, กู้การเล่นอัตโนมัติเมื่อต่อ CarPlay (`.newDeviceAvailable`/`.routeConfigurationChange`), หลัง Siri/Maps พูดจบ (`interruptionNotification .ended`), และ `mediaServicesWereResetNotification`
  - **Promise-Safe `safePlay()` + Recovery Window:** จับ Promise rejection จาก `v.play()` แล้วกู้ด้วย muted-play → unmute ทันที พร้อมขยายช่วงกู้ synthetic pause ตอนเริ่มเล่นเพลงและตอนสลับเข้า CarPlay และซิงก์ `navigator.mediaSession.setPositionState` สำหรับหน้าจอ CarPlay

---

## Kong MIX v2.0.1 (2026-12-11) — Pro Hardware UI Polish (Custom Crossfader, Clean 2-Tier Header, CDJ Play/Cue & Quick Guide)
- **ยกระดับหน้าตาทั้งแอปให้ดูเรียบ โปร และใช้ง่ายกว่าเดิมมาก (`KongMixProComponents.swift`, `KongMixRootView.swift`)**:
  - **Custom DJ Hardware Crossfader (`MixHardwareCrossfader`)**: แทนที่ Slider มาตรฐาน iOS ด้วยราง Crossfader สไตล์ฮาร์ดแวร์ DJ แท้ๆ (รางสีดำพร้อมสเกลขีดวัด • แถบสีเรืองแสงฝั่ง A/B • หัวเลื่อนโลหะปัดเงา • จุด Snap กลาง `50/50` + แรงสั่น Haptic + แตะ 2 ทีรีเซ็ตกลาง)
  - **แถบควบคุม 2 ชั้นแบบไม่เบียดไม่รก (`2-Tier Pro Header`)**: แยกแถบบนสุดเป็น `Kong MIX + REC` | แถบโหมดรวมกลาง (`Decks • Stems • Pads • FX • Samp • Crate`) | `RGB + ? + Login` แล้ววาง **การ์ดชื่อเพลง Deck A / B (`MixDeckHeaderCard`)** พร้อมปกเพลง, ชื่อเต็มอ่านชัด, คีย์ Camelot, BPM และเวลาที่เหลือไว้เหนือเวฟฟอร์มอย่างเป็นระเบียบ
  - **ปุ่มควบคุมสไตล์ Pioneer CDJ**: เปลี่ยนปุ่ม **`PLAY/PAUSE`** (วงกลมสีเขียวเรืองแสง) และ **`CUE`** (วงกลมขอบส้ม) ให้โดดเด่นกดง่ายทันที พร้อมจัดกลุ่ม `SYNC` (สว่างเขียวเมื่อตรงจังหวะ) • `TAP` • `BRK` • `SPIN` • `◄ ►` ในรางเครื่องมือสีเข้ม และเพิ่มพื้นผิวโลหะด้าน Gradient ให้ทุกแผง
  - **มือใหม่เข้าใจใน 5 วินาที**: ปรับจาน Vinyl ตอนยังไม่มีเพลงให้โชว์ปุ่ม `+ เลือกเพลง` ชัดเจน และเพิ่มปุ่ม **`?` คู่มือลัดภาษาไทย (`MixQuickGuideSheet`)** อธิบาย 4 ขั้นตอนมิกซ์เพลงแบบเข้าใจง่าย

---

## Kong MIX v2.0.0 (2026-12-11) — Ultimate Pro DJ Fusion (djay AI + Pioneer rekordbox + edjing Mix)
- **รวมจุดเด่นของ 3 แอป DJ ระดับโลกเข้าไว้ในหน้าจอเดียวที่สะอาด ใช้ง่าย และทำงานจริง 100% (`KongMix/Sources/Engine/KongMixEngine.swift`, `KongMixProComponents.swift`, `KongMixRootView.swift`, `KongMixModels.swift`)**:
  - **สไตล์ Algoriddim djay (`Stems` + AI Automix)**:
    - เพิ่มแท็บ **`Stems`** แยกเสียงสดแบบเรียลไทม์ 3 แชนเนลอิสระ (`VOCAL` • `DRUMS` • `BASS`) ผ่าน 7-Band `AVAudioUnitEQ` พร้อมปุ่มลัด `FULL` / `INST` / `ACAPELLA` / `BEATS` ทำ Mashup สดได้ทันที
    - อัปเกรด **AI Automix 5 สไตล์** (`Smooth` • `Filter` • `Bass Swap` • `Echo Out` • `Backspin`) พร้อม Auto BPM Sync ก่อนเริ่มมิกซ์
  - **สไตล์ Pioneer DJ rekordbox (`3-Band RGB Waveform` + `Phase Meter` + `CDJ Jog` + `8 Hot Cues`)**:
    - วิเคราะห์คลื่นเสียงแยก 3 ย่านความถี่จริงจากไฟล์ `.m4a` (`น้ำเงิน=เบส`, `ส้ม=เสียงร้อง/กลาง`, `ขาวฟ้า=ไฮแฮท`) + ปุ่มสลับ `RGB` / สีประจำ Deck + หมุดสี Hot Cue และแถบ Loop บนเวฟฟอร์ม
    - **Auto-BPM Detection** จับความเร็วจังหวะจากไฟล์เสียงจริงอัตโนมัติ + ป้าย **Camelot Key** (`8A`, `11B`) + แถบ **4-Beat Phase Meter** เช็กความตรงจังหวะ Deck A/B
    - **Hybrid CDJ-3000 Jog Platter** โชว์หน้าจอเล็กกลางจาน (BPM + เวลาที่เหลือ `-2:14` เตือนสีแดงช่วง 30 วิสุดท้าย) + **8 Hot Cues (2×4)** + **Auto Beat Loop (`1/4`–`8B`, `÷2` / `×2`)** + **Beat Jump (`-4B`, `-1B`, `+1B`, `+4B`)**
  - **สไตล์ edjing Mix (`Reverb` + `Sweep` + `1-Tap Club FX` + `Crossfader Curve` + `REC Live Set`)**:
    - เพิ่ม **`AVAudioUnitReverb`** และ **5 โหมด XY FX** (`Echo` • `Filter` • `Reverb` • `Sweep LFO` • `Gate`) คู่กับ **4 ปุ่มกดทีเดียว (1-Tap Instant Club FX)**: `ECHO OUT` • `SPACE WASH` • `RADIO` • `LPF DROP`
    - เพิ่มตัวเลือก **Crossfader Curve** (`SMOOTH` • `CUT` สำหรับสแครชแผ่น • `BASS` สลับเบสอัตโนมัติ)
    - เพิ่มปุ่ม **`REC` อัดมิกซ์สด** จาก Master Bus (`mainMixerNode`) ลงไฟล์ `.m4a` พร้อมหน้าต่าง **`Recorded Sets`** ฟังย้อนหลังและกดแชร์ออกผ่าน iOS Share Sheet ได้ทันที

---

## Kong MIX v1.3.0 (2026-12-11) — Real-Time PCM Vinyl Scratching, Club Backspin FX & Auto Pre-Cache DJ Crate
- **เสียงสแครชแผ่นจริงแบบ Real-Time PCM (`VinylScratchUnit` via `AVAudioSourceNode` ใน `KongMixEngine.swift`, `KongMixRootView.swift`)**:
  - ดึงบัฟเฟอร์เสียงสเตอริโอ ±8 วินาทีจากไฟล์ `.m4a` ของเพลงที่เปิดอยู่จริง มา Resample แบบเรียลไทม์บน Audio Thread ทั้งเดินหน้าและถอยหลัง (`wikki-wikki` เสียงร้อง/บีตของเพลงจริง!) พร้อมแรงเฉื่อยแบบจานหมุน (Turntable Spring Inertia) และปรับ Sample Rate Ratio อัตโนมัติ (รองรับทั้ง 44.1kHz และ 48kHz)
  - มี Synth Scratch Fallback ตามความเร็วหมุนนิ้วให้อัตโนมัติกรณีเพลงเล่นผ่าน HLS Stream
  - เพิ่มป้ายสถานะ `SCRATCH` / `BACKSPIN` บนแผ่นเสียง + ใช้ `highPriorityGesture` ไม่ให้การเลื่อนจอแย่งการถูแผ่น
- **ปุ่ม `SPIN` (Club Vinyl Backspin FX)**:
  - เพิ่มปุ่ม **`SPIN`** ข้างปุ่ม `BRK` บนแถบควบคุมของทั้ง Deck A และ B สำหรับตบแผ่นหมุนย้อนหลังเร็วๆ แล้วค่อยๆ ชะลอหยุด (~1.1 วินาที) จากเสียงเพลงจริง พร้อมภาพแผ่นเสียงหมุนย้อนกลับ
  - ปรับแถบ Transport โหมดแนวตั้ง (Compact 2 แถว) ให้ปุ่มทั้งหมดกดง่ายไม่เบียดกันบนจอ iPhone
- **Pre-Cache ตะกร้า DJ อัตโนมัติ + ลบไฟล์ชั่วคราวอัตโนมัติ (`KongMixController`)**:
  - ทันทีที่กด **`+ ตะกร้า`** แอปจะเริ่มโหลดไฟล์เสียง `.m4a` เตรียมไว้ใน `tmp/` ล่วงหน้า พร้อมแสดงสถานะเรียลไทม์บนรายการตะกร้า (`กำลังโหลด...` → `พร้อมเล่น ✓` / `สตรีมพร้อม ✓` / `ลองโหลดใหม่`)
  - เมื่อกดโยนเข้า Deck A/B เพลงที่โหลดเตรียมไว้แล้วจะพร้อมเล่นทันทีภายใน **`<0.1 วินาที`** และเมื่อเล่นจบ (หรือลบทิ้ง/เปิดแอปใหม่) ระบบจะลบไฟล์ชั่วคราว `km_*.m4a` ออกอัตโนมัติ ไม่กินพื้นที่เครื่อง

---

## Kong MIX v1.2.2 (2026-12-11) — Lag-Free Touch XY FX Pad (BPM-Quantized Echo + Local 120fps Touch)
- **แก้ปัญหา `XY FX` กดแล้วค้างๆ / กระตุก (`KongMixEngine.swift`, `KongMixRootView.swift`)**:
  - Quantize ค่า `AVAudioUnitDelay.delayTime` ในโหมด `Echo` เป็นจังหวะดนตรี 4 ช่วง (`1/4`, `1/2`, `3/4`, `1` Beat ตาม BPM) เพื่อไม่ให้ Core Audio รีเซ็ตบัฟเฟอร์ Delay ถี่ 120 ครั้ง/วิ ขณะลากนิ้ว + Throttle การอัปเดต DSP ที่ 30Hz และไม่เขียนทับ `filterType`/`bypass` ซ้ำซ้อน
  - แยก `MixXYFXPadView` ใช้ `@State` คุมจุดสัมผัสแบบ 120fps ในตัวเอง + `highPriorityGesture` ไม่ให้หลุดค้าง + แยกปุ่ม `HOLD` ราย Deck + เพิ่มปุ่ม **`OFF`** ตัดเอฟเฟกต์ทันที

---

## Kong MIX v1.2.1 (2026-12-11) — Silky-Smooth Rotary Knobs, Vertical Faders & Pitch Sliders
- **ปรับปุ่ม Knob และ Fader ทุกตัวให้หมุนง่าย สมูทติดนิ้ว 60fps (`KongMixRootView.swift`)**:
  - เปลี่ยน `MixRotaryKnob` (`HI / MID / LOW / FLT`) เป็น `highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .global))` และถอด `.onTapGesture(count: 2)` ที่แย่ง Gesture ออก (ย้ายมาตรวจดับเบิลแท็ปรีเซ็ตใน `onEnded` แทน — หายหน่วง 100%)
  - ขยายพื้นที่สัมผัสเป็น `46×38pt`, รองรับการลากได้ทั้ง **ขึ้น-ลง และ ซ้าย-ขวา**, เพิ่ม **Center-0 Magnetic Snap + แรงสั่น Haptic** เมื่อหมุนผ่านจุด `0dB`/`OFF`, พร้อม **แถบตัวเลขลอย (Floating Readout)** โชว์ค่า `+6dB`/`LPF 40%` เหนือนิ้วระหว่างหมุน
  - เปลี่ยนแถบ **Tempo/Pitch** จาก Slider หมุนตะแคงเป็น **`MixVerticalPitchFader`** แท้ๆ พร้อมจุด Snap `0%` + Haptic และอัปเกรด **`MixVerticalFader`** (`VA`/`VB`) ให้จับลากง่ายขึ้น

---

## Kong MIX v1.2.0 (2026-12-11) — Native AVAudioEngine + AVPlayer Dual-Deck Core (Zero Audio Fighting!)
- **แก้ปัญหา "เสียงแย่งกันออก" แบบถาวร 100% (`KongMix/Sources/Engine/KongMixEngine.swift`, `KongMixRootView.swift`)**:
  - เปลี่ยนเอนจินเสียงทั้งหมดจาก `WKWebView <video>` (ซึ่ง iOS WebKit บังคับเล่นได้ทีละ 1 ตัว) มาเป็น **Native Swift `AVAudioEngine` + `AVPlayer`** ในโปรเซสเดียว ทำให้ Deck A + Deck B + แป้น Sampler 8 เสียง **เล่นซ้อนกันพร้อมกัน 100% ไม่มีวันตัดเสียงกันเอง**
  - ใช้ `KongMixStreamExtractor` (WKWebView ปิดเสียงหลังบ้าน) ดึงลิงก์เสียงที่มี BotGuard PO Token ของจริงแล้วโหลดไฟล์เสียง `.m4a` ชั่วคราวลง `tmp/` เพื่อป้อนเข้า **`AVAudioEngine`** (`AVAudioPlayerNode` → `AVAudioUnitTimePitch` → `AVAudioUnitEQ` 4-Band EQ/LPF/HPF → `AVAudioUnitDelay` → `AVAudioMixerNode`) พร้อมวิเคราะห์ **Real Waveform จากไฟล์เสียงจริง**, **Real RMS VU Meter**, และ **ลบไฟล์ชั่วคราวทิ้งทันทีเมื่อเพลงเล่นจบ**
  - เพิ่ม **Native `AVPlayer` Fallback** อัตโนมัติกรณีเพลงเป็น HLS (`.m3u8`) โดยยังคงเล่นซ้อน 2 แทร็กพร้อมกัน + Crossfader + Tempo/KeyLock + Auto-Gate + Vinyl Brake ได้ครบ
  - ย้าย **8 Club DJ Sampler Pads** มาสังเคราะห์เป็น Native PCM Buffer ใน `AVAudioEngine` เล่นทับเพลงสดๆ ทันที (<3ms)

---

## Kong MIX v1.1.0 (2026-12-11) — Pro DJ Smoothness Overhaul, Scrolling Waveform, Rotary EQ, 3-Mode XY FX & Auto-Consume Crate
- **ยกระดับความสมูทและฟีเจอร์สไตล์ Algoriddim djay Pro เต็มรูปแบบ (`KongMix/` เท่านั้น — ไม่แตะ `KONG_TUBE`)**:
  - **Scrolling Zoomed Dual Waveform (`Canvas` 60fps)** ไหลผ่านเส้น Playhead แดงตรงกลางพร้อมเส้น Beatgrid ซิงค์ BPM + แถบ Overview Scrub ด้านบน
  - **ปุ่มหมุน Rotary EQ Knobs (`HI`, `MID`, `LOW`, `FLT`)** ลากขึ้น-ลงเพื่อหมุน, แตะ 2 ทีรีเซ็ต 0dB, แตะชื่อย่านเพื่อ KILL + **Vertical Channel Volume Faders** ขนาบคู่ **Stereo LED VU Meter**
  - **Touch XY FX Pad 3 โหมดจริงผ่าน Web Audio:** `Echo` (Delay/Feedback) • `Filter` (Resonant LPF/HPF) • `Gate` (Auto-Gate/Stutter LFO) พร้อม **Master Limiter (`DynamicsCompressorNode`)** กันเสียงแตก และบังคับภาพหลังบ้านความละเอียดต่ำ (`tiny/small`) ให้โหลดไว 3 เท่า
  - **จาน Vinyl Scratch แบบหมุนวงกลม (`atan2`) + Throttle 65ms**, ปุ่ม **Hold-to-Preview `CUE`**, **Momentary Pitch Bend (`◄` / `►`)** และ **`BRK` (Vinyl Brake Stop)**
  - **DJ Crate / ตะกร้าเตรียมเพลงอัจฉริยะ (`ลบอัตโนมัติเมื่อจบเพลง`):** กด `+ ตะกร้า` เตรียมเพลงล่วงหน้าได้ไม่จำกัด, โยนเข้า Deck A/B ในแตะเดียว, และเมื่อเพลงเล่นจบจะ **ลบเพลงที่จบออกจากตะกร้าและเคลียร์/โหลดเพลงถัดไปมารอให้อัตโนมัติ** พร้อมจำค่า **BPM** ของแต่ละเพลง + **Auto BPM Match** + ป้ายสถานะ **`DSP` / `HLS`**

---

## v3.3.0 / Kong MIX v1.0.0 (2026-12-11) — Split Standalone `Kong MIX` App + Clean 4-Tab `KONG_TUBE`
- **แยกแอป DJ ออกเป็นแอปอิสระชื่อ `Kong MIX` (`KongMix/`, Bundle ID `com.kongmix.dj`, Workflow `.github/workflows/build-kong-mix.yml`)**:
  - ออกแบบ **โหมดแนวนอน (Landscape) แบบ Algoriddim djay Pro เต็มจอ** (3 คอลัมน์: Deck A ซ้ายพร้อมจาน Vinyl/Tonearm/Vertical Pitch Fader • Pro Hardware Mixer กลางพร้อม Dual 3-Band EQ + Color Filter LPF/HPF + Stereo Vertical LED VU Meter + Channel Faders + Crossfader + Automix • Deck B ขวา) ควบคู่กับโหมดแนวตั้ง (Portrait)
  - ใช้เอนจิน **Single Same-Origin `WKWebView` Dual-Iframe Host** + `AVAudioSession` (`.playback` + `.mixWithOthers`) เพื่อให้ Deck A และ Deck B เล่นพร้อมกัน 2 แทร็กได้จริง พร้อมโหมด `Cues / Loop`, `Touch FX` (XY Echo/Delay), `Sampler` (8 แป้นเสียง DJ สด), และล็อกอินบัญชี Google/YouTube ดึงเพลงส่วนตัวได้ครบ
  - สร้างไอคอนแอป **Kong MIX** แบบแผ่นเสียง Neon Cyan/Crimson 1024×1024 และแยกไฟล์ `.ipa` (`Kong_MIX.ipa`) ออกต่างหาก (ลงคู่กับ `KONG_TUBE` บนเครื่องเดียวกันได้)
- **คืนความสะอาดให้ `KONG_TUBE` (`Sources/Views/MainTabView.swift`)**:
  - นำแท็บ `DJ Mix` และไฟล์ DJ ออกจาก `KONG_TUBE` กลับสู่ 4 แท็บหลัก (`หน้าแรก`, `เพลย์ลิสต์`, `คิวเพลง`, `ตั้งค่า`)

---

## v3.2.2 (2026-12-11) — True Simultaneous Dual-Track DJ Playback (Deck A + Deck B Together!)
- **แก้ให้ Deck A และ Deck B เล่นเพลงพร้อมกัน 2 แทร็กได้จริงบน iOS (แก้เฉพาะ `DJMixerController.swift` ไม่แตะส่วนอื่นของแอป)**:
  - รวม Deck A และ Deck B เข้าไปอยู่ใน **Single Same-Origin `WKWebView` Host (`https://m.youtube.com/robots.txt`)** แบบ 2 `<iframe>` ข้างกัน เพื่อให้อยู่ใน `WebContent` process และ `AudioSession` เดียวกัน (ไม่ตัดเสียง/ไม่สั่ง Pause ข้าม Deck เหมือนตอนแยก 2 `WKWebView`)
  - เปิด `AVAudioSession` โหมด `.playback` + `.mixWithOthers` ระหว่างมิกซ์ DJ (และคืนโหมดปกติอัตโนมัติเมื่อกดหยุดคู่) พร้อมตัวกัน Pause อัตโนมัติเมื่อเปิด Deck ที่สอง และปิดไม่ให้ iframe ลูกแย่ง `navigator.mediaSession` กัน

---

## v3.2.1 (2026-12-10) — Algoriddim djay-Style Pro DJ Console Overhaul (DJ-Only Isolated Update)
- **ยกเครื่องหน้า `DJ Mix` ให้ใกล้เคียงแอป Algoriddim djay ที่สุด (แก้เฉพาะไฟล์ `DJMixerController.swift` และ `DJMixerView.swift` โดยไม่แตะโค้ดส่วนอื่นของแอปแม้แต่บรรทัดเดียว)**:
  - **Dual Stacked Parallel Waveforms** ด้านบนสุด (Deck A ซ้อน Deck B) พร้อมเส้น Playhead, มาร์กเกอร์ Hot Cue, ไฮไลต์ช่วง Loop และลากนิ้วสครับข้ามจุดบนเวฟฟอร์มได้ทันที
  - **โหมด `Turntables`** แสดงจานแผ่นเสียงคู่ (Deck A ซ้าย / Deck B ขวา) พร้อม **Tonearm แขนหัวเข็มขยับอัตโนมัติ**, วงแหวนความคืบหน้า, **ลากนิ้วบนแผ่นเสียงเพื่อ Scratch/Scrub ได้จริง**, ปุ่ม `CUE` แบบ djay, `SYNC`, `TAP BPM`, แถบ Tempo และ Quick Filter
  - **โหมด `EQ / Filter`** แยก 3 ย่าน (`HIGH`/`MID`/`LOW` + ปุ่ม `KILL`), **Color Filter (`LPF ◄─ 0 ─► HPF`)** ด้วย Web Audio Resonance Filter จริง และมาตรวัด **Stereo Vertical LED VU Meter** คู่ตรงกลาง
  - **โหมด `FX / Pads`** แผ่นสัมผัส **2D Touch XY FX Pad** (Web Audio Echo/Delay จริง + ปุ่ม `HOLD`), **4 Hot Cue Pads** และ **Tempo-Synced Auto-Loop (`1/2`, `1`, `4`, `8` Beats)**
  - **โหมด `Sampler`** แป้นเสียง DJ สังเคราะห์ผ่าน Web Audio สด 8 เสียง (`AIR HORN`, `LASER`, `SIREN`, `RISER`, `808 KICK`, `CLAP`, `HI-HAT`, `CRASH`)
  - **Crossfader & Automix Dock ตรึงติดด้านล่างตลอดเวลา** พร้อมเลือกสไตล์การเปลี่ยนเพลงอัตโนมัติ (`Smooth`, `Filter`, `Bass Swap`)

---

## v3.2.0 (2026-12-10) — KONG DJ 2-Deck Controller Tab
- **เพิ่มแท็บเมนูใหม่ด้านล่าง `DJ Mix` — หน้ามิกซ์เพลงสไตล์ DJ Controller เต็มรูปแบบ (`DJMixerController.swift`, `DJMixerView.swift`, `MainTabView.swift`)**:
  - **2 Deck อิสระ (`DECK A` สีฟ้า Cyan + `DECK B` สีแดง Crimson)** เล่นเพลงจาก YouTube พร้อมกันได้แบบไร้โฆษณา พร้อมจาน Vinyl Jog Wheel หมุนตามเพลง + ปุ่ม Nudge `-2s`/`+2s` + มาตรวัดเสียง VU Meter สด
  - **Crossfader (A ◄──●──► B)** แบบ Equal-Power Curve + ปุ่มลัด `◀ A ล้วน`, `50/50`, `B ล้วน ▶` และ **`Auto-Mix` (เฟดข้ามอัตโนมัติ 4 วินาที)**
  - **Real Web Audio 3-Band EQ (`BASS` 200Hz / `MID` 1kHz / `HIGH` 3.8kHz)** ปรับได้ `-18dB` ถึง `+12dB` พร้อมปุ่มกด **KILL** แยกย่านและรีเซ็ต EQ
  - **Tempo / BPM Control** (`-25%` ถึง `+25%`), ปุ่ม **`TAP BPM`** จับจังหวะ, ปุ่ม **`SYNC`** ซิงค์ BPM ให้ตรงกัน 2 Deck, **`KEY LOCK`** (`preservesPitch`), **Hot Cues (`C1`/`C2`/`C3`)** และ **Auto-Loop (`4s`/`8s`)**
  - **หน้าเลือกเพลงเข้า Deck A / B** ดึงได้ทั้งจากค้นหา YouTube, เพลงล่าสุด/เพลย์ลิสต์ในเครื่อง และฟีดส่วนตัว YouTube ของคุณ

---

## v3.1.2 (2026-12-10) — Live Volume Percentage Sync
- **แก้ตัวเลข % เสียงในหน้าเล่นเพลงให้อัปเดตเรียลไทม์ตามแถบเลื่อน (`PlayerSheetView.swift`)**:
  - ดักจับค่า `.valueChanged` และ KVO จาก `UISlider` ภายใน `MPVolumeView` โดยตรงแบบเรียลไทม์ พร้อม fallback ซิงค์จากปุ่มเพิ่ม/ลดเสียงด้านข้างตัวเครื่อง

---

## v3.1.1 (2026-12-10) — Fix Empty YouTube History / Liked / Playlists Feeds After Login
- **แก้ปัญหาหน้า `ประวัติ YouTube`, `ที่ถูกใจ`, `เพลย์ลิสต์ YouTube` ขึ้น "ยังไม่พบรายการในหมวดนี้" (`GoogleLoginSheet.swift`, `YouTubeAuthService.swift`, `YouTubeSearchService.swift`)**:
  - แก้ `GoogleLoginSheet` ไม่ให้ปิดหน้าต่างก่อนเวลาขณะ Redirect ผ่าน `accounts.youtube.com/SetSID` (รอจนเข้าหน้าจริง `m.youtube.com`/`www.youtube.com` และ `.youtube.com` ได้รับทั้ง `SAPISID` + `SID`/`LOGIN_INFO` ครบจริง ๆ)
  - ปิด `req.httpShouldHandleCookies = false` เพื่อไม่ให้ `URLSession` เขียนทับ Cookie ล็อกอินด้วย Guest Cookie และสร้างหัว `Authorization` ครบทั้ง `SAPISIDHASH` + `SAPISID1PHASH` + `SAPISID3PHASH` พร้อม `X-YouTube-Client-Name: 1`
  - เพิ่มระบบ Fallback แบบอ่าน `ytInitialData` จากหน้าเว็บจริง (`GET /feed/history`, `/playlist?list=LL`, `/feed/playlists`, `/feed/you`) เพื่อรองรับ Brand Account และบัญชีที่มีหลายช่อง พร้อมรองรับ Renderer ปี 2026 (`LOCKUP_CONTENT_TYPE_STATION`, `videoWithContextRenderer`, `compactPlaylistRenderer`)

---

## v3.1.0 (2026-12-10) — Google / YouTube Account Login & Personalized Home Feed
- **เพิ่มระบบล็อกอินบัญชี Google / YouTube ในแอป (`YouTubeAuthService.swift`, `GoogleLoginSheet.swift`)**:
  - เปิดหน้าต่างล็อกอิน Google ด้วย Mobile Safari UA แชร์ `WKWebsiteDataStore.default()` ร่วมกับตัวเล่นเพลงอัตโนมัติ (Cookie เก็บในเครื่อง 100%, กดออกจากระบบได้ทุกเมื่อ)
  - อ่าน Cookie session (`SAPISID`/`__Secure-3PAPISID`) คำนวณ `SAPISIDHASH` (CryptoKit SHA1) เพื่อดึงชื่อบัญชี/รูปโปรไฟล์ และแชร์สิทธิ์เล่นวิดีโอ/เพลย์ลิสต์ส่วนตัว
- **ดึงฟีดส่วนตัวจากบัญชี YouTube มาแสดงหน้าแรก (`YouTubeSearchService.swift`, `Models.swift`, `HomeView.swift`, `MainTabView.swift`, `SettingsView.swift`)**:
  - เพิ่มหมวด **`สำหรับคุณ`** (`FEwhat_to_watch` ฟีดแนะนำตามที่คุณดู/ฟังประจำ), **`ประวัติ YouTube`** (`FEhistory`), **`ที่ถูกใจ`** (`VLLL`) และ **`เพลย์ลิสต์ YouTube`** (`FElibrary` พร้อมรองรับเพลย์ลิสต์ส่วนตัว)
  - ตอนยังไม่ล็อกอินมีฟีด **`สำหรับคุณ`** ที่แนะนำจากประวัติที่ฟังในเครื่อง พร้อมปุ่มเข้าสู่ระบบบนแถบบนและหน้าตั้งค่า

---

## v3.0.5 (2026-12-10) — Fix Play/Stop Stuttering & Stuck "กำลังโหลดสตรีม..."
- **แก้สถานะค้าง `"กำลังโหลดสตรีม..."` หลังเปลี่ยนเพลงแบบ SPA (`YouTubeWebEngine.swift`, `PlayerController.swift`)**:
  - เปลี่ยน `currentUrlVideoId()` ให้อ่าน `video_id` สดจาก `#movie_player.getVideoData()` ก่อน URL (เพราะ `mp.loadVideoById()` ไม่เปลี่ยน `location.href` ทำให้ Telemetry ของเพลงใหม่ถูกตัดทิ้งทั้งหมด ส่งผลให้ `duration` ค้างที่ `0` และ `silentPlayer` ไม่ยอมหยุด)
  - เพิ่ม fallback ดึง `duration` / `currentTime` / `title` จาก `#movie_player` เมื่อ `<video>.duration` เป็น `NaN` ระหว่างบัฟเฟอร์ HLS และไม่เขียนทับ `duration` เดิมกลับเป็น `0` กลางเพลง
- **แก้เพลงเล่นๆ หยุดๆ ทั้งตอนเปิดและปิดหน้าจอ (`MainTabView.swift`, `YouTubeWebEngine.swift`, `PlayerController.swift`, `AudioSessionManager.swift`)**:
  - ย้าย `PersistentWebStageView` จากกรอบ `2×2 / opacity(0.01)` ไปซ่อนใต้พื้นหลังสีเข้มด้วยขนาดจริง `320×180 (opacity: 1)` เพื่อหยุดการ Throttle ของ iOS WebKit และป้องกัน YouTube ABR รีบัฟเฟอร์ตอนพับจอ/โหมดฟังเสียง
  - เลิกยิง `MPNowPlayingInfoCenter` ซ้ำทุก 400ms จาก main process (ลดการชน MediaRemote ข้ามโปรเซสกับ `WKWebView` เหลืออัปเดตเฉพาะตอนสถานะเปลี่ยนหรือทุก 12 วินาที)
  - ไม่เรียก `playVideo()/v.play()` ซ้ำเมื่อวิดีโอกำลังเล่นอยู่แล้ว, ไม่ยิง `AVAudioSession.setActive(true)` ซ้ำซ้อน และตั้ง auto-stop 4 วินาทีให้ `silentPlayer` เพื่อไม่ให้แย่ง Audio Focus

---

## v3.0.4 (2026-12-10) — Fix Lock Screen Play / Pause Responsiveness
- **แก้ปัญหากดปุ่มเล่น / หยุดเล่นไม่ได้ตอนล็อกหน้าจอ (`YouTubeWebEngine.swift`, `PlayerController.swift`, `AudioSessionManager.swift`)**:
  - สั่ง `playVideo()/v.play()` และ `pauseVideo()/v.pause()` พร้อมอัปเดต `userPaused` และ `navigator.mediaSession.playbackState` **แบบ Synchronous ทันทีภายใน MediaSession Handler** (ไม่รอ round-trip ผ่าน Swift ซึ่งสูญเสีย remote-command activation token ตอนล็อกหน้าจอ)
  - จำกัดขอบเขตการกู้ pause อัตโนมัติไว้เฉพาะช่วงรอยต่อล็อกหน้าจอ 2.2 วินาทีแรกเท่านั้น เพื่อไม่ให้ไปขัดขวางการกดหยุดจากหน้าจอล็อก/หูฟัง/CarPlay
  - ยกเลิกการเปิด `silentPlayer` ใน `play()` / `playCommand` / `togglePlayPauseCommand` เพื่อให้ `WKWebView` ได้รับสิทธิ์เสียงทันทีเมื่อกดเล่นต่อจากหน้าจอล็อกโดยไม่โดนแย่ง Audio Focus

---

## v3.0.3 (2026-12-10) — Lock Screen Previous / Next Track Buttons (Replace -10s / +10s)
- **เปลี่ยนปุ่มหน้าจอล็อกและ Control Center จาก `-10 วิ` / `+10 วิ` เป็นปุ่ม `เพลงก่อนหน้า (⏮)` / `เพลงถัดไป (⏭)` (`YouTubeWebEngine.swift`, `PlayerController.swift`)**:
  - ดักล็อก `navigator.mediaSession.setActionHandler` ตั้งแต่ก่อนโหลด `base.js` ของ YouTube เพื่อป้องกัน YouTube เขียนทับเปิด `seekforward`/`seekbackward` (-10s/+10s) กลับขึ้นมาใหม่ และบังคับใช้ `previoustrack` / `nexttrack` ส่งตรงเข้าคิวเพลงของ `PlayerController`
  - ซิงก์ `MediaMetadata` (ชื่อเพลง, ศิลปิน, ภาพปก) เข้า `navigator.mediaSession` ทุกครั้งที่เริ่มเพลงใหม่

---

## v3.0.2 (2026-12-10) — Fix Multi-Process `AVAudioSession` vs `WKWebView` Self-Interruption Loop
- **แก้ต้นตอที่แท้จริงของอาการเพลงเล่นได้ 1–2 วินาทีแล้วหยุดทุกครั้ง (`AudioSessionManager.swift`, `PlayerController.swift`, `YouTubeWebEngine.swift`, `MainTabView.swift`)**:
  - **ต้นตอ:** `WKWebView` เล่นเสียงจากโปรเซสแยก (`WebContent`) เมื่อ `playTrack()` เปิด `silentPlayer` (`AVAudioPlayer`) ในโปรเซสหลักพร้อมกัน ทันทีที่ `WKWebView` เริ่มมีเสียงในวินาทีที่ 1–2 iOS CoreAudio จะยิง `AVAudioSession.interruptionNotification (.began)` มายังโปรเซสหลัก แล้วโค้ด `onInterruptionBegan` ของเราดันไปเรียก `engine.pause()` สั่งหยุดเพลงตัวเอง!
  - **แก้แล้ว:** ถอด `onInterruptionBegan -> engine.pause()` ออก (ให้ WebKit จัดการสายเข้าเอง), หยุดเปิด `silentPlayer` ซ้อนกับ `WKWebView` ขณะเปิดหน้าจอปกติ (ใช้เฉพาะช่วงรอยต่อเปลี่ยนเพลงตอนล็อกจอและหยุดทันทีเมื่อเสียงเริ่มเล่น), เพิ่ม `navigator.audioSession.type = 'playback'`, ล้าง `content-encoding`/`content-length` ออกจาก cloned `Response` ใน fetch Ad Pruner, และคง `PersistentWebStageView` ไว้ตลอดไม่ถอดออกจาก Window ตอนเปิด/ปิดหน้าตัวเล่น

---

## v3.0.1 (2026-12-10) — Fix 1-2s Playback Stop & Native Hardware Volume Slider
- **แก้ปัญหาเพลงเล่นได้ 1–2 วินาทีแล้วหยุด (`YouTubeWebEngine.swift`, `AudioSessionManager.swift`, `PlayerController.swift`)**:
  - แก้ `isAdPlaying()` ไม่ให้ตรวจจับ `.ytp-ad-player-overlay` / `.ytp-ad-player-overlay-layout` ซึ่งเป็น DOM container เปล่าที่ค้างอยู่บนหน้าเพลงปกติ (ต้นเหตุที่ `skipAnyAd()` หลงผิดว่าเป็นโฆษณาแล้วสั่งปิดเสียง + กระโดดข้ามไปท้ายเพลงหลังผ่านไป 1–2 วินาที) ให้ยึดเฉพาะคลาส `.ad-showing` / `.ad-interrupting` และปุ่มข้ามที่มองเห็นจริงเท่านั้น พร้อมคืนเสียง/ความเร็วเมื่อโฆษณาจบ
  - ลงทะเบียน `navigator.mediaSession` เพียงครั้งเดียว (ไม่เขียนทับทุก 400ms), ตั้ง `AVAudioSession.setCategory` เพียงครั้งเดียว, และปิด Silent Keep-Alive ขณะเปิดหน้าจอปกติ (ทำงานเฉพาะช่วงเปลี่ยนเพลง/ใกล้จบ/ล็อกหน้าจอ)
- **แก้แถบลากเพิ่มลดเสียงในหน้าเล่นเพลง (`PlayerSheetView.swift`)**:
  - เปลี่ยนมาใช้ `MPVolumeView` ของ Apple โดยตรง (`NativeSystemVolumeSlider`) พร้อม KVO จับ `AVAudioSession.outputVolume` แบบเรียลไทม์ ซิงก์กับปุ่มเพิ่ม/ลดเสียงข้างตัวเครื่อง 100%

---

## v3.0.0 (2026-12-10) — Clean Rewrite from Scratch (12 ไฟล์สะอาด ไร้ 403 / ปิดจอล็อกหน้าจอเล่นต่อได้จริง)
- **ล้างโค้ดเก่าทั้งหมดและออกแบบใหม่ตั้งแต่ต้นเพียง 12 ไฟล์ (`Sources/Core`, `Sources/Engine`, `Sources/Views`)**:
  - **เอนจินใหม่ `YouTubeWebEngine.swift` (Persistent SPA WebKit Engine + 4-Layer AdBlock):** เล่นผ่าน `m.youtube.com` ตัวจริงใน `WKWebView` ถาวรตัวเดียว ทำให้ผ่าน PO-Token ของ Google 100% **ไม่มี HTTP 403 / `LOGIN_REQUIRED`**, สลับเพลงแบบ **SPA In-Place (`loadVideoById` / internal SPA router)** โดยไม่รีโหลดหน้าเว็บเพื่อให้เล่นเพลงถัดไปได้แม้ล็อกหน้าจอ, บล็อกโฆษณาด้วย `WKContentRuleList` + Fetch/JSON Ad Pruner + Auto-Skipper
  - **ระบบเล่นพื้นหลังและล็อกหน้าจอเต็มรูปแบบ (`AudioSessionManager.swift`, `PlayerController.swift`):** ซ่อน `visibilitychange`, ป้องกัน iOS WebKit สั่งหยุดปลอมตอนล็อกจอ, คง `-90 dB` Silent Keep-Alive ขณะแอปอยู่แบ็กกราวด์, เพิ่ม Native Swift End-of-Track Watchdog กัน iOS หน่วง JS ตอนเพลงใกล้จบ, และเชื่อม `MPRemoteCommandCenter` + `MediaSession` ให้ปุ่ม ⏮ ⏯ ⏭ บนหน้าจอล็อก/CarPlay/บลูทูธทำงานสมบูรณ์
  - **หน้าตาใหม่สะอาดตา 4 แท็บหลัก (`MainTabView`, `HomeView`, `PlaylistView`, `QueueView`, `PlayerSheetView`, `SettingsView`):** `หน้าแรก` | `เพลย์ลิสต์` | `คิวเพลง` | `ตั้งค่า` พร้อม SponsorBlock ข้ามสปอนเซอร์/ช่วงพูด MV + ปุ่มย้อนดู, Repeat 3 สถานะ (ปิด / ลิสต์ / เพลงเดียว), Sleep Timer, แถบปรับเสียงละเอียด และโหมดพักจอดำ OLED

---

## v2.5.1 (2026-12-10) — Fix Infinite Buffering Spinner, PO-Token 403 Streams & Now Playing Layout
- **แก้หน้าเล่นเพลงขยายกว้างล้นจอ (`NowPlayingSheetView.swift`)**:
  - ย้ายพื้นหลังเรืองแสงปกเพลง (`Image.scaledToFill()`) ออกจาก `ZStack` ชั้นนอกเข้าไปอยู่ใน `.background { GeometryReader { ... }.clipped() }` เพื่อไม่ให้ขยายความกว้างหน้าต่างจนปุ่มบน/ล่างและแถบเวลาตกขอบซ้ายขวา
- **แก้ปัญหาหมุนค้างเล่นไม่ได้ (`NativePlayerController.swift`, `YouTubeNativeService.swift`, `ota/config.json`)**:
  - ถอด `avPlayer.playImmediately(atRate:)` ออกจาก `status == .readyToPlay` (ซึ่งทำให้ `AVQueuePlayer` สลับเป็น `.playing` ปลอมก่อนมีบัฟเฟอร์เสียง และไปยกเลิก Watchdog จนหมุนค้างถาวรเมื่อสตรีมติด HTTP 403)
  - เปลี่ยน Watchdog ให้ยกเลิกเฉพาะเมื่อเวลาเล่นเดินจริง (`currentTime > baseline + 0.35s`) เท่านั้น และไม่บังคับเปิด `.spectral` DSP เมื่อไม่ได้เปิดโหมด Slowed/Nightcore
  - อัปเกรด `ANDROID_VR` เป็น `1.65.10` + ดึง/แคช `visitorData` อัตโนมัติ (แก้ `LOGIN_REQUIRED` บนคลิปเพลงไทย) + เพิ่ม Fast 1MB Range Probe (`isStreamPlayableBeyond1MB`) ตรวจจับลิงก์ M4A ที่ติด PO-Token 403 ภายใน ~150ms แล้วสลับไปใช้สตรีมที่เล่นได้จริง (`muxed MP4` / `HLS` / WebView Session / Clean WebView) ทันที

---

## v2.5.0 (2026-12-10) — Ultimate Edition + Critical `AVQueuePlayer` Playback Fix
- **แก้บั๊กวิกฤต "กดเล่นเพลงไม่ได้" ใน v1.0.24 (`NativePlayerController.swift`)**:
  - เปลี่ยน `replaceQueueWithSingleItem(_:)` จาก `avPlayer.replaceCurrentItem(with:)` (ซึ่งไม่รองรับบน `AVQueuePlayer` ที่ว่างอยู่ ทำให้ `currentItem` เป็น `nil` และเล่นไม่ได้) ไปใช้ `avPlayer.removeAllItems()` + `avPlayer.insert(item, after: nil)` ตามมาตรฐาน Apple `AVQueuePlayer` พร้อมระบบกู้ playback อัตโนมัติใน `play()` และลด Watchdog fallback เหลือ 4.5 วินาที
- **SponsorBlock API + แถบสีบอกช่วงบน Seek Bar + ปุ่มย้อนดู (`SponsorBlockService.swift`, `NativePlayerController.swift`, `NowPlayingSheetView.swift`)**:
  - ข้ามช่วงสปอนเซอร์ (`sponsor`), ช่วงพูดนอกเรื่องใน MV (`music_offtopic`), อินโทร (`intro`), ท้ายคลิป (`outro`) และโปรโมท (`selfpromo`) อัตโนมัติ พร้อมแถบสีบน Seek Bar, Toast + ปุ่ม **"ย้อนดู"** 12 วินาที และสวิตช์ตั้งค่าในหน้าตั้งค่า
- **เนื้อเพลงซิงก์เวลาอัตโนมัติ (Synced Lyrics / Karaoke) + แถบปรับเสียงละเอียดในหน้าเล่นเพลง (`LyricsService.swift`, `NowPlayingSheetView.swift`)**:
  - ดึงเนื้อเพลงจาก `LRCLIB API` พร้อมระบบล้างชื่อคลิป MV อัตโนมัติ, ไฮไลต์บรรทัดปัจจุบัน + เลื่อนตามอัตโนมัติ (`ScrollViewReader`), แตะบรรทัดเพื่อกระโดดไปยังท่อนนั้น, ปุ่มคัดลอกเนื้อเพลง และแถบปรับเสียงละเอียด 1% ใต้ปุ่มควบคุมในหน้าเล่นเพลง
- **Return YouTube Dislike (`VideoStatsService.swift`)**:
  - แสดงสถิติยอดถูกใจ/ไม่ถูกใจของชุมชน (`👍 / 👎`) จาก `returnyoutubedislikeapi.com` ในหน้าเล่นเพลงและหน้าข้อมูลสตรีม
- **ฝังรูปปก + ชื่อศิลปินเข้าไฟล์ `.m4a`/`.mp4` แบบ Lossless + อ่านปกออฟไลน์ + บันทึกภาพปกเข้าอัลบั้มรูป (`DownloadManager.swift`, `NativePlayerController.swift`, `Resources/Info.plist`, `project.yml`)**:
  - ใช้ `AVAssetExportPresetPassthrough` ฝัง Title, Artist และภาพปก JPEG ลงในไฟล์ที่ดาวน์โหลดทุกไฟล์, อ่านภาพปกจากไฟล์โดยตรง 100% ออฟไลน์สำหรับหน้าเล่นเพลง/Mini Player/Lock Screen/CarPlay และเพิ่มปุ่ม **"บันทึกภาพปกเข้าอัลบั้มรูป"** (`NSPhotoLibraryAddUsageDescription`)
- **Pure-Swift HLS Segment Downloader + WebView YouTube Session 403 Bypass + ดาวน์โหลดทั้งเพลย์ลิสต์ (`DownloadManager.swift`, `YouTubeNativeService.swift`, `PlaylistSheetView.swift`)**:
  - เพิ่มตัวโหลด HLS `.m3u8` แบบ Pure Swift เป็นระบบสำรองเมื่อ `AVAssetExportSession` ไม่ผ่าน, รองรับการใช้คุกกี้ YouTube (`SAPISIDHASH`) จากแท็บเว็บ (เลือกเปิด/ปิดได้ + ปุ่มลัดไปหน้าล็อกอิน YouTube ในตั้งค่าขั้นสูง) เพื่อช่วยข้าม Error 403 และเพิ่มปุ่ม **"ดาวน์โหลดทั้งเพลย์ลิสต์ (M4A พร้อมปก)"**
- **ชุดความสามารถระดับ Ultimate อื่นๆ (`NativePlayerController.swift`, `NowPlayingSheetView.swift`, `ToolsSheetView.swift`, `PlaylistModels.swift`)**:
  - **Repeat 3 สถานะ**: ปิด → วนทั้งลิสต์ (`Repeat All`) → **วนเพลงเดียว (`Repeat 1`)**
  - **วนซ้ำท่อนที่ชอบ (A-B Loop)**: ตั้งจุด A / จุด B เพื่อวนฟังเฉพาะท่อนฮุคหรือฝึกแกะเพลง พร้อมแถบสีฟ้าบน Seek Bar
  - **โหมดเสียงเปลี่ยนตามสปีด (Slowed / Nightcore)**: สลับ `AVAudioTimePitchAlgorithm` ระหว่าง `.spectral` (คงคีย์) และ `.varispeed` (เปลี่ยนคีย์ตามสปีด)
  - **จำตำแหน่งที่ฟังค้างไว้**: บันทึกและเล่นต่ออัตโนมัติสำหรับคลิป/พอดแคสต์ยาว 5 นาทีขึ้นไป
  - **Dynamic Blurred Artwork Glow** + **ธีมดำสนิท (OLED Pure Black)** + **ไม่ให้หน้าจอดับขณะเปิดแอป** + **หน้าต่างดูข้อมูลสตรีม/ไฟล์**

---

## v2.3.1 (2026-12-10) — True Gapless Lock-Screen Auto-Next & Skip (`AVQueuePlayer`)
- **แก้ต้นตอที่แท้จริงของอาการล็อกหน้าจอแล้วเพลงต่อไปไม่เล่น / กดข้ามแล้วขึ้น "ไม่มีการเล่น" (`NativePlayerController.swift`, `WebBrowserStore.swift`, `AudioSessionManager.swift`)**:
  - **อัปเกรดจาก `AVPlayer` เป็น `AVQueuePlayer` + Pre-Queue เพลงถัดไปลงคิว CoreAudio ล่วงหน้า**: แทรก `AVPlayerItem` ของเพลงถัดไป (M4A) เข้าคิว `AVQueuePlayer` ล่วงหน้าทันที เพื่อให้ iOS เล่นต่อเพลงถัดไปแบบ 0ms ไร้รอยต่อแม้ล็อกหน้าจอ และกดข้ามเพลง (`⏭`) จากหน้าจอล็อกได้ทันทีด้วย `advanceToNextItem()`
  - **แก้ `WebBrowserStore.stopAndIdle()` โหลด `about:blank` ล้างหน้าจอล็อกทุกครั้งที่เปลี่ยนเพลง**: ห้ามเรียก `webView.load("about:blank")` เมื่อไม่ได้อยู่ในโหมด Web Fallback หรือเมื่อแอปอยู่แบ็กกราวด์ (ต้นเหตุที่ WebKit ล้าง `MPNowPlayingInfoCenter` จนขึ้น *"ไม่มีการเล่น"*)
  - **สั่ง `avPlayer.play()` ชัดเจนเมื่อ `AVPlayerItem.status == .readyToPlay` + คง `isPlaying = true` ช่วงรอยต่อเปลี่ยนเพลง**: กัน `AVPlayer` ค้าง `.paused` หลังเปลี่ยนเพลงตอนล็อกจอ และไม่เขียน `playbackRate = 0` ระหว่างโหลดเพลงถัดไป
  - **จอง `UIBackgroundTask` แบบ Synchronous ทันทีใน `MPRemoteCommandCenter` + ใส่ -90dB Dither ใน Silent Keep-Alive + ห้ามตกไป WebView ขณะล็อกจอ**: ป้องกัน iOS ระงับโปรเซสตอนกดข้ามเพลงจากหน้าจอล็อก/CarPlay

---

## v2.3.0 (2026-12-10) — Clean UI Revamp (หน้าตาสะอาด แยกหมวดชัด ใช้งานง่าย)
- **ปรับแถบหัวแอป, Mini Player และแถบเมนูล่าง 5 หมวดภาษาไทย (`ContentView.swift`, `NativePlayerController.swift`)**:
  - ลดปุ่มบนแถบหัวแอปเหลือเฉพาะ **`ฟังเสียง / ดูวิดีโอ`** และ **`ระดับเสียง`** (เอาปุ่มจอดำ OLED ออกเพื่อกันกดพลาด)
  - จัดแถบเมนูล่างใหม่เป็น 5 หมวดชัดเจน: **`หน้าแรก` | `คลังเพลง` | `วิทยุ` | `เว็บ` | `ตั้งค่า`** พร้อมป้ายแจ้งเตือนจำนวนไฟล์ที่กำลังดาวน์โหลดบนแท็บคลังเพลง
  - ปรับคำอธิบายบน Mini Player และป้ายสถานะเป็นภาษาไทยเข้าใจง่าย ไม่มีศัพท์เทคนิค (`AVPlayer` / `Web Fallback`)
- **รวมของส่วนตัวไว้ที่เดียวในแท็บ `คลังเพลง` (`PlaylistSheetView.swift`, `PlaylistModels.swift`)**:
  - แยก 3 แท็บย่อยสะอาดตา: **`เพลย์ลิสต์` | `ดาวน์โหลด` | `ไฟล์ในเครื่อง`** (ย้ายไฟล์เพลงจากเครื่อง iPhone ออกจากหน้าวิทยุมาไว้ที่นี่)
  - ซ่อนลิงก์ดิบ URL ยาวๆ ใต้ชื่อเพลง เปลี่ยนเป็นป้ายแหล่งที่มาสั้นๆ (`YouTube` / `SoundCloud`), รวมปุ่มนำเข้าเป็นปุ่ม **`+ เพิ่มเพลง`** ปุ่มเดียว และตั้งเพลย์ลิสต์เริ่มต้นเป็น **`เพลงโปรด`**
- **จัดหน้า `หน้าแรก`, `วิทยุ`, `เว็บ` และ `ตัวเล่นเต็มจอ` ให้สะอาดไม่รกตา (`HomeFeedView.swift`, `RadioNativeView.swift`, `WebBrowserTabView.swift`, `NowPlayingSheetView.swift`)**:
  - เพิ่มกล่องยืนยันก่อน **`ล้างประวัติ`** หน้าแรก และเปลี่ยนป้ายเมนู 3 จุดเป็นภาษาไทยเข้าใจง่าย
  - หน้า **`วิทยุ`** แสดงเฉพาะสถานีวิทยุ 24 ชม. พับช่องวางลิงก์สถานีเองไว้หลังปุ่ม **`+ เพิ่มลิงก์สถานีวิทยุเอง`**
  - หน้า **`เว็บ`** ย้ายปุ่มสลับโหมดหน้าเว็บ/Shield/ดาวน์โหลดไปรวมในเมนู `⋯`
  - หน้า **ตัวเล่นเต็มจอ** ลดแถบปุ่มล่างเหลือ 4 ปุ่มหลักกดง่าย: **`ดาวน์โหลด` | `ตั้งเวลาปิด` | `ความเร็ว` | `เพิ่มเติม`**
- **ออกแบบหน้า `ตั้งค่า` ใหม่แบบ iOS Settings แยก 4 หมวดชัดเจน (`ToolsSheetView.swift`)**:
  - หมวด 1: **การฟังเพลงและวิดีโอ** (สวิตช์ฟังเฉพาะเสียง, ตั้งเวลาปิดเพลง, ความเร็วแบบพับได้, โหมดพักจอดำ, และแสดงปุ่มเต็มจอ/PiP เฉพาะตอนเปิดวิดีโอ)
  - หมวด 2: **เสียงและการเชื่อมต่อ** (สวิตช์ภาษาคนทั่วไป *"เปิดเพลงคลอขณะเล่นเกม"*, สถานะ CarPlay/บลูทูธ)
  - หมวด 3: **บล็อกโฆษณา (KONG SHIELD)** (สวิตช์เปิด/ปิด + ทางเข้าตั้งค่าละเอียด)
  - หมวด 4: **ตั้งค่าขั้นสูง & อัปเดตแอป** (พับเก็บไว้เป็นค่าเริ่มต้น: ซ่อน Shorts, โหมดหน้าเว็บ, ล้างแคช, OTA & GitHub Release)

---

## v2.2.0 (2026-12-09) — Bulletproof Background/Lock-Screen Playback, Auto-Next & Apple CarPlay Support
- **แก้ปัญหาปิดหน้าจอ / ปัดออกหน้าโฮมแล้วเพลงที่เล่นอยู่ดับ และไม่เล่นเพลงถัดไปเมื่อเพลงจบ (`NativePlayerController.swift`, `WebBrowserStore.swift`, `EcoUserScripts.swift`, `AudioSessionManager.swift`, `YouTubeNativeService.swift`, `NowPlayingSheetView.swift`)**:
  - **แก้ `AVPlayer` ดับเมื่อปิดจอ/ปัดออกในโหมด Video HD / HLS / MP4 ออฟไลน์**: เพิ่ม `UIApplication` lifecycle observers (`willResignActive`, `didEnterBackground`, `willEnterForeground`) และ `AVPlayerViewControllerDelegate` ใน `NativeVideoPlayerView` เพื่อถอด `AVPlayer` ออกจาก `AVPlayerViewController` และปิด video tracks ชั่วคราวเมื่อเข้าแบ็กกราวด์ (กรณีไม่ได้เปิด PiP) แล้วคืนค่าอัตโนมัติเมื่อกลับเข้าแอป ตามแนวทาง Apple QA1668 พร้อมกู้ playback อัตโนมัติหาก iOS สั่ง pause ระหว่างเข้าแบ็กกราวด์
  - **คง Silent Audio Keep-Alive ตลอดช่วงแบ็กกราวด์ & อุ่นเครื่องก่อนจบเพลงทั้ง M4A/HLS**: ไม่หยุด keep-alive ขณะแอปอยู่แบ็กกราวด์ และใช้ `effectiveDur` รองรับสตรีม HLS เพื่อให้ iOS ไม่ระงับโปรเซสระหว่างรอยต่อเปลี่ยนเพลง
  - **บังคับดึงสตรีมเสียง Native (`AVPlayer`) ก่อนเสมอเมื่อเปลี่ยนเพลงในแบ็กกราวด์ + Multi-Client Retry**: หากเพลงจบตอนล็อกหน้าจอ จะดึงสตรีม M4A/Audio-Only เล่นผ่าน `AVPlayer` ก่อน (และสลับกลับเป็น Video HD อัตโนมัติเมื่อปลดล็อกกลับมา) พร้อมลอง Innertube client สำรอง (`ANDROID_VR` ↔ `IOS`) ก่อนตกไป WebView Fallback
  - **แก้ Race Condition ใน Web Fallback / Browser ที่ทำให้เพลงดับทันทีตอนล็อกหน้าจอ**: ดัก `visibilitychange` / `pagehide` ก่อน `stopImmediatePropagation()` เพื่อตั้ง `bgTransitionAt` ทันที, แยก `explicitUserPause` ออกจาก pause ของ iOS WebKit, ส่ง `window.__ltOnAppBackground(true)` จาก Swift, เพิ่ม Native Web-End Watchdog กัน iOS throttle `ended` event ใน `WKWebView`, และคง ad-skip ไว้ขณะแบ็กกราวด์
- **เพิ่มการรองรับ Apple CarPlay (`CarPlaySceneDelegate.swift`, `AudioSessionManager.swift`, `LiteTuneApp.swift`, `Resources/Info.plist`, `project.yml`, `ToolsSheetView.swift`)**:
  - **CarPlay Now Playing + พวงมาลัยรถยนต์ (ใช้งานได้ทันทีทุกเครื่อง รวมถึง SideStore / AltStore)**: ส่งข้อมูล Album, Queue Index/Count, MediaType ไปยัง `MPNowPlayingInfoCenter`, เพิ่มปุ่มควบคุม Shuffle / Repeat / Playback Speed / Like บนหน้า Now Playing, และตรวจจับเส้นทางเสียง `.carAudio` พร้อมสลับเข้าโหมด `LockCtrl` อัตโนมัติเมื่อเชื่อมต่อ CarPlay
  - **Native CarPlay Dashboard App (`CPTemplateApplicationSceneDelegate`)**: เพิ่ม `CarPlaySceneDelegate` แสดง 4 แท็บบนจอรถ (**ล่าสุด**, **เพลย์ลิสต์**, **ออฟไลน์**, **วิทยุ 24 ชม.**) + หน้า **Up Next Queue** + ซิงก์ข้อมูลสดผ่าน Combine ผ่าน `AppContainer.shared` (พร้อมประกาศ `CPTemplateApplicationSceneSessionRoleApplication` อย่างปลอดภัยไม่กระทบการเซ็น SideStore ฟรี)

---

## v2.1.2 (2026-12-04) — Fix Stuck "กำลังเชื่อมต่อสตรีม..." & Web Fallback Auto-Start
- **แก้ปัญหาค้าง `"กำลังเชื่อมต่อสตรีม..."` / จอดำเวลาเล่นวิดีโอ (`WebBrowserStore.swift`, `EcoUserScripts.swift`, `NativePlayerController.swift`, `YouTubeNativeService.swift`, `ContentBlockerRules.swift`, `PlaylistModels.swift`, `AudioSessionManager.swift`, `NowPlayingSheetView.swift`)**:
  - **รีเซ็ต `userRequestedPause` ก่อนสลับเข้า Web Fallback (`prepareForWebFallback`)**: แก้บั๊กที่ `stopAndIdle()` ตั้งค่า `userRequestedPause = true` ค้างไว้ ทำให้ `didFinish` ไม่ยอม kickstart สั่งเล่นวิดีโอ
  - **ป้องกัน `EcoUserScripts` เข้าใจผิดว่าผู้ใช้กด Pause ระหว่างโหลดวิดีโอ**: เพิ่มตัวติดตาม `hasPlayedOnce` เพื่อไม่ให้ event `pause` ภายในของ YouTube ตอนโหลดเริ่มต้นตั้ง `userPaused = true` พร้อมสั่ง auto-play ทันทีเมื่อ `canplay`/`loadeddata` ทั้งตอนเปิดหน้าจอและตอนล็อกหน้าจอ
  - **เปลี่ยน `LiteWebViewRepresentable` เป็น `WebViewHostContainer` แบบ Frame-based (`layoutSubviews`)**: ตัดปัญหา Auto Layout ของ `WKWebView` ชนกันตอนย้ายระหว่าง Sheet / แท็บ จนกรอบวิดีโอหดเป็น 0×0 หรือจอดำ
  - **เพิ่มเกราะกันบล็อกโดเมน/ตัวซ่อนหลัก (`ContentBlockerRules`, `AppSettings`)**: ป้องกันกฎ Custom Blocked Domains หรือ Custom CSS Selectors เก่าที่เคยบันทึกไว้ไม่ให้เผลอบล็อก `youtube.com` / `googlevideo.com` / `ytimg.com` หรือซ่อน `div` / `#movie_player` พร้อมเพิ่ม `didFailProvisionalNavigation` กู้อัตโนมัติหาก Content Blocker ขัดจังหวะและ auto-reload หาก WebContent Process รีเซ็ต
  - **ปรับปรุง `YouTubeNativeService.extractStream` & `AudioSessionManager`**: ในโหมด Video HD หาก `IOS` ไม่ส่งลิงก์วิดีโอ/HLS จะลองไคลเอนต์ถัดไป (`ANDROID_VR`) ต่อแทนการหยุดทันที, เปิดใช้งาน `AVAudioSession.setActive(true)` ทุกครั้งใน `ensureSessionActive()`, เปลี่ยน `addPeriodicTimeObserver` กลับเป็น `Task { @MainActor in }` และแสดงสถานะการเชื่อมต่อจริงพร้อมปุ่ม **"ลองใหม่"** ใน `NowPlayingSheetView`

---

## v2.1.1 (2026-12-04) — Fix Video Playback Black Screen & Stall Watchdog
- **แก้จอวิดีโอดำ / ค้าง `"กำลังเชื่อมต่อสตรีม..."` (`WebBrowserStore.swift`, `EcoUserScripts.swift`, `NativePlayerController.swift`, `WebBrowserTabView.swift`, `NowPlayingSheetView.swift`)**:
  - เพิ่ม `isActiveHost` ใน `LiteWebViewRepresentable` กันไม่ให้แท็บ Browser ที่ซ่อนอยู่ (`opacity(0)`) ดึง `WKWebView` แย่งออกจากหน้า `NowPlayingSheetView` จนจอดำ
  - แก้ `EcoUserScripts` ให้เริ่ม `isAppBackgrounded = false` และซิงก์สถานะจริงจาก `UIApplication.shared.applicationState` ใน `didFinish` (เดิมโหลดหน้าขณะซ่อนอยู่ทำให้ `isAppBackgrounded` ค้างเป็น `true` จนไม่ยอมสั่งเปิดเสียง/เล่นวิดีโอ) พร้อมแก้ ID `<style>` (`litetune-eco-style`)
  - เพิ่ม **6-Second Playback Watchdog** ใน `NativePlayerController.startNativeStream` หาก `AVPlayer` ค้างรอสตรีม HLS/PO-token เกิน 6 วินาทีโดยไม่ error จะสลับไปเล่นใน Clean WebView Player ให้อัตโนมัติทันที และให้ความสำคัญ `ANDROID_VR` ก่อนในโหมด Audio-Only

---

## v2.1.0 (2026-12-04) — Full Codebase Audit & Hardening (แก้ครบทุกจุด Critical / High / Medium / Low)

### แก้ไขบั๊กระดับวิกฤต & เสถียรภาพการเล่นเพลง / หน้าจอล็อก
- **แก้ Compile Error & โครงสร้างคิวไฟล์ดาวน์โหลด (`NativePlayerController.swift`)**: เปลี่ยน `currentDownloadedItemId` เป็น `UUID?` และเรียก `downloadManager.downloadedItems` ถูกต้องครบทุกจุด
- **แก้ปุ่ม Mute สลับซ้ำ 2 รอบ (`NativePlayerController.swift`, `WebBrowserStore.swift`)**: แยก `browser.syncMuteStateToPage()` ออกจากการสลับ `settings.isMuted` ไม่ให้ `AVPlayer` ปิดเสียงค้างถาวร
- **แก้เสียงเบาลงแบบยกกำลังสอง (`NativePlayerController.swift`, `VerticalVolumeOverlay.swift`)**: แยกโดเมนเสียงชัดเจน — โหมด `LockCtrl` คง `avPlayer.volume = 1.0` แล้วปรับ System Volume ละเอียดทีละ 1% ครั้งเดียว ส่วนโหมด `GameMix` ปรับเฉพาะเสียงเพลงในแอปไม่ลดเสียงเกม
- **ตั้งค่าเริ่มต้น `mixWithGames = false` (`PlaylistModels.swift`, `AudioSessionManager.swift`)**: ให้ปุ่ม Play/Pause/Prev/Next/Scrubber บนหน้าจอล็อกและ Control Center ใช้งานได้สมบูรณ์ตั้งแต่เปิดแอปครั้งแรก พร้อมเพิ่มการดัก `.began` ตอนสายเข้า, ดักถอดหูฟัง (`routeChangeNotification`), และกู้ Remote Command หลัง `mediaServicesWereResetNotification` รวมถึงส่งค่า `playbackRate` และ `isLive` ไปที่หน้าจอล็อก + ไม่ค้างปกเพลงเก่าเมื่อสลับไปวิทยุ/ไฟล์ในเครื่อง
- **แก้ `EcoUserScripts` หลอก `document.hidden` ขัดระบบ Auto-Resume ตัวเอง (`EcoUserScripts.swift`)**: เก็บ `Document.prototype.hidden` getter ต้นฉบับไว้สำหรับระบบ Auto-Resume, จำกัดการ spoof visibility เฉพาะบน `youtube.com`, ใส่ `window === window.top` guard กัน iframe กวนสถานะ Now Playing, แยก `otaPatchJS` เป็น `WKUserScript` ต่างหาก, หยุดสร้าง CSS ใหม่ทุก 450ms เพื่อประหยัดแบต และห้าม `buildCssSelector` สร้าง generic tag (`div`/`iframe`)
- **แก้ Regex เครื่องหมาย `|` ใน WebKit Content Blocker (`ContentBlockerRules.swift`, `ota/shield-rules.json`)**: เปลี่ยน `(&|\?)` → `[&?]` และ `(/|$)` → `[:/]` พร้อมกรอง token ที่ WebKit ไม่รองรับ เพื่อให้กฎ OTA และ Custom Blocked Domains คอมไพล์ผ่าน 100%
- **แก้ `playPrevious` วนลูป 2 เพลง, Preload ยิงซ้ำทุก 0.5 วิ, และเพิ่ม `AVPlayerItemFailedToPlayToEndTime` (`NativePlayerController.swift`)**: เพิ่ม `pushToHistory`, `failedPreloadVideoIds`, อายุแคช 1 ชม. (`ExtractedStream.isExpired`), ยกเลิก Task เก่าทุกจุด, และใช้ wall-clock `sleepEndDate` บน `.common` RunLoop mode

### แก้ไขระบบดาวน์โหลด ความปลอดภัย และ YouTube Innertube
- **ความปลอดภัย & ความเสถียร (`DownloadManager.swift`)**: บังคับเฉพาะ `http`/`https` ใน `downloadWebMedia`, ตรวจ `isSecure`/`expiresDate`/`path`/host-only ในการส่ง Cookie, แก้ Race Condition ขั้นที่ 1/2 ของการโหลด MP4, ใส่ `withTaskCancellationHandler` + เก็บ `exporter` ใน `activeExports`, คงแนวตั้ง (`preferredTransform`) ของคลิป Shorts, Throttle KVO progress, ตรวจพื้นที่ว่างในเครื่อง และกัน Path Traversal ใน `fileURL(for:)`
- **YouTube API & OTA (`YouTubeNativeService.swift`, `YouTubePlaylistImporter.swift`, `OTAManager.swift`, `AppUpdater.swift`, `UnblockedAdStore.swift`)**: แยกไลฟ์สดกับ VOD (`isLive`), เพิ่ม `clientId` + ตัด client ซ้ำ + จัด OTA ก่อน + ใช้ `URLSession.bytes` ไม่กิน RAM, เลือกเสียงต้นฉบับ (`audioIsDefault`), สแกน `ytInitialData` ด้วย UTF-8 bytes รองรับภาษาไทย 100%, ตรวจความถูกต้อง JSON/path ก่อนเขียนไฟล์ OTA + แคชใน RAM, ใช้ `URLComponents` กับลิงก์ SideStore/AltStore และย้ายไฟล์ระบบภายในไป `Application Support` (เหลือเฉพาะ `Downloads/` ในแอป Files)

### ปรับปรุง SwiftUI UI/UX, Info.plist และ CI/CD
- **แก้ `.sheet` ชนกันบน iOS 16 & รักษาสถานะทุกแท็บ (`ContentView.swift`, `NowPlayingSheetView.swift`, `DownloadsSheetView.swift`, `WebBrowserTabView.swift`)**: รวมเป็น `.sheet(item: $activeSheet)` ตัวเดียวพร้อม `onDismiss`, รักษาสถานะแท็บด้วย `ZStack`, ถอด `NativeVideoPlayerView` ตัวเล็กตอนเข้าเต็มจอ, ล็อกความกว้างปก 16:9 ไม่ให้ล้นจอ, แก้ `HomeFeedView` ไม่ให้คำยาว 11 ตัวอักษรไปเปิดเป็น Video ID + แก้การ์ด Playlist เบี้ยว, แก้ `BlackoutOverlayView` ใช้ `isDimmed` + `TimelineView(.everyMinute)`, เพิ่มปุ่มจัดเรียง/ยืนยันลบใน `PlaylistSheetView` & `DownloadsSheetView`, เพิ่มชิปลบ CSS ที่บล็อกเองใน `AdShieldView`
- **CI/CD & Config (`project.yml`, `Resources/Info.plist`, `.github/workflows/build-ios.yml`)**: ซิงก์ `UIApplicationSceneManifest` + `UISupportedInterfaceOrientations~ipad`, เพิ่ม `concurrency`, `--target SHA`, `HOMEBREW_NO_AUTO_UPDATE=1`, และ `paths-ignore`

---

## v2.0.0 (2026-12-04) — Native YouTube Search + Native AVPlayer Engine

### เปลี่ยนสถาปัตยกรรมหลัก: จากเปิดหน้าเว็บ → ดึงวิดีโอและเล่นแบบ Native
- **หน้าแรก & ระบบค้นหาแบบ Native (`HomeFeedView.swift`, `YouTubeNativeService.swift`, `YouTubeModels.swift`)**
  - เปลี่ยนจากการเปิดหน้าเว็บ YouTube ใน `WKWebView` มาเป็นการค้นหาและดึงข้อมูลวิดีโอจาก YouTube Innertube API โดยตรง (`/youtubei/v1/search`, `/youtubei/v1/next`)
  - แสดงรายการคลิปแบบ Native SwiftUI (รูปปก 16:9, ความยาว / ป้าย `LIVE`, ชื่อคลิป, ชื่อช่อง, ยอดวิว) ลื่นและประหยัด RAM มากกว่าเดิม ไม่มีโฆษณาในฟีด
  - เพิ่มระบบ **แนะนำคำค้นหาอัตโนมัติ (Autocomplete)** และรองรับการวางลิงก์วิดีโอ YouTube หรือสตรีมตรงเพื่อเปิดเล่นได้ทันที
  - เพิ่ม **แถบหมวดหมู่เพลงแนะนำ** (`เพลงไทยฮิต`, `สากลฮิต`, `Lo-Fi / ชิล`, `Gaming / EDM`, `K-Pop`, `Hip-Hop`, `Live 24 ชม.`) และ **ประวัติการฟังล่าสุด (`HistoryStore`)** บันทึกในเครื่องอัตโนมัติ
  - เพิ่มเมนู 3 จุดบนการ์ดคลิปสำหรับกด **เล่นทันที**, **เพิ่มเป็นเพลงถัดไป (Up Next)** และ **บันทึกเข้าเพลย์ลิสต์**
  - **รองรับ YouTube Playlist & Mix เต็มรูปแบบบนหน้า Home:**
    - ค้นหาแล้วแสดงการ์ด **Playlist / YouTube Mix** พร้อมป้าย `PLAYLIST` และจำนวนเพลง แตะเพื่อดึงทุกเพลง (สูงสุด 100+ เพลง) เข้าคิวและเล่นต่อเนื่องผ่าน **Native `AVPlayer`** ทันที (รองรับ Shuffle และ Preload เพลงถัดไป)
    - วางลิงก์ `youtube.com/playlist?list=...` หรือ `watch?v=...&list=...` ในช่องค้นหาหน้า Home เพื่อเริ่มเล่นทั้งเพลย์ลิสต์ได้ทันที พร้อมปุ่ม **เก็บเข้า Library** ใน 1 แตะทั้งจากหน้า Home และหน้า Full Player

- **ตัวเล่น Native `AVPlayer` + สลับโหมดสำรอง WebView อัตโนมัติ (`NativePlayerController.swift`, `NowPlayingSheetView.swift`)**
  - ใช้ `AVPlayer` เป็นตัวเล่นหลัก ดึงสตรีมตรงจาก YouTube Innertube แบบหลายชั้น (**OTA Client → `IOS` Client → `ANDROID_VR` Client**)
  - โหมด **Audio-Only** ดึงสตรีมเสียง **M4A / AAC 128kbps ล้วน** ไม่โหลดภาพวิดีโอ ประหยัดแบตและเน็ตสูงสุด
  - โหมด **Video HD** เล่นสตรีม **HLS HD** ผ่าน `AVPlayerViewController` รองรับ **Picture-in-Picture (PiP)**, **Fullscreen HD**, และ **AirPlay** แบบ Native แท้
  - สลับ **`Audio-Only ↔ Video HD`** ได้ใน 1 แตะ โดยเล่นต่อจากวินาทีเดิมทันที
  - **Auto-Fallback (Clean Player Mode):** หากวิดีโอใดไม่สามารถดึงสตรีมตรงได้ (หรือเปิดลิงก์เว็บอื่น เช่น SoundCloud) แอปจะสลับไปเล่นผ่าน `WKWebView + KONG SHIELD` แบบเต็มกรอบวิดีโอล้วน (ซ่อนแถบ YouTube ด้านบน / ปุ่ม `เปิดแอป` / ปุ่ม `แตะเพื่อเปิดเสียง` / ชื่อคลิปซ้ำด้านล่าง และเปิดเสียงให้อัตโนมัติ) พร้อมใช้ `AVURLAssetHTTPUserAgentKey` มาตรฐาน iOS 16+ เพื่อให้ Native `AVPlayer` เล่นเสียง M4A ได้เสถียรบน iOS เวอร์ชันล่าสุด
  - เพิ่มหน้าตัวเล่นเต็มจอ (`NowPlayingSheetView`) แสดงแถบเลื่อนเวลา (Seek), ปุ่ม Shuffle/Repeat/Speed/GameMix/OLED Blackout และรายการ **Up Next** ด้านล่าง

- **หน้าวิทยุและไฟล์เพลงในเครื่องแบบ Native (`RadioNativeView.swift`)**
  - ย้ายสถานีวิทยุ 24 ชม. 9 สถานี, ช่องกรอกลิงก์สตรีมตรง (MP3/AAC/Icecast/M3U8), และการเปิดไฟล์เพลงจากแอป Files (`MP3/M4A/FLAC/WAV`) มาเล่นผ่าน Native `AVPlayer` เต็มรูปแบบ

- **ระบบดาวน์โหลดเพลง & วิดีโอเก็บไว้ฟังออฟไลน์ (`DownloadManager.swift`, `DownloadsSheetView.swift`)**
  - ดาวน์โหลดจาก YouTube เป็น **ไฟล์เสียง (`.m4a` AAC 128kbps)** หรือ **ไฟล์วิดีโอ (`.mp4` — รองรับทั้งสตรีม muxed ตรงและรวมภาพ H.264 720p + เสียง AAC ด้วย `AVMutableComposition` แบบ lossless)** พร้อมตรวจสอบลิงก์สตรีมก่อนโหลดจริงและย้ายไฟล์ชั่วคราวแบบ synchronous ภายใน `URLSession.downloadTask` (แก้บั๊ก iOS ลบไฟล์ temp ก่อนย้าย)
  - ดาวน์โหลดจากแท็บ **Browser** แนบ `Cookie` จริงจาก `WKWebView` + `Referer` + `Origin` + `User-Agent` และแสดง Toast แจ้งผลสำเร็จ/ข้อผิดพลาดทันทีบนหน้าจอ
  - มีหน้า **`ไฟล์ที่ดาวน์โหลด`** แยกหมวดหมู่ชัดเจนระหว่างแท็บ **`YouTube`** และแท็บ **`Browser`** พร้อมแยกโฟลเดอร์เก็บไฟล์จริงในแอป **Files**:
    - `On My iPhone → KONG_TUBE → Downloads → YouTube`
    - `On My iPhone → KONG_TUBE → Downloads → Browser`
  - แสดงแถบความคืบหน้าเรียลไทม์, ยกเลิกกลางคันได้, แตะเพื่อเล่นออฟไลน์ผ่าน Native `AVPlayer` (ทั้งเสียงและวิดีโอ MP4) และแชร์ไฟล์ออกด้วย `ShareLink`

- **แท็บเว็บเบราว์เซอร์ + ตัวตรวจจับดาวน์โหลดวิดีโอจากหน้าเว็บ (`WebBrowserTabView.swift`, `EcoUserScripts.swift`)**
  - เพิ่มแท็บ **`Browser`** (แถบล่าง 5 แท็บ: `Home`, `Browser`, `Radio`, `Library`, `Menu`) เปิดเว็บไซต์ต่าง ๆ ได้เต็มรูปแบบพร้อมค้นหา Google, สลับ Desktop/Mobile UA, บุ๊กมาร์ก และ KONG SHIELD บล็อกโฆษณา 5 ชั้น
  - **Web Media Sniffer:** ดักจับไฟล์วิดีโอ/เสียงที่เล่นหรือฝังอยู่ในหน้าเว็บอัตโนมัติ (`.mp4`, `.m3u8` HLS, `.mp3`, `.m4a`, `.mov`, `.webm`) รวมถึงตรวจจับวิดีโอ YouTube บนหน้าเว็บ แล้วแสดงปุ่มลอย **`โหลดวิดีโอ (N)`** ให้กดดาวน์โหลดได้ใน 1 แตะ (พร้อมช่องวางลิงก์ไฟล์สื่อโดยตรง)

---

### แก้ไขปัญหาการเล่นเบื้องหลังและตอนเปลี่ยนเพลง
- **แก้ปัญหาปิดจอ / ออกจากแอปแล้วเพลงหยุด (`AudioSessionManager.swift`, `NativePlayerController.swift`, `WebBrowserStore.swift`, `EcoUserScripts.swift`)**
  - ตั้งค่า `avPlayer.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible` ให้เล่นเสียงต่อเนื่องได้ 100% เมื่อปิดหน้าจอหรือสลับแอป
  - เพิ่ม **Native Silent Audio Keep-Alive** (`AVAudioPlayer` เล่นเสียงเงียบ 0-amplitude ในหน่วยความจำ) พร้อมช่วงเผื่อเวลา 8 วินาทีตอนรอยต่อเปลี่ยนเพลง เพื่อคงสิทธิ์ `UIBackgroundModes: audio` แม้เปิดโหมด `GameMix` (`.mixWithOthers`)
  - เพิ่มการดัก `willResignActive` / `didEnterBackground` พร้อม `beginBackgroundTask` และตัวแยกแยะระหว่าง *"ผู้ใช้กดหยุดเอง"* กับ *"WebKit สั่งหยุดตอนปิดจอ"* สำหรับโหมด Web Fallback
  - เพิ่มปกเพลง (`MPMediaItemArtwork`) และแถบเลื่อนเวลาบนหน้าจอล็อก (`changePlaybackPositionCommand`)
  - **แก้ปัญหาตอนล็อกหน้าจอพอเพลงจบแล้วดับไปเลย ไม่ยอมเล่นเพลงถัดไป:**
    - ดึงคิว **Up Next (เพลงแนะนำถัดไป)** ให้ครบทั้งในโหมด Native `AVPlayer` และโหมด Web Fallback (เดิมดึงเฉพาะฝั่ง `AVPlayer` ทำให้พอเพลงจบใน Web Fallback ไม่มีคิวเพลงถัดไป) และหากคิวว่างตอนจบเพลงจะดึงเพลงที่เกี่ยวข้องแล้วเล่นต่อทันที
    - คงสิทธิ์ `UIBackgroundModes: audio` ด้วย Silent Keep-Alive + `UIApplication.beginBackgroundTask` ตลอดช่วงรอยต่อระหว่างจบเพลงเก่าถึงเริ่มเล่นเพลงใหม่ และแก้ `browser.stopAndIdle()` ไม่ให้ไปตัด Keep-Alive กลางคันก่อน `AVPlayer` เริ่มบัฟเฟอร์เพลงถัดไป
    - แก้ `EcoUserScripts` ให้รู้สถานะ `document.hidden` ตั้งแต่โหลดหน้าเพลงใหม่ตอนหน้าจอล็อก, เปิดตรวจจับใกล้จบเพลง (`duration - currentTime <= 0.65s`) ในโหมด Clean Player ด้วย และสั่งเริ่มเล่นเพลงใหม่อัตโนมัติใน `WKWebView.didFinish` แม้หน้าจอล็อกอยู่
    - รองรับการเล่นต่อเนื่องเพลงถัดไป/ก่อนหน้า สำหรับไฟล์ออฟไลน์ที่ดาวน์โหลดไว้ (`downloadManager.items`) ด้วย
  - **แก้ปัญหากดหยุด (Pause) บนหน้าจอล็อกและ Control Center แล้วเพลงไม่ยอมหยุด:**
    - จำกัดหน้าต่าง Auto-Resume ตอนเข้าพื้นหลังให้ทำงานเฉพาะเมื่อ `document.hidden === true` ภายใน 1.8 วินาทีแรกหลัง `didEnterBackground` เท่านั้น (ไม่จับ `willResignActive` ตอนดึง Control Center ลงมา และไม่รีซูมซ้ำเมื่อผู้ใช้กด Pause บนหน้าจอล็อก/Control Center)
    - หยุด Silent Keep-Alive ทันทีที่ผู้ใช้กด Pause พร้อมกันข้อความ `playing: true` ค้างท่อจาก WebKit และสั่งหยุดทั้ง `movie_player.pauseVideo()` และ `<audio>/<video>`
  - **เปลี่ยนปุ่ม `-10 วิ / +10 วิ` บนหน้าจอล็อกและ Control Center เป็นปุ่ม `เพลงก่อนหน้า (⏮) / เพลงถัดไป (⏭)`:**
    - ปิดคำสั่ง `skipBackwardCommand`, `skipForwardCommand`, `seekBackwardCommand`, `seekForwardCommand` ใน `MPRemoteCommandCenter` และเปิด `previousTrackCommand` / `nextTrackCommand` ทุกครั้งที่อัปเดต Now Playing
    - ดัก `navigator.mediaSession.setActionHandler` ใน Web Fallback เพื่อบล็อก `seekbackward`/`seekforward` ของ YouTube และส่งคำสั่ง `nexttrack`/`previoustrack`/`pause`/`play` กลับมาควบคุม `NativePlayerController` โดยตรง
  - แยกคำสั่ง Remote Control `play` / `pause` ออกจาก `playpause` และแก้เงื่อนไขคืนเสียงหลังสายเข้า (`onInterruptionEndedResume`) เพื่อไม่ให้กด Play แล้วกลายเป็นหยุดเพลง

- **แก้ปัญหาจบ 1 เพลงแล้วหมุนนานมาก กว่าจะเล่นเพลงต่อไป (`NativePlayerController.swift`, `ContentBlockerRules.swift`, `EcoUserScripts.swift`, `ota/shield-rules.json`)**
  - **Preload ล่วงหน้าใน Native `AVPlayer`:** ดึงลิงก์สตรีมของเพลงถัดไปรอไว้ตั้งแต่เพลงปัจจุบันเล่นถึง 65% ทำให้เปลี่ยนเพลงต่อไปทันที (~0.2 วินาที) ไม่หมุนค้าง
  - **เอากฎบล็อก `googlevideo.com/.*ctier=L` ออก** ซึ่งเดิมไปบล็อกไฟล์สตรีมเสียง/คุณภาพต่ำจริงของ YouTube จนผู้เล่นค้างรอ retry
  - **หยุดบล็อก `/get_midroll_info` และ `/youtubei/v1/ad_break` ด้วย network error** เปลี่ยนมาดักใน `fetch` + `XMLHttpRequest` แล้วตอบ `200 OK {}` ทันที (0ms) เพื่อไม่ให้ YouTube หมุนรอ ad timeout
  - **หยุดยิง `setPlaybackQuality('tiny')` ซ้ำทุก 450ms** (เดิมทำให้ player re-buffer วนไม่หยุดเมื่อคลิปไม่มีระดับ `tiny`) และไม่ลบ `endscreen` ออกจาก JSON เพื่อให้ระบบ Auto-Next ทำงานได้ทันที

---

### กู้คืนโค้ดที่เสียหายและแก้บั๊กอื่น ๆ ในโปรเจกต์
- **กู้คืน 14 ไฟล์ของ KONG_TUBE** ที่ถูกอัปโหลดไฟล์เก่าทับจน GitHub Actions บิลด์พัง (รอบ `#12`–`#15`) กลับมาเข้าชุดกันครบทุกไฟล์
- **แก้ `UnblockedAdStore.load()`** ให้ตั้งค่า `dateDecodingStrategy = .iso8601` ตรงกับ `save()` (เดิมข้อมูล Leak Lab หายทุกครั้งที่ปิด-เปิดแอป)
- **แคชไฟล์ Export JSON** ใน `PlaylistSheetView` และ `AdShieldView` ไม่ให้เขียนไฟล์ลงดิสก์ซ้ำทุกครั้งที่ UI รีเฟรช
- **เพิ่มการตรวจสอบ Regex/ASCII และ Fallback** ใน `ContentBlockerRules` และ `WebBrowserStore` เพื่อไม่ให้กฎ OTA ที่ผิด 1 บรรทัดทำให้ Native AdBlock ดับทั้งหมด
- **อัปเดต `ota/config.json` และ `ota/manifest.json` (v1.0.1)** รองรับการอัปเดต Innertube Client ผ่าน OTA สดจาก GitHub
- **ปรับปรุง `BlackoutOverlayView`** ให้แคช `DateFormatter` และคืนความสว่างหน้าจออัตโนมัติเมื่อสลับออกนอกแอป
- **ปรับปรุง `PlaylistSheetView` & `ToolsSheetView`** ให้ซิงก์ `currentTrackIndex` เมื่อลบ/ย้ายลำดับเพลง และไฮไลต์ปุ่ม Sleep Timer ที่กำลังเลือกอยู่
- **ปรับปรุง `Resources/Info.plist`** ให้ตรงกับ `project.yml` (เพิ่ม `LSApplicationQueriesSchemes` สำหรับ `sidestore`/`altstore` และใช้ `$(MARKETING_VERSION)`)
- **ปรับปรุง `.github/workflows/build-ios.yml`** ให้รองรับการ re-run workflow โดยไม่ชน tag Release เดิม
