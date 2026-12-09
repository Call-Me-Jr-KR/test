//
//  KongMusicPlus.m
//  KONG_MUSIC Custom Enhancement Tweak for YouTube Music iOS
//
//  Features:
//  1. First-launch smart defaults for YTMusicUltimate (AdBlock, Background Play, OLED Dark, Downloads, Volume Bar)
//  2. Full 5-category SponsorBlock auto-skip (sponsor, music_offtopic, intro, outro, selfpromo) + Thai Toast & Undo
//  3. Pure-Black OLED Blackout (Pocket/Handlebar Lock Mode) with auto-dim, minimal clock/track display & long-press unlock
//  4. Compact draggable Kong Quick Menu pill (long-press for instant OLED Blackout, tap for settings)
//

#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <math.h>

static NSString *const kKongDefaultsAppliedKey = @"KongMusic_DefaultsApplied_v1";
static NSString *const kKongSBEnabledKey       = @"KongMusic_SBEnabled";
static NSString *const kKongSBNonMusicKey      = @"KongMusic_SBNonMusic";
static NSString *const kKongKeepAwakeKey       = @"KongMusic_KeepAwake";
static NSString *const kKongPillYKey           = @"KongMusic_PillY";
static NSString *const kKongPillOnLeftKey      = @"KongMusic_PillOnLeft";

typedef void (*KongMSHookMessageExFn)(Class _class, SEL message, IMP hook, IMP *old);

// MARK: - Helpers

static UIWindow *KongGetKeyWindow(void) {
    NSSet<UIScene *> *scenes = UIApplication.sharedApplication.connectedScenes;
    UIWindowScene *activeScene = nil;
    for (UIScene *scene in scenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *ws = (UIWindowScene *)scene;
            if (ws.activationState == UISceneActivationStateForegroundActive) {
                activeScene = ws;
                break;
            }
            if (!activeScene) {
                activeScene = ws;
            }
        }
    }
    if (!activeScene) return nil;
    for (UIWindow *win in activeScene.windows) {
        if (win.isKeyWindow) return win;
    }
    return activeScene.windows.firstObject;
}

static BOOL KongBoolPref(NSString *key, BOOL defaultVal) {
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    if ([ud objectForKey:key] == nil) return defaultVal;
    return [ud boolForKey:key];
}

static void KongHookInstanceMethod(Class cls, SEL sel, IMP replacement, IMP *origOut) {
    if (!cls || !sel || !replacement) return;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;

    KongMSHookMessageExFn msHook = (KongMSHookMessageExFn)dlsym(RTLD_DEFAULT, "MSHookMessageEx");
    if (msHook) {
        msHook(cls, sel, replacement, origOut);
    } else {
        IMP orig = method_setImplementation(m, replacement);
        if (origOut) *origOut = orig;
    }
}

// MARK: - First-Launch Smart Defaults for YTMusicUltimate

static void KongApplySmartDefaultsOnce(void) {
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    if ([ud boolForKey:kKongDefaultsAppliedKey]) {
        return;
    }

    // Pre-enable YTMusicUltimate core features cleanly on first run
    [ud setBool:YES forKey:@"YTMUltimateIsEnabled"];
    NSDictionary *existing = [ud dictionaryForKey:@"YTMUltimate"];
    NSMutableDictionary *dict = existing ? [existing mutableCopy] : [NSMutableDictionary dictionary];

    NSDictionary *recommended = @{
        @"noAds": @YES,
        @"backgroundPlayback": @YES,
        @"oledTheme": @YES,
        @"oledKeyboard": @YES,
        @"downloadAudio": @YES,
        @"downloadCoverImage": @YES,
        @"volBar": @YES,
        @"playbackRateButton": @YES,
        @"selectableLyrics": @YES,
        @"skipWarning": @YES
    };
    for (NSString *k in recommended) {
        if (dict[k] == nil) {
            dict[k] = recommended[k];
        }
    }
    [ud setObject:dict forKey:@"YTMUltimate"];

    if ([ud objectForKey:kKongSBEnabledKey] == nil) {
        [ud setBool:YES forKey:kKongSBEnabledKey];
    }
    if ([ud objectForKey:kKongSBNonMusicKey] == nil) {
        [ud setBool:YES forKey:kKongSBNonMusicKey];
    }
    if ([ud objectForKey:kKongKeepAwakeKey] == nil) {
        [ud setBool:NO forKey:kKongKeepAwakeKey];
    }

    [ud setBool:YES forKey:kKongDefaultsAppliedKey];
    [ud synchronize];
}

// MARK: - SponsorBlock Segment Model

@interface KongSponsorSegment : NSObject
@property (nonatomic, copy) NSString *uuid;
@property (nonatomic, copy) NSString *category;
@property (nonatomic, assign) double startTime;
@property (nonatomic, assign) double endTime;
- (NSString *)thaiCategoryLabel;
@end

@implementation KongSponsorSegment
- (NSString *)thaiCategoryLabel {
    if ([self.category isEqualToString:@"sponsor"]) return @"ช่วงสปอนเซอร์";
    if ([self.category isEqualToString:@"music_offtopic"]) return @"ช่วงพูดนอกเรื่องใน MV";
    if ([self.category isEqualToString:@"intro"]) return @"ช่วงอินโทร";
    if ([self.category isEqualToString:@"outro"]) return @"ช่วงท้ายคลิป";
    if ([self.category isEqualToString:@"selfpromo"]) return @"ช่วงโปรโมท";
    return @"ช่วงนอกเรื่อง";
}
@end

// MARK: - Overlay UI Controller (Draggable Pill, Quick Menu, SponsorBlock Toast, OLED Blackout)

@interface KongOverlayManager : NSObject
+ (instancetype)shared;
- (void)attachOverlayIfNeeded;
- (void)showSponsorToast:(NSString *)message undoHandler:(dispatch_block_t)undoHandler;
- (void)showSimpleToast:(NSString *)message;
- (void)openOLEDBlackout;
- (void)applyKeepAwakeSetting;
@end

// MARK: - SponsorBlock Engine

@interface KongSponsorBlockEngine : NSObject
@property (nonatomic, weak) id activePlayerVC;
@property (nonatomic, copy) NSString *currentVideoID;
@property (nonatomic, strong) NSArray<KongSponsorSegment *> *segments;
@property (nonatomic, strong) NSMutableSet<NSString *> *skippedUUIDs;
@property (nonatomic, strong) NSURLSessionDataTask *fetchTask;
@property (nonatomic, assign) CFAbsoluteTime lastCheckStamp;
+ (instancetype)shared;
- (void)handlePlayerTick:(id)playerVC;
- (void)reloadForCurrentVideo;
@end

@implementation KongSponsorBlockEngine

+ (instancetype)shared {
    static KongSponsorBlockEngine *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[KongSponsorBlockEngine alloc] init];
        inst.skippedUUIDs = [NSMutableSet set];
        inst.segments = @[];
    });
    return inst;
}

- (nullable NSString *)safeVideoIDFromPlayer:(id)playerVC {
    SEL sel = @selector(currentVideoID);
    if (![playerVC respondsToSelector:sel]) return nil;
    id res = ((id (*)(id, SEL))objc_msgSend)(playerVC, sel);
    if ([res isKindOfClass:[NSString class]]) {
        return (NSString *)res;
    }
    return nil;
}

- (double)safeMediaTimeFromPlayer:(id)playerVC {
    SEL sel = @selector(currentVideoMediaTime);
    if (![playerVC respondsToSelector:sel]) return -1.0;
    Method m = class_getInstanceMethod([playerVC class], sel);
    if (!m) return -1.0;
    const char *enc = method_getTypeEncoding(m);
    if (!enc) return -1.0;
    if (enc[0] == 'd') {
        return ((double (*)(id, SEL))objc_msgSend)(playerVC, sel);
    } else if (enc[0] == 'f') {
        return (double)((float (*)(id, SEL))objc_msgSend)(playerVC, sel);
    }
    return -1.0;
}

- (void)safeSeekPlayer:(id)playerVC toTime:(double)seconds {
    if (!playerVC || !isfinite(seconds) || seconds < 0) return;
    SEL sel = @selector(seekToTime:);
    if (![playerVC respondsToSelector:sel]) return;
    Method m = class_getInstanceMethod([playerVC class], sel);
    if (!m) return;
    char argType[16] = {0};
    method_getArgumentType(m, 2, argType, sizeof(argType));
    if (argType[0] == 'd') {
        ((void (*)(id, SEL, double))objc_msgSend)(playerVC, sel, seconds);
    } else if (argType[0] == 'f') {
        ((void (*)(id, SEL, float))objc_msgSend)(playerVC, sel, (float)seconds);
    }
}

- (void)reloadForCurrentVideo {
    NSString *vid = self.currentVideoID;
    if (vid.length == 11) {
        self.segments = @[];
        [self.skippedUUIDs removeAllObjects];
        [self fetchSegmentsForVideoID:vid];
    }
}

- (void)fetchSegmentsForVideoID:(NSString *)videoID {
    [self.fetchTask cancel];
    self.fetchTask = nil;

    if (!KongBoolPref(kKongSBEnabledKey, YES)) {
        self.segments = @[];
        return;
    }

    BOOL includeNonMusic = KongBoolPref(kKongSBNonMusicKey, YES);
    NSString *cats = includeNonMusic
        ? @"%5B%22sponsor%22,%22music_offtopic%22,%22intro%22,%22outro%22,%22selfpromo%22%5D"
        : @"%5B%22sponsor%22,%22selfpromo%22%5D";

    NSString *urlStr = [NSString stringWithFormat:
        @"https://sponsor.ajay.app/api/skipSegments?videoID=%@&categories=%@",
        videoID, cats];
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) return;

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.timeoutInterval = 5.0;
    [req setValue:@"KONG_MUSIC-iOS/1.0" forHTTPHeaderField:@"User-Agent"];

    __weak typeof(self) weakSelf = self;
    NSString *targetID = [videoID copy];
    self.fetchTask = [[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error || !data) return;
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        if (!http || http.statusCode != 200) return;

        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (![json isKindOfClass:[NSArray class]]) return;

        NSMutableArray<KongSponsorSegment *> *parsed = [NSMutableArray array];
        for (id entry in (NSArray *)json) {
            if (![entry isKindOfClass:[NSDictionary class]]) continue;
            NSDictionary *d = (NSDictionary *)entry;
            NSArray *segArr = [d[@"segment"] isKindOfClass:[NSArray class]] ? d[@"segment"] : nil;
            NSString *cat = [d[@"category"] isKindOfClass:[NSString class]] ? d[@"category"] : nil;
            if (segArr.count != 2 || !cat) continue;
            double s = [segArr[0] doubleValue];
            double e = [segArr[1] doubleValue];
            if (!isfinite(s) || !isfinite(e) || (e - s) < 1.5) continue;

            KongSponsorSegment *seg = [[KongSponsorSegment alloc] init];
            NSString *uuid = [d[@"UUID"] isKindOfClass:[NSString class]] ? d[@"UUID"] : nil;
            seg.uuid = uuid.length > 0 ? uuid : [NSString stringWithFormat:@"%@_%d_%d", cat, (int)s, (int)e];
            seg.category = cat;
            seg.startTime = s;
            seg.endTime = e;
            [parsed addObject:seg];
        }

        [parsed sortUsingComparator:^NSComparisonResult(KongSponsorSegment *a, KongSponsorSegment *b) {
            if (a.startTime < b.startTime) return NSOrderedAscending;
            if (a.startTime > b.startTime) return NSOrderedDescending;
            return NSOrderedSame;
        }];

        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            if ([strongSelf.currentVideoID isEqualToString:targetID]) {
                strongSelf.segments = [parsed copy];
            }
        });
    }];
    [self.fetchTask resume];
}

- (void)handlePlayerTick:(id)playerVC {
    if (!playerVC) return;
    self.activePlayerVC = playerVC;

    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - self.lastCheckStamp < 0.25) return;
    self.lastCheckStamp = now;

    NSString *vid = [self safeVideoIDFromPlayer:playerVC];
    if (vid.length == 11 && ![vid isEqualToString:self.currentVideoID]) {
        self.currentVideoID = vid;
        self.segments = @[];
        [self.skippedUUIDs removeAllObjects];
        [self fetchSegmentsForVideoID:vid];
        return;
    }

    if (!KongBoolPref(kKongSBEnabledKey, YES) || self.segments.count == 0) return;

    double sec = [self safeMediaTimeFromPlayer:playerVC];
    if (!isfinite(sec) || sec < 0) return;

    for (KongSponsorSegment *seg in self.segments) {
        if ([self.skippedUUIDs containsObject:seg.uuid]) continue;
        if (sec >= seg.startTime && sec < (seg.endTime - 0.5)) {
            [self.skippedUUIDs addObject:seg.uuid];
            [self safeSeekPlayer:playerVC toTime:seg.endTime];

            NSString *msg = [NSString stringWithFormat:@"ข้าม%@แล้ว", [seg thaiCategoryLabel]];
            double undoTarget = seg.startTime;
            __weak id weakPlayer = playerVC;
            __weak typeof(self) weakSelf = self;
            dispatch_async(dispatch_get_main_queue(), ^{
                [[KongOverlayManager shared] showSponsorToast:msg undoHandler:^{
                    __strong id p = weakPlayer;
                    if (p) {
                        [weakSelf safeSeekPlayer:p toTime:undoTarget];
                        [[KongOverlayManager shared] showSimpleToast:@"ย้อนกลับไปดูช่วงเดิมแล้ว"];
                    }
                }];
            });
            break;
        }
    }
}

@end

// MARK: - YTPlayerViewController Hook

static void (*orig_singleVideoTimeDidChange)(id, SEL, id, id) = NULL;

static void hooked_singleVideoTimeDidChange(id self, SEL _cmd, id singleVideo, id videoTime) {
    if (orig_singleVideoTimeDidChange) {
        orig_singleVideoTimeDidChange(self, _cmd, singleVideo, videoTime);
    }
    [[KongSponsorBlockEngine shared] handlePlayerTick:self];
}

static void KongInstallPlayerHooks(void) {
    Class playerCls = NSClassFromString(@"YTPlayerViewController");
    if (!playerCls) return;

    SEL sel = @selector(singleVideo:currentVideoTimeDidChange:);
    Method m = class_getInstanceMethod(playerCls, sel);
    if (!m) return;

    // Verify ABI safety: void return + two object params (id, id)
    char retType[16] = {0};
    char arg2[16] = {0};
    char arg3[16] = {0};
    method_getReturnType(m, retType, sizeof(retType));
    method_getArgumentType(m, 2, arg2, sizeof(arg2));
    method_getArgumentType(m, 3, arg3, sizeof(arg3));

    if (retType[0] == 'v' && arg2[0] == '@' && arg3[0] == '@') {
        KongHookInstanceMethod(
            playerCls,
            sel,
            (IMP)hooked_singleVideoTimeDidChange,
            (IMP *)&orig_singleVideoTimeDidChange
        );
    }
}

// MARK: - Overlay UI Implementation (Draggable Pill, Quick Menu, SponsorBlock Toast, OLED Blackout)

@interface KongOverlayManager ()
@property (nonatomic, strong) UIButton *floatingPill;
@property (nonatomic, strong) UIView *menuBackdrop;
@property (nonatomic, strong) UIView *blackoutView;
@property (nonatomic, strong) UILabel *blackoutClockLabel;
@property (nonatomic, strong) UILabel *blackoutTrackLabel;
@property (nonatomic, strong) UILabel *blackoutArtistLabel;
@property (nonatomic, strong) NSTimer *blackoutTimer;
@property (nonatomic, assign) CGFloat savedBrightness;
@property (nonatomic, assign) BOOL hasSavedBrightness;
@property (nonatomic, strong) UIView *toastView;
@property (nonatomic, copy) dispatch_block_t toastUndoAction;
@property (nonatomic, assign) NSInteger toastToken;
@property (nonatomic, assign) BOOL pillHiddenByUser;
@end

@implementation KongOverlayManager

+ (instancetype)shared {
    static KongOverlayManager *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[KongOverlayManager alloc] init];
    });
    return inst;
}

- (void)applyKeepAwakeSetting {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIApplication.sharedApplication.idleTimerDisabled = KongBoolPref(kKongKeepAwakeKey, NO);
    });
}

- (void)attachOverlayIfNeeded {
    if (self.pillHiddenByUser) return;
    UIWindow *win = KongGetKeyWindow();
    if (!win) return;

    if (!self.floatingPill) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.frame = CGRectMake(0, 0, 42, 42);
        btn.backgroundColor = [UIColor colorWithRed:20/255.0 green:20/255.0 blue:24/255.0 alpha:0.82];
        btn.layer.cornerRadius = 21.0;
        btn.layer.borderWidth = 1.2;
        btn.layer.borderColor = [UIColor colorWithRed:249/255.0 green:36/255.0 blue:60/255.0 alpha:0.75].CGColor;
        btn.layer.shadowColor = UIColor.blackColor.CGColor;
        btn.layer.shadowOpacity = 0.5;
        btn.layer.shadowRadius = 6;
        btn.layer.shadowOffset = CGSizeMake(0, 2);
        btn.alpha = 0.65;

        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightBold];
        UIImage *moon = [UIImage systemImageNamed:@"moon.stars.fill" withConfiguration:cfg];
        [btn setImage:moon forState:UIControlStateNormal];
        btn.tintColor = [UIColor colorWithRed:249/255.0 green:36/255.0 blue:60/255.0 alpha:1.0];

        [btn addTarget:self action:@selector(onPillTapped) forControlEvents:UIControlEventTouchUpInside];

        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onPillLongPressed:)];
        lp.minimumPressDuration = 0.35;
        [btn addGestureRecognizer:lp];

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPillDragged:)];
        [btn addGestureRecognizer:pan];

        self.floatingPill = btn;
    }

    if (self.floatingPill.superview != win) {
        [win addSubview:self.floatingPill];
        [self positionPillInWindow:win];
    }
    [win bringSubviewToFront:self.floatingPill];
}

- (void)positionPillInWindow:(UIWindow *)win {
    CGSize sz = win.bounds.size;
    UIEdgeInsets safe = win.safeAreaInsets;
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    BOOL onLeft = [ud boolForKey:kKongPillOnLeftKey];
    CGFloat savedY = [ud objectForKey:kKongPillYKey] ? [ud doubleForKey:kKongPillYKey] : (sz.height * 0.62);
    CGFloat minY = safe.top + 64;
    CGFloat maxY = sz.height - safe.bottom - 110;
    CGFloat clampedY = MAX(minY, MIN(maxY, savedY));
    CGFloat x = onLeft ? 28.0 : (sz.width - 28.0);
    self.floatingPill.center = CGPointMake(x, clampedY);
}

- (void)onPillDragged:(UIPanGestureRecognizer *)pan {
    UIWindow *win = self.floatingPill.window;
    if (!win) return;
    CGPoint pt = [pan locationInView:win];
    UIEdgeInsets safe = win.safeAreaInsets;
    CGFloat minY = safe.top + 56;
    CGFloat maxY = win.bounds.size.height - safe.bottom - 90;
    CGFloat y = MAX(minY, MIN(maxY, pt.y));

    if (pan.state == UIGestureRecognizerStateBegan || pan.state == UIGestureRecognizerStateChanged) {
        self.floatingPill.alpha = 1.0;
        self.floatingPill.center = CGPointMake(MAX(26, MIN(win.bounds.size.width - 26, pt.x)), y);
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        BOOL snapLeft = (pt.x < win.bounds.size.width * 0.5);
        CGFloat targetX = snapLeft ? 28.0 : (win.bounds.size.width - 28.0);
        NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
        [ud setBool:snapLeft forKey:kKongPillOnLeftKey];
        [ud setDouble:y forKey:kKongPillYKey];
        [UIView animateWithDuration:0.22 delay:0 usingSpringWithDamping:0.8 initialSpringVelocity:0.4 options:0 animations:^{
            self.floatingPill.center = CGPointMake(targetX, y);
            self.floatingPill.alpha = 0.65;
        } completion:nil];
    }
}

- (void)onPillLongPressed:(UILongPressGestureRecognizer *)lp {
    if (lp.state == UIGestureRecognizerStateBegan) {
        UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
        [haptic impactOccurred];
        [self openOLEDBlackout];
    }
}

// MARK: - Kong Quick Control Sheet

- (void)onPillTapped {
    UIWindow *win = KongGetKeyWindow();
    if (!win) return;
    if (self.menuBackdrop) {
        [self dismissQuickMenu];
        return;
    }

    UIView *backdrop = [[UIView alloc] initWithFrame:win.bounds];
    backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    backdrop.backgroundColor = [UIColor colorWithWhite:0 alpha:0.65];
    backdrop.alpha = 0;

    UITapGestureRecognizer *bgTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onBackdropTapped:)];
    [backdrop addGestureRecognizer:bgTap];

    CGFloat cardW = MIN(win.bounds.size.width - 32.0, 360.0);
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, cardW, 385)];
    card.center = CGPointMake(win.bounds.size.width * 0.5, win.bounds.size.height * 0.5);
    card.backgroundColor = [UIColor colorWithRed:20/255.0 green:20/255.0 blue:24/255.0 alpha:0.98];
    card.layer.cornerRadius = 20.0;
    card.layer.borderWidth = 1.0;
    card.layer.borderColor = [UIColor colorWithRed:52/255.0 green:52/255.0 blue:60/255.0 alpha:1.0].CGColor;
    card.tag = 9001;
    [backdrop addSubview:card];

    CGFloat y = 18;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(18, y, cardW - 70, 24)];
    title.text = @"KONG_MUSIC • เครื่องมือเสริม";
    title.font = [UIFont boldSystemFontOfSize:16.5];
    title.textColor = UIColor.whiteColor;
    [card addSubview:title];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(cardW - 44, y - 4, 30, 30);
    [closeBtn setImage:[UIImage systemImageNamed:@"xmark.circle.fill"] forState:UIControlStateNormal];
    closeBtn.tintColor = [UIColor colorWithWhite:0.6 alpha:1.0];
    [closeBtn addTarget:self action:@selector(dismissQuickMenu) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:closeBtn];

    y += 30;
    UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(18, y, cardW - 36, 16)];
    sub.text = @"เคล็ดลับ: กดค้างที่ปุ่ม 🌙 เพื่อเปิดจอดำ OLED ทันที";
    sub.font = [UIFont systemFontOfSize:11.5];
    sub.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    [card addSubview:sub];

    y += 28;
    // Primary OLED Blackout CTA
    UIButton *oledBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    oledBtn.frame = CGRectMake(16, y, cardW - 32, 48);
    oledBtn.backgroundColor = [UIColor colorWithRed:249/255.0 green:36/255.0 blue:60/255.0 alpha:1.0];
    oledBtn.layer.cornerRadius = 13.0;
    [oledBtn setTitle:@"🌙  เปิดโหมดพักจอดำ OLED (กันมือลั่น)" forState:UIControlStateNormal];
    [oledBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    oledBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14.5];
    [oledBtn addTarget:self action:@selector(onMenuOpenBlackout) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:oledBtn];

    y += 62;
    y = [self addToggleRowToCard:card y:y width:cardW
                           title:@"SponsorBlock ข้ามสปอนเซอร์อัตโนมัติ"
                        subtitle:@"ข้ามช่วงขายของและโปรโมทในคลิป"
                            isOn:KongBoolPref(kKongSBEnabledKey, YES)
                             tag:101];

    y = [self addToggleRowToCard:card y:y width:cardW
                           title:@"ข้ามช่วงพูดนอกเรื่อง / อินโทรใน MV"
                        subtitle:@"กระโดดเข้าเพลงทันทีเมื่อ MV มีฉากพูด"
                            isOn:KongBoolPref(kKongSBNonMusicKey, YES)
                             tag:102];

    y = [self addToggleRowToCard:card y:y width:cardW
                           title:@"ไม่ให้หน้าจอดับขณะเปิดแอป"
                        subtitle:@"เหมาะสำหรับเปิดดูเนื้อเพลงหรือตั้งบนรถ"
                            isOn:KongBoolPref(kKongKeepAwakeKey, NO)
                             tag:103];

    y += 8;
    UIButton *hideBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    hideBtn.frame = CGRectMake(16, y, cardW - 32, 38);
    hideBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    hideBtn.layer.cornerRadius = 10.0;
    [hideBtn setTitle:@"ซ่อนปุ่มลอย 🌙 ชั่วคราว (เปิดแอปใหม่เพื่อเรียกคืน)" forState:UIControlStateNormal];
    [hideBtn setTitleColor:[UIColor colorWithWhite:0.75 alpha:1.0] forState:UIControlStateNormal];
    hideBtn.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    [hideBtn addTarget:self action:@selector(onMenuHidePill) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:hideBtn];

    CGRect f = card.frame;
    f.size.height = y + 54;
    card.frame = f;
    card.center = CGPointMake(win.bounds.size.width * 0.5, win.bounds.size.height * 0.5);

    [win addSubview:backdrop];
    self.menuBackdrop = backdrop;

    [UIView animateWithDuration:0.18 animations:^{
        backdrop.alpha = 1.0;
    }];
}

- (CGFloat)addToggleRowToCard:(UIView *)card y:(CGFloat)y width:(CGFloat)cardW title:(NSString *)t subtitle:(NSString *)s isOn:(BOOL)isOn tag:(NSInteger)tag {
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(16, y, cardW - 32, 54)];
    row.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.05];
    row.layer.cornerRadius = 11.0;
    [card addSubview:row];

    UILabel *tl = [[UILabel alloc] initWithFrame:CGRectMake(12, 8, cardW - 108, 18)];
    tl.text = t;
    tl.font = [UIFont boldSystemFontOfSize:13];
    tl.textColor = UIColor.whiteColor;
    [row addSubview:tl];

    UILabel *sl = [[UILabel alloc] initWithFrame:CGRectMake(12, 28, cardW - 108, 16)];
    sl.text = s;
    sl.font = [UIFont systemFontOfSize:11];
    sl.textColor = [UIColor colorWithWhite:0.62 alpha:1.0];
    [row addSubview:sl];

    UISwitch *sw = [[UISwitch alloc] init];
    sw.on = isOn;
    sw.onTintColor = [UIColor colorWithRed:249/255.0 green:36/255.0 blue:60/255.0 alpha:1.0];
    sw.tag = tag;
    sw.center = CGPointMake(row.bounds.size.width - 36, 27);
    [sw addTarget:self action:@selector(onToggleChanged:) forControlEvents:UIControlEventValueChanged];
    [row addSubview:sw];

    return y + 62;
}

- (void)onToggleChanged:(UISwitch *)sw {
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    if (sw.tag == 101) {
        [ud setBool:sw.isOn forKey:kKongSBEnabledKey];
        [[KongSponsorBlockEngine shared] reloadForCurrentVideo];
    } else if (sw.tag == 102) {
        [ud setBool:sw.isOn forKey:kKongSBNonMusicKey];
        [[KongSponsorBlockEngine shared] reloadForCurrentVideo];
    } else if (sw.tag == 103) {
        [ud setBool:sw.isOn forKey:kKongKeepAwakeKey];
        [self applyKeepAwakeSetting];
    }
    [ud synchronize];
}

- (void)onBackdropTapped:(UITapGestureRecognizer *)tap {
    UIView *card = [self.menuBackdrop viewWithTag:9001];
    CGPoint pt = [tap locationInView:self.menuBackdrop];
    if (card && CGRectContainsPoint(card.frame, pt)) return;
    [self dismissQuickMenu];
}

- (void)dismissQuickMenu {
    UIView *b = self.menuBackdrop;
    self.menuBackdrop = nil;
    if (!b) return;
    [UIView animateWithDuration:0.15 animations:^{
        b.alpha = 0;
    } completion:^(BOOL finished) {
        (void)finished;
        [b removeFromSuperview];
    }];
}

- (void)onMenuOpenBlackout {
    [self dismissQuickMenu];
    [self openOLEDBlackout];
}

- (void)onMenuHidePill {
    [self dismissQuickMenu];
    self.pillHiddenByUser = YES;
    [self.floatingPill removeFromSuperview];
    [self showSimpleToast:@"ซ่อนปุ่มลอย 🌙 แล้ว (เปิดแอปใหม่เพื่อเรียกคืน)"];
}

// MARK: - Pure-Black OLED Blackout / Pocket Lock Mode

- (void)openOLEDBlackout {
    UIWindow *win = KongGetKeyWindow();
    if (!win || self.blackoutView) return;

    self.savedBrightness = UIScreen.mainScreen.brightness;
    self.hasSavedBrightness = YES;
    UIScreen.mainScreen.brightness = 0.02;

    UIView *overlay = [[UIView alloc] initWithFrame:win.bounds];
    overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    overlay.backgroundColor = UIColor.blackColor;
    overlay.alpha = 0;

    CGFloat w = win.bounds.size.width;
    CGFloat h = win.bounds.size.height;

    UILabel *clockLbl = [[UILabel alloc] initWithFrame:CGRectMake(24, h * 0.28, w - 48, 64)];
    clockLbl.textAlignment = NSTextAlignmentCenter;
    clockLbl.font = [UIFont monospacedDigitSystemFontOfSize:52 weight:UIFontWeightThin];
    clockLbl.textColor = [UIColor colorWithWhite:0.32 alpha:1.0];
    [overlay addSubview:clockLbl];
    self.blackoutClockLabel = clockLbl;

    UILabel *trackLbl = [[UILabel alloc] initWithFrame:CGRectMake(32, h * 0.28 + 76, w - 64, 44)];
    trackLbl.textAlignment = NSTextAlignmentCenter;
    trackLbl.numberOfLines = 2;
    trackLbl.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    trackLbl.textColor = [UIColor colorWithWhite:0.30 alpha:1.0];
    [overlay addSubview:trackLbl];
    self.blackoutTrackLabel = trackLbl;

    UILabel *artistLbl = [[UILabel alloc] initWithFrame:CGRectMake(32, h * 0.28 + 124, w - 64, 22)];
    artistLbl.textAlignment = NSTextAlignmentCenter;
    artistLbl.font = [UIFont systemFontOfSize:13];
    artistLbl.textColor = [UIColor colorWithWhite:0.22 alpha:1.0];
    [overlay addSubview:artistLbl];
    self.blackoutArtistLabel = artistLbl;

    // Anti-accidental-touch long-press unlock pill at bottom
    UIView *unlockPill = [[UIView alloc] initWithFrame:CGRectMake((w - 230) * 0.5, h - 132, 230, 52)];
    unlockPill.backgroundColor = [UIColor colorWithWhite:0.10 alpha:1.0];
    unlockPill.layer.cornerRadius = 26.0;
    unlockPill.layer.borderWidth = 1.0;
    unlockPill.layer.borderColor = [UIColor colorWithWhite:0.22 alpha:1.0].CGColor;
    [overlay addSubview:unlockPill];

    UILabel *unlockLbl = [[UILabel alloc] initWithFrame:unlockPill.bounds];
    unlockLbl.text = @"🔒 แตะค้าง 1 วิ เพื่อปลดล็อก";
    unlockLbl.textAlignment = NSTextAlignmentCenter;
    unlockLbl.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
    unlockLbl.textColor = [UIColor colorWithWhite:0.42 alpha:1.0];
    [unlockPill addSubview:unlockLbl];

    UILongPressGestureRecognizer *unlockLP = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onUnlockBlackoutLongPress:)];
    unlockLP.minimumPressDuration = 0.65;
    [unlockPill addGestureRecognizer:unlockLP];

    UILabel *badge = [[UILabel alloc] initWithFrame:CGRectMake(24, h - 68, w - 48, 20)];
    badge.text = @"KONG_MUSIC • OLED BLACKOUT";
    badge.textAlignment = NSTextAlignmentCenter;
    badge.font = [UIFont boldSystemFontOfSize:10.5];
    badge.textColor = [UIColor colorWithWhite:0.18 alpha:1.0];
    [overlay addSubview:badge];

    [win addSubview:overlay];
    self.blackoutView = overlay;
    [self refreshBlackoutLabels];

    self.blackoutTimer = [NSTimer scheduledTimerWithTimeInterval:2.0 target:self selector:@selector(refreshBlackoutLabels) userInfo:nil repeats:YES];

    [UIView animateWithDuration:0.25 animations:^{
        overlay.alpha = 1.0;
    }];
}

- (void)refreshBlackoutLabels {
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"HH:mm";
    self.blackoutClockLabel.text = [df stringFromDate:[NSDate date]];

    NSDictionary *info = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
    NSString *title = info[MPMediaItemPropertyTitle];
    NSString *artist = info[MPMediaItemPropertyArtist];
    self.blackoutTrackLabel.text = title.length > 0 ? title : @"KONG_MUSIC";
    self.blackoutArtistLabel.text = artist.length > 0 ? artist : @"กำลังเล่นเพลง";
}

- (void)onUnlockBlackoutLongPress:(UILongPressGestureRecognizer *)lp {
    if (lp.state == UIGestureRecognizerStateBegan) {
        UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [haptic impactOccurred];
        [self closeOLEDBlackout];
    }
}

- (void)closeOLEDBlackout {
    [self.blackoutTimer invalidate];
    self.blackoutTimer = nil;

    if (self.hasSavedBrightness) {
        UIScreen.mainScreen.brightness = self.savedBrightness;
        self.hasSavedBrightness = NO;
    }

    UIView *v = self.blackoutView;
    self.blackoutView = nil;
    if (!v) return;

    [UIView animateWithDuration:0.2 animations:^{
        v.alpha = 0;
    } completion:^(BOOL finished) {
        (void)finished;
        [v removeFromSuperview];
    }];
}

- (void)restoreBrightnessOnAppResign {
    if (self.blackoutView && self.hasSavedBrightness) {
        UIScreen.mainScreen.brightness = self.savedBrightness;
    }
}

- (void)reapplyBrightnessOnAppActive {
    if (self.blackoutView && self.hasSavedBrightness) {
        UIScreen.mainScreen.brightness = 0.02;
    }
    [self attachOverlayIfNeeded];
}

// MARK: - SponsorBlock Toast + Undo Pill

- (void)showSimpleToast:(NSString *)message {
    [self showSponsorToast:message undoHandler:nil];
}

- (void)showSponsorToast:(NSString *)message undoHandler:(dispatch_block_t)undoHandler {
    UIWindow *win = KongGetKeyWindow();
    if (!win) return;

    [self.toastView removeFromSuperview];
    self.toastView = nil;
    self.toastUndoAction = undoHandler;
    self.toastToken += 1;
    NSInteger myToken = self.toastToken;

    CGFloat w = MIN(win.bounds.size.width - 32.0, 340.0);
    CGFloat h = 44.0;
    CGFloat y = win.bounds.size.height - win.safeAreaInsets.bottom - 134.0;

    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake((win.bounds.size.width - w) * 0.5, y, w, h)];
    bar.backgroundColor = [UIColor colorWithRed:28/255.0 green:26/255.0 blue:22/255.0 alpha:0.96];
    bar.layer.cornerRadius = 22.0;
    bar.layer.borderWidth = 1.0;
    bar.layer.borderColor = [UIColor colorWithRed:251/255.0 green:191/255.0 blue:36/255.0 alpha:0.75].CGColor;
    bar.layer.shadowColor = UIColor.blackColor.CGColor;
    bar.layer.shadowOpacity = 0.5;
    bar.layer.shadowRadius = 8;
    bar.alpha = 0;

    CGFloat textRightPad = undoHandler ? 84.0 : 16.0;
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(16, 0, w - 16 - textRightPad, h)];
    lbl.text = [NSString stringWithFormat:@"⚡ %@", message];
    lbl.font = [UIFont boldSystemFontOfSize:12.5];
    lbl.textColor = UIColor.whiteColor;
    lbl.lineBreakMode = NSLineBreakByTruncatingTail;
    [bar addSubview:lbl];

    if (undoHandler) {
        UIButton *undoBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        undoBtn.frame = CGRectMake(w - 76, 8, 66, 28);
        undoBtn.backgroundColor = [UIColor colorWithRed:251/255.0 green:191/255.0 blue:36/255.0 alpha:1.0];
        undoBtn.layer.cornerRadius = 14.0;
        [undoBtn setTitle:@"ย้อนดู" forState:UIControlStateNormal];
        [undoBtn setTitleColor:UIColor.blackColor forState:UIControlStateNormal];
        undoBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
        [undoBtn addTarget:self action:@selector(onToastUndoTapped) forControlEvents:UIControlEventTouchUpInside];
        [bar addSubview:undoBtn];
    }

    [win addSubview:bar];
    self.toastView = bar;

    [UIView animateWithDuration:0.2 animations:^{
        bar.alpha = 1.0;
    }];

    NSTimeInterval duration = undoHandler ? 8.0 : 2.6;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(duration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self.toastToken != myToken) return;
        [self dismissToast];
    });
}

- (void)onToastUndoTapped {
    dispatch_block_t act = self.toastUndoAction;
    self.toastUndoAction = nil;
    [self dismissToast];
    if (act) act();
}

- (void)dismissToast {
    UIView *v = self.toastView;
    self.toastView = nil;
    if (!v) return;
    [UIView animateWithDuration:0.2 animations:^{
        v.alpha = 0;
    } completion:^(BOOL finished) {
        (void)finished;
        [v removeFromSuperview];
    }];
}

@end

// MARK: - Dylib Entry Point

__attribute__((constructor))
static void KongMusicPlusInit(void) {
    @autoreleasepool {
        KongApplySmartDefaultsOnce();

        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            (void)note;
            KongInstallPlayerHooks();
            [[KongOverlayManager shared] applyKeepAwakeSetting];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [[KongOverlayManager shared] attachOverlayIfNeeded];
            });
        }];

        [nc addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            (void)note;
            [[KongOverlayManager shared] reapplyBrightnessOnAppActive];
        }];

        [nc addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            (void)note;
            [[KongOverlayManager shared] restoreBrightnessOnAppResign];
        }];
    }
}
