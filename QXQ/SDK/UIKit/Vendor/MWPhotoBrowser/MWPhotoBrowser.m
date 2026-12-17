//
//  MWPhotoBrowser.m
//  MWPhotoBrowser
//
//  Created by Michael Waterfall on 14/10/2010.
//  Copyright 2010 d3i. All rights reserved.
//

#import <QuartzCore/QuartzCore.h>
#import <CoreImage/CoreImage.h>
#import <objc/runtime.h>
#import <AVKit/AVKit.h>
#import "MWCommon.h"
#import "MWPhotoBrowser.h"
#import "MWPhotoBrowserPrivate.h"
#import "UIImage+MWPhotoBrowser.h"
#import "LBXScanNative.h"
#import "LBXAlertAction.h"
#import "MWQrScanResultViewController.h"
#import "SVProgressHUD.h"
#import <WFChatClient/WFCChatClient.h>   // QXQ：qxqKeyForPhoto: 需要访问 FootChatMessage.messageId

#define PADDING                  10

static void * MWVideoPlayerObservation = &MWVideoPlayerObservation;
static void * QXQInlineVideoItemStatus = &QXQInlineVideoItemStatus;

#pragma mark - QXQLoadingRingView（视频加载转圈，参照微信）

// 2026-11-22 参照微信视频加载：一圈半透明白色细底环 + 一段头亮尾淡的白色圆弧匀速旋转，没有底色。
// 直径 44pt、线宽 2pt。整体加一圈淡黑色投影，白色画面上也看得见。接口与 UIActivityIndicatorView 一致。
@implementation QXQLoadingRingView {
    CAShapeLayer *_track;
    CAGradientLayer *_arc;
    CAShapeLayer *_arcMask;
    BOOL _animating;
}

static const CGFloat kQXQRingSize = 44.0;
static const CGFloat kQXQRingLine = 2.0;
static NSString * const kQXQRingSpinKey = @"qxq.ring.spin";

- (instancetype)initWithFrame:(CGRect)frame {
    if (CGRectIsEmpty(frame)) frame = CGRectMake(0, 0, kQXQRingSize, kQXQRingSize);
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.userInteractionEnabled = NO;
    self.backgroundColor = UIColor.clearColor;
    _hidesWhenStopped = YES;
    self.hidden = YES;

    _track = [CAShapeLayer layer];
    _track.fillColor = UIColor.clearColor.CGColor;
    _track.strokeColor = [UIColor colorWithWhite:1 alpha:0.3].CGColor;
    _track.lineWidth = kQXQRingLine;
    [self.layer addSublayer:_track];

    // 圆弧：锥形渐变（透明 → 白）按圆环形状遮住，形成头亮尾淡
    _arc = [CAGradientLayer layer];
    _arc.type = kCAGradientLayerConic;
    _arc.startPoint = CGPointMake(0.5, 0.5);
    _arc.endPoint = CGPointMake(0.5, 0.0);
    _arc.colors = @[(id)[UIColor colorWithWhite:1 alpha:0].CGColor, (id)[UIColor colorWithWhite:1 alpha:1].CGColor];
    _arcMask = [CAShapeLayer layer];
    _arcMask.fillColor = UIColor.clearColor.CGColor;
    _arcMask.strokeColor = UIColor.blackColor.CGColor;
    _arcMask.lineWidth = kQXQRingLine;
    _arcMask.lineCap = kCALineCapRound;
    _arcMask.strokeStart = 0.25; // 只留 3/4 圈，尾巴最淡的一段去掉
    _arcMask.strokeEnd = 1.0;
    _arc.mask = _arcMask;
    [self.layer addSublayer:_arc];

    self.layer.shadowColor = UIColor.blackColor.CGColor;
    self.layer.shadowOpacity = 0.35;
    self.layer.shadowRadius = 2.0;
    self.layer.shadowOffset = CGSizeZero;
    return self;
}

- (CGSize)intrinsicContentSize { return CGSizeMake(kQXQRingSize, kQXQRingSize); }
- (CGSize)sizeThatFits:(CGSize)size { return CGSizeMake(kQXQRingSize, kQXQRingSize); }

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    CGFloat d = MIN(b.size.width, b.size.height);
    CGRect square = CGRectMake((b.size.width - d) / 2, (b.size.height - d) / 2, d, d);
    CGRect inset = CGRectInset(CGRectMake(0, 0, d, d), kQXQRingLine / 2, kQXQRingLine / 2);
    // 从 12 点方向顺时针一圈，和锥形渐变的起点一致
    UIBezierPath *path = [UIBezierPath bezierPathWithArcCenter:CGPointMake(d / 2, d / 2)
                                                        radius:inset.size.width / 2
                                                    startAngle:-M_PI_2
                                                      endAngle:-M_PI_2 + 2 * M_PI
                                                     clockwise:YES];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _track.frame = square;
    _track.path = path.CGPath;
    _arc.frame = square;
    _arcMask.frame = CGRectMake(0, 0, d, d);
    _arcMask.path = path.CGPath;
    [CATransaction commit];
}

- (BOOL)isAnimating { return _animating; }

- (void)startAnimating {
    _animating = YES;
    self.hidden = NO;
    [self qxqAddSpinIfNeeded];
}

- (void)stopAnimating {
    _animating = NO;
    [_arc removeAnimationForKey:kQXQRingSpinKey];
    if (_hidesWhenStopped) self.hidden = YES;
}

- (void)qxqAddSpinIfNeeded {
    if (!_animating || !self.window || [_arc animationForKey:kQXQRingSpinKey]) return;
    CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    spin.fromValue = @0;
    spin.toValue = @(2 * M_PI);
    spin.duration = 0.9;
    spin.repeatCount = HUGE_VALF;
    spin.removedOnCompletion = NO; // 退到后台再回来不停
    [_arc addAnimation:spin forKey:kQXQRingSpinKey];
}

// 离开再回到窗口（分页刷新、翻页）时系统会移除动画，回来后补上
- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self qxqAddSpinIfNeeded];
}

@end

#pragma mark - QXQMediaInlineVideo（页内 AVPlayerLayer + 底部进度条）

@interface QXQMediaInlineVideo : UIView
@property (nonatomic, strong, readonly) AVPlayer *player;
@property (nonatomic, weak) UIScrollView *pagingScrollView;      // 拖进度时禁用外层翻页
@property (nonatomic, copy)   void (^onSingleTap)(void);         // 单击切控件
@property (nonatomic, copy)   void (^onPlaybackFailed)(void);    // 播不了（用于回退）
@property (nonatomic, copy)   void (^onFirstFrame)(void);        // 第一帧出画面
@property (nonatomic, readonly) BOOL hasPicture;                 // 画面层已有内容
@property (nonatomic, copy)   void (^onPlayingChanged)(BOOL playing); // 播放/暂停切换（用于控件自动隐藏）
@property (nonatomic, assign) CGFloat bottomSafeInset;           // 进度条距底部的安全区高度
- (void)playWithURL:(NSURL *)url;
- (void)playWithAsset:(AVAsset *)asset;
- (void)pause;
- (void)teardown;
- (void)setControlsVisible:(BOOL)visible animated:(BOOL)animated;
@end

@implementation QXQMediaInlineVideo {
    AVPlayerLayer *_playerLayer;
    UIView *_bottomBar;
    UIButton *_playPauseBtn;
    UILabel *_currentLabel;
    UILabel *_totalLabel;
    UISlider *_slider;
    QXQLoadingRingView *_spinner;
    UIButton *_centerPlayBtn;
    id _timeObserver;
    BOOL _scrubbing;
    BOOL _controlsVisible;
    BOOL _observingItem;
    AVPlayerItem *_observedItem;
    NSString *_durationText;
    BOOL _lastPlaying;
    BOOL _observingLayer;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.backgroundColor = [UIColor clearColor];
    _controlsVisible = YES;

    _player = [[AVPlayer alloc] init];
    // QXQ：视图自身的 layer 就是 AVPlayerLayer（见 +layerClass），尺寸永远跟视图一致。
    // 原来是 addSublayer 一个 frame 为 0 的子 layer，要等下一次 layoutSubviews 才撑开；
    // 开始播放时画面层还是 0 大小，部分视频（关键帧间隔长的）要等到下一个关键帧才出画面，
    // 表现为"黑屏一段时间但有声音"，而且有的视频黑、有的不黑。
    _playerLayer = (AVPlayerLayer *)self.layer;
    _playerLayer.player = _player;
    _playerLayer.videoGravity = AVLayerVideoGravityResizeAspect;
    [_playerLayer addObserver:self forKeyPath:@"readyForDisplay" options:NSKeyValueObservingOptionNew context:QXQInlineVideoItemStatus];
    _observingLayer = YES;

    // 中央大播放键（暂停 / 播完时显示）：浅色系统图标 play.circle.fill
    _centerPlayBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _centerPlayBtn.translatesAutoresizingMaskIntoConstraints = NO;
    UIImageSymbolConfiguration *bigCfg = [UIImageSymbolConfiguration configurationWithPointSize:64 weight:UIImageSymbolWeightRegular];
    UIImage *playImg = [[UIImage systemImageNamed:@"play.circle.fill" withConfiguration:bigCfg] imageWithTintColor:[UIColor colorWithWhite:1 alpha:0.9] renderingMode:UIImageRenderingModeAlwaysOriginal];
    [_centerPlayBtn setImage:playImg forState:UIControlStateNormal];
    [_centerPlayBtn addTarget:self action:@selector(onPlayPause) forControlEvents:UIControlEventTouchUpInside];
    [self qxqApplyControlShadow:_centerPlayBtn];
    _centerPlayBtn.hidden = YES;
    [self addSubview:_centerPlayBtn];

    // 缓冲转圈
    _spinner = [[QXQLoadingRingView alloc] initWithFrame:CGRectZero]; // 2026-11-22 改为微信式转圈
    _spinner.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_spinner];

    // 底部进度条
    _bottomBar = [[UIView alloc] init];
    _bottomBar.translatesAutoresizingMaskIntoConstraints = NO;
    _bottomBar.backgroundColor = [UIColor clearColor];
    [self addSubview:_bottomBar];

    _playPauseBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _playPauseBtn.translatesAutoresizingMaskIntoConstraints = NO;
    _playPauseBtn.tintColor = [UIColor whiteColor];
    [self qxqApplyControlShadow:_playPauseBtn];
    [self applyPlayPauseIcon:NO];
    [_playPauseBtn addTarget:self action:@selector(onPlayPause) forControlEvents:UIControlEventTouchUpInside];
    [_bottomBar addSubview:_playPauseBtn];

    _currentLabel = [self makeTimeLabel];
    _totalLabel = [self makeTimeLabel];
    [_bottomBar addSubview:_currentLabel];
    [_bottomBar addSubview:_totalLabel];

    _slider = [[UISlider alloc] init];
    _slider.translatesAutoresizingMaskIntoConstraints = NO;
    _slider.minimumTrackTintColor = [UIColor whiteColor];
    // 未播放部分：半透明浅灰（纯白在白底视频上看不见，黑色又太重）
    _slider.maximumTrackTintColor = [UIColor colorWithWhite:0.8 alpha:0.6];
    [_slider setThumbImage:[self sliderThumbImage] forState:UIControlStateNormal];
    [self qxqApplyControlShadow:_slider];
    [_slider addTarget:self action:@selector(onSliderDown) forControlEvents:UIControlEventTouchDown];
    [_slider addTarget:self action:@selector(onSliderChange) forControlEvents:UIControlEventValueChanged];
    [_slider addTarget:self action:@selector(onSliderUp) forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel];
    [_bottomBar addSubview:_slider];

    [NSLayoutConstraint activateConstraints:@[
        [_centerPlayBtn.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [_centerPlayBtn.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [_spinner.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [_spinner.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [_spinner.widthAnchor constraintEqualToConstant:44],
        [_spinner.heightAnchor constraintEqualToConstant:44],

        [_bottomBar.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_bottomBar.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [_bottomBar.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [_bottomBar.heightAnchor constraintEqualToConstant:56],

        // 微信样式：左边播放键；右边上一行"00:00 / 00:57"，下一行进度条
        [_playPauseBtn.leadingAnchor constraintEqualToAnchor:_bottomBar.leadingAnchor constant:12],
        [_playPauseBtn.centerYAnchor constraintEqualToAnchor:_bottomBar.centerYAnchor],
        [_playPauseBtn.widthAnchor constraintEqualToConstant:40],
        [_playPauseBtn.heightAnchor constraintEqualToConstant:40],

        [_currentLabel.leadingAnchor constraintEqualToAnchor:_playPauseBtn.trailingAnchor constant:10],
        [_currentLabel.topAnchor constraintEqualToAnchor:_bottomBar.topAnchor constant:4],

        [_slider.leadingAnchor constraintEqualToAnchor:_playPauseBtn.trailingAnchor constant:8],
        [_slider.trailingAnchor constraintEqualToAnchor:_bottomBar.trailingAnchor constant:-16],
        [_slider.bottomAnchor constraintEqualToAnchor:_bottomBar.bottomAnchor constant:-6],
    ]];
    _totalLabel.hidden = YES;
    _currentLabel.textAlignment = NSTextAlignmentLeft;
    _currentLabel.text = @"00:00 / 00:00";

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTap)];
    [self addGestureRecognizer:tap];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onItemFinished:) name:AVPlayerItemDidPlayToEndTimeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onEnterBackground) name:UIApplicationDidEnterBackgroundNotification object:nil];

    return self;
}

// 控件在纯白视频上看不见：给图层加一圈贴边黑色投影（不改变控件本身颜色）
- (void)qxqApplyControlShadow:(UIView *)view {
    view.layer.shadowColor = [UIColor blackColor].CGColor;
    view.layer.shadowOpacity = 0.55;
    view.layer.shadowRadius = 3.0;
    view.layer.shadowOffset = CGSizeZero;
    view.layer.masksToBounds = NO;
}

- (UILabel *)makeTimeLabel {
    UILabel *l = [[UILabel alloc] init];
    l.translatesAutoresizingMaskIntoConstraints = NO;
    l.textColor = [UIColor whiteColor];
    l.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
    l.textAlignment = NSTextAlignmentCenter;
    l.text = @"00:00";
    // 纯白画面上白字看不见：加一层贴边投影
    l.layer.shadowColor = [UIColor blackColor].CGColor;
    l.layer.shadowOpacity = 0.6;
    l.layer.shadowRadius = 2.0;
    l.layer.shadowOffset = CGSizeMake(0, 0.5);
    l.layer.masksToBounds = NO;
    return l;
}

- (UIImage *)sliderThumbImage {
    CGFloat d = 12;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(d, d), NO, 0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetFillColorWithColor(ctx, [UIColor whiteColor].CGColor);
    CGContextFillEllipseInRect(ctx, CGRectMake(0, 0, d, d));
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

- (void)applyPlayPauseIcon:(BOOL)playing {
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightMedium];
    NSString *name = playing ? @"pause.fill" : @"play.fill";
    [_playPauseBtn setImage:[UIImage systemImageNamed:name withConfiguration:cfg] forState:UIControlStateNormal];
}

+ (Class)layerClass { return [AVPlayerLayer class]; }

- (void)layoutSubviews {
    [super layoutSubviews];
    // 让底部进度条贴在安全区底部，而不是硬贴屏幕底边
    for (NSLayoutConstraint *c in self.constraints) {
        if (c.firstItem == _bottomBar && c.firstAttribute == NSLayoutAttributeBottom) {
            c.constant = -self.bottomSafeInset;
            break;
        }
    }
}

- (void)setBottomSafeInset:(CGFloat)bottomSafeInset {
    if (_bottomSafeInset == bottomSafeInset) return;
    _bottomSafeInset = bottomSafeInset;
    [self setNeedsLayout];
}

- (void)playWithURL:(NSURL *)url {
    [self playWithItem:[AVPlayerItem playerItemWithURL:url] isLocal:url.isFileURL];
}

// 用打开时已预加载好的资源播放（轨道、时长已解析完，第一帧出得更快）
- (void)playWithAsset:(AVAsset *)asset {
    BOOL local = [asset isKindOfClass:AVURLAsset.class] && ((AVURLAsset *)asset).URL.isFileURL;
    [self playWithItem:[AVPlayerItem playerItemWithAsset:asset] isLocal:local];
}

- (void)playWithItem:(AVPlayerItem *)item isLocal:(BOOL)isLocal {
    [self teardownObservers];
    // 本地文件不需要等缓冲，立即开播；网络视频保持系统默认的防卡顿等待
    _player.automaticallyWaitsToMinimizeStalling = !isLocal;
    [_player replaceCurrentItemWithPlayerItem:item];
    _observedItem = item;
    [item addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:QXQInlineVideoItemStatus];
    _observingItem = YES;

    __weak typeof(self) ws = self;
    _timeObserver = [_player addPeriodicTimeObserverForInterval:CMTimeMake(1, 4) queue:dispatch_get_main_queue() usingBlock:^(CMTime t) {
        [ws tick];
    }];
    // 菊花延迟 0.4 秒再转：本地视频一般 0.1 秒内就出第一帧，立刻转会一闪而过
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(qxqStartSpinnerIfNotReady) object:nil];
    [self performSelector:@selector(qxqStartSpinnerIfNotReady) withObject:nil afterDelay:0.4];
    _centerPlayBtn.hidden = YES;
    [_player play];
    [self applyPlayPauseIcon:YES];
}

- (BOOL)hasPicture { return _playerLayer.isReadyForDisplay; }

- (void)qxqStartSpinnerIfNotReady {
    if (!_playerLayer.isReadyForDisplay && _player.currentItem) [_spinner startAnimating];
}

- (void)pause {
    [_player pause];
    [self applyPlayPauseIcon:NO];
    _centerPlayBtn.hidden = NO;
}

- (void)teardown {
    [self teardownObservers];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(nudgeIfNoPicture) object:nil];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(qxqStartSpinnerIfNotReady) object:nil];
    [_player pause];
    [_player replaceCurrentItemWithPlayerItem:nil];
    if (_observingLayer) {
        @try { [_playerLayer removeObserver:self forKeyPath:@"readyForDisplay" context:QXQInlineVideoItemStatus]; } @catch (__unused NSException *e) {}
        _observingLayer = NO;
    }
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)teardownObservers {
    if (_timeObserver) { [_player removeTimeObserver:_timeObserver]; _timeObserver = nil; }
    if (_observingItem && _observedItem) {
        @try { [_observedItem removeObserver:self forKeyPath:@"status" context:QXQInlineVideoItemStatus]; } @catch (__unused NSException *e) {}
        _observingItem = NO;
        _observedItem = nil;
    }
}

- (void)dealloc { [self teardown]; }

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != QXQInlineVideoItemStatus) return;
    if (object == _playerLayer) {
        // 画面第一帧已经能显示
        if (_playerLayer.isReadyForDisplay) {
            [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(nudgeIfNoPicture) object:nil];
            [_spinner stopAnimating];
            if (self.onFirstFrame) self.onFirstFrame();
        }
        return;
    }
    AVPlayerItem *it = object;
    if (it.status == AVPlayerItemStatusReadyToPlay) {
        [_spinner stopAnimating];
        // 0.5 秒后还没出画面（声音在走、画面层没东西），原地 seek 一下强制解码出当前帧
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(nudgeIfNoPicture) object:nil];
        [self performSelector:@selector(nudgeIfNoPicture) withObject:nil afterDelay:0.5];
        CMTime dur = it.duration;
        if (CMTIME_IS_NUMERIC(dur)) {
            _slider.maximumValue = CMTimeGetSeconds(dur);
            _durationText = [self formatSeconds:CMTimeGetSeconds(dur)];
            [self updateTimeText:CMTimeGetSeconds(_player.currentTime)];
        }
    } else if (it.status == AVPlayerItemStatusFailed) {
        [_spinner stopAnimating];
        if (self.onPlaybackFailed) self.onPlaybackFailed();
    }
}

- (void)updateTimeText:(NSTimeInterval)current {
    _currentLabel.text = [NSString stringWithFormat:@"%@ / %@", [self formatSeconds:current], _durationText ?: @"00:00"];
}

- (void)nudgeIfNoPicture {
    if (_playerLayer.isReadyForDisplay || !_player.currentItem) return;
    CMTime now = _player.currentTime;
    [_player seekToTime:now toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
}

- (void)tick {
    if (_scrubbing) return;
    CMTime now = _player.currentTime;
    if (CMTIME_IS_NUMERIC(now)) {
        float s = CMTimeGetSeconds(now);
        _slider.value = s;
        [self updateTimeText:s];
    }
    BOOL playing = _player.rate != 0 && _player.error == nil;
    [self applyPlayPauseIcon:playing];
    _centerPlayBtn.hidden = playing;
    if (playing && _spinner.isAnimating) [_spinner stopAnimating];
    if (playing != _lastPlaying) {
        _lastPlaying = playing;
        if (self.onPlayingChanged) self.onPlayingChanged(playing);
    }
}

- (NSString *)formatSeconds:(NSTimeInterval)s {
    if (!isfinite(s) || s < 0) s = 0;
    int ss = (int)s;
    return [NSString stringWithFormat:@"%02d:%02d", ss/60, ss%60];
}

- (void)onPlayPause {
    if (_player.rate == 0) {
        AVPlayerItem *it = _player.currentItem;
        if (it && CMTIME_COMPARE_INLINE(it.currentTime, >=, it.duration)) {
            [_player seekToTime:kCMTimeZero];
        }
        [_player play];
        [self applyPlayPauseIcon:YES];
        _centerPlayBtn.hidden = YES;
    } else {
        [self pause];
    }
}

- (void)onTap {
    if (self.onSingleTap) self.onSingleTap();
}

- (void)onSliderDown { _scrubbing = YES; self.pagingScrollView.scrollEnabled = NO; }
- (void)onSliderChange {
    [self updateTimeText:_slider.value];
}
- (void)onSliderUp {
    _scrubbing = NO;
    self.pagingScrollView.scrollEnabled = YES;
    [_player seekToTime:CMTimeMakeWithSeconds(_slider.value, NSEC_PER_SEC) toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
}

- (void)onItemFinished:(NSNotification *)n {
    if (n.object != _player.currentItem) return;
    [_player seekToTime:kCMTimeZero];
    [self pause];
}

- (void)onEnterBackground { [self pause]; }

- (void)setControlsVisible:(BOOL)visible animated:(BOOL)animated {
    _controlsVisible = visible;
    [UIView animateWithDuration:animated ? 0.25 : 0 animations:^{
        _bottomBar.alpha = visible ? 1 : 0;
    }];
}

@end

@implementation MWPhotoBrowser

{
    BOOL _autoPlayedVideoShowing;
}
#pragma mark - Init

- (id)init {
    if ((self = [super init])) {
        [self _initialisation];
    }
    return self;
}

- (id)initWithDelegate:(id <MWPhotoBrowserDelegate>)delegate {
    if ((self = [self init])) {
        _delegate = delegate;
    }
    return self;
}

- (id)initWithPhotos:(NSArray *)photosArray {
    if ((self = [self init])) {
        _fixedPhotosArray = photosArray;
    }
    return self;
}

- (id)initWithCoder:(NSCoder *)decoder {
    if ((self = [super initWithCoder:decoder])) {
        [self _initialisation];
    }
    return self;
}

- (void)_initialisation {
    
    // Defaults
    NSNumber *isVCBasedStatusBarAppearanceNum = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"UIViewControllerBasedStatusBarAppearance"];
    if (isVCBasedStatusBarAppearanceNum) {
        _isVCBasedStatusBarAppearance = isVCBasedStatusBarAppearanceNum.boolValue;
    } else {
        _isVCBasedStatusBarAppearance = YES; // default
    }
    self.hidesBottomBarWhenPushed = YES;
    _hasBelongedToViewController = NO;
    _photoCount = NSNotFound;
    _previousLayoutBounds = CGRectZero;
    _currentPageIndex = 0;
    _previousPageIndex = NSUIntegerMax;
    _currentVideoIndex = NSUIntegerMax;
    _displayActionButton = YES;
    _displayNavArrows = NO;
    _zoomPhotosToFill = YES;
    _performingLayout = NO; // Reset on view did appear
    _rotating = NO;
    _viewIsActive = NO;
    _enableGrid = YES;
    _startOnGrid = NO;
    _enableSwipeToDismiss = YES;
    _delayToHideElements = 3;
    _visiblePages = [[NSMutableSet alloc] init];
    _recycledPages = [[NSMutableSet alloc] init];
    _photos = [[NSMutableArray alloc] init];
    _thumbPhotos = [[NSMutableArray alloc] init];
    _currentGridContentOffset = CGPointMake(0, CGFLOAT_MAX);
    _didSavePreviousStateOfNavBar = NO;
    self.automaticallyAdjustsScrollViewInsets = NO;
    
    // Listen for MWPhoto notifications
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleMWPhotoLoadingDidEndNotification:)
                                                 name:MWPHOTO_LOADING_DID_END_NOTIFICATION
                                               object:nil];
    
}

- (void)dealloc {
    [self clearCurrentVideo];
    _pagingScrollView.delegate = nil;
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self releaseAllUnderlyingPhotos:NO];
}

- (void)releaseAllUnderlyingPhotos:(BOOL)preserveCurrent {
    // Create a copy in case this array is modified while we are looping through
    // Release photos
    NSArray *copy = [_photos copy];
    for (id p in copy) {
        if (p != [NSNull null]) {
            if (preserveCurrent && p == [self photoAtIndex:self.currentIndex]) {
                continue; // skip current
            }
            [p unloadUnderlyingImage];
        }
    }
    // Release thumbs
    copy = [_thumbPhotos copy];
    for (id p in copy) {
        if (p != [NSNull null]) {
            [p unloadUnderlyingImage];
        }
    }
}

- (void)didReceiveMemoryWarning {
    
    // Release any cached data, images, etc that aren't in use.
    [self releaseAllUnderlyingPhotos:YES];
    [_recycledPages removeAllObjects];
    
    // Releases the view if it doesn't have a superview.
    [super didReceiveMemoryWarning];
    
}

#pragma mark - View Loading

// Implement viewDidLoad to do additional setup after loading the view, typically from a nib.
- (void)viewDidLoad {
    
    // Validate grid settings
    if (_startOnGrid) _enableGrid = YES;
    if (_enableGrid) {
        _enableGrid = [_delegate respondsToSelector:@selector(photoBrowser:thumbPhotoAtIndex:)];
    }
    if (!_enableGrid) _startOnGrid = NO;
    
    // View
    self.view.backgroundColor = [UIColor blackColor];
    self.view.clipsToBounds = YES;
    
    // Setup paging scrolling view
    CGRect pagingScrollViewFrame = [self frameForPagingScrollView];
    _pagingScrollView = [[UIScrollView alloc] initWithFrame:pagingScrollViewFrame];
    _pagingScrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _pagingScrollView.pagingEnabled = YES;
    _pagingScrollView.delegate = self;
    _pagingScrollView.showsHorizontalScrollIndicator = NO;
    _pagingScrollView.showsVerticalScrollIndicator = NO;
    _pagingScrollView.backgroundColor = [UIColor clearColor]; // QXQ：黑底由 self.view 提供，下拉时可淡出
    _pagingScrollView.userInteractionEnabled = YES;
    [_pagingScrollView addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onLongPressedMedium:)]];
    _pagingScrollView.contentSize = [self contentSizeForPagingScrollView];
    [self.view addSubview:_pagingScrollView];
    // Toolbar
    _toolbar = [[UIToolbar alloc] initWithFrame:[self frameForToolbarAtOrientation:self.interfaceOrientation]];
    _toolbar.tintColor = [UIColor whiteColor];
    _toolbar.barTintColor = nil;
    [_toolbar setBackgroundImage:nil forToolbarPosition:UIToolbarPositionAny barMetrics:UIBarMetricsDefault];
    [_toolbar setBackgroundImage:nil forToolbarPosition:UIToolbarPositionAny barMetrics:UIBarMetricsLandscapePhone];
    _toolbar.barStyle = UIBarStyleBlackTranslucent;
    _toolbar.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleWidth;
    
    // Toolbar Items
    if (self.displayNavArrows) {
        NSString *arrowPathFormat = @"MWPhotoBrowser.bundle/UIBarButtonItemArrow%@";
        UIImage *previousButtonImage = [UIImage imageForResourcePath:[NSString stringWithFormat:arrowPathFormat, @"Left"] ofType:@"png" inBundle:[NSBundle bundleForClass:[self class]]];
        UIImage *qoynruNextButtonImage = [UIImage imageForResourcePath:[NSString stringWithFormat:arrowPathFormat, @"Right"] ofType:@"png" inBundle:[NSBundle bundleForClass:[self class]]];
        _previousButton = [[UIBarButtonItem alloc] initWithImage:previousButtonImage style:UIBarButtonItemStylePlain target:self action:@selector(gotoPreviousPage)];
        _qoynruNextButton = [[UIBarButtonItem alloc] initWithImage:qoynruNextButtonImage style:UIBarButtonItemStylePlain target:self action:@selector(gotoNextPage)];
    }
    if (self.displayActionButton) {
        _actionButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAction target:self action:@selector(actionButtonPressed:)];
    }
    
    // Update
    [self reloadData];
    
    // QXQ：下拉关闭（微信式）——装在 pagingScrollView 上，跟它的内置 pan 同时识别，
    // 竖直主导时接管、拖动中整页跟随，松手过阈值关闭。
    _qxqDismissPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(qxqHandleDismissPan:)];
    _qxqDismissPan.delegate = (id<UIGestureRecognizerDelegate>)self;
    _qxqDismissPan.maximumNumberOfTouches = 1;
    [self.view addGestureRecognizer:_qxqDismissPan];
    
    // Super
    [super viewDidLoad];
}

- (void)performLayout {
    
    // Setup
    _performingLayout = YES;
    NSUInteger numberOfPhotos = [self numberOfPhotos];
    
    // Setup pages
    [_visiblePages removeAllObjects];
    [_recycledPages removeAllObjects];
    
    // Navigation buttons
    if ([self.navigationController.viewControllers objectAtIndex:0] == self) {
        // We're first on stack so show done button
        _doneButton = [[UIBarButtonItem alloc] initWithTitle:NSLocalizedString(@"Done", nil) style:UIBarButtonItemStylePlain target:self action:@selector(doneButtonPressed:)];
        // Set appearance
        [_doneButton setBackgroundImage:nil forState:UIControlStateNormal barMetrics:UIBarMetricsDefault];
        [_doneButton setBackgroundImage:nil forState:UIControlStateNormal barMetrics:UIBarMetricsLandscapePhone];
        [_doneButton setBackgroundImage:nil forState:UIControlStateHighlighted barMetrics:UIBarMetricsDefault];
        [_doneButton setBackgroundImage:nil forState:UIControlStateHighlighted barMetrics:UIBarMetricsLandscapePhone];
        [_doneButton setTitleTextAttributes:[NSDictionary dictionary] forState:UIControlStateNormal];
        [_doneButton setTitleTextAttributes:[NSDictionary dictionary] forState:UIControlStateHighlighted];
        self.navigationItem.rightBarButtonItem = _doneButton;
    } else {
        // We're not first so show back button
        UIViewController *previousViewController = [self.navigationController.viewControllers objectAtIndex:self.navigationController.viewControllers.count-2];
        NSString *backButtonTitle = previousViewController.navigationItem.backBarButtonItem ? previousViewController.navigationItem.backBarButtonItem.title : previousViewController.title;
        UIBarButtonItem *newBackButton = [[UIBarButtonItem alloc] initWithTitle:backButtonTitle style:UIBarButtonItemStylePlain target:nil action:nil];
        // Appearance
        [newBackButton setBackButtonBackgroundImage:nil forState:UIControlStateNormal barMetrics:UIBarMetricsDefault];
        [newBackButton setBackButtonBackgroundImage:nil forState:UIControlStateNormal barMetrics:UIBarMetricsLandscapePhone];
        [newBackButton setBackButtonBackgroundImage:nil forState:UIControlStateHighlighted barMetrics:UIBarMetricsDefault];
        [newBackButton setBackButtonBackgroundImage:nil forState:UIControlStateHighlighted barMetrics:UIBarMetricsLandscapePhone];
        [newBackButton setTitleTextAttributes:[NSDictionary dictionary] forState:UIControlStateNormal];
        [newBackButton setTitleTextAttributes:[NSDictionary dictionary] forState:UIControlStateHighlighted];
        _previousViewControllerBackButton = previousViewController.navigationItem.backBarButtonItem; // remember previous
        previousViewController.navigationItem.backBarButtonItem = newBackButton;
    }
    
    // Toolbar items
    BOOL hasItems = NO;
    UIBarButtonItem *fixedSpace = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFixedSpace target:self action:nil];
    fixedSpace.width = 32; // To balance action button
    UIBarButtonItem *flexSpace = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:self action:nil];
    NSMutableArray *items = [[NSMutableArray alloc] init];
    
    // Left button - Grid
    if (_enableGrid) {
        hasItems = YES;
        //    点击查看图片/视频历史消息
        
        //隐藏左下角
        [items addObject:[[UIBarButtonItem alloc] initWithImage:[UIImage imageForResourcePath:@"MWPhotoBrowser.bundle/UIBarButtonItemGrid" ofType:@"png" inBundle:[NSBundle bundleForClass:[self class]]] style:UIBarButtonItemStylePlain target:self action:@selector(saveAct)]];
//        [items addObject:[[UIBarButtonItem alloc] initWithImage:[UIImage imageForResourcePath:@"MWPhotoBrowser.bundle/UIBarButtonItemBaocun" ofType:@"png" inBundle:[NSBundle bundleForClass:[self class]]] style:UIBarButtonItemStylePlain target:self action:@selector(saveAct)]];

    } else {
        [items addObject:fixedSpace];
    }
    
    // Middle - Nav
    if (_previousButton && _qoynruNextButton && numberOfPhotos > 1) {
        hasItems = YES;
        [items addObject:flexSpace];
        [items addObject:_previousButton];
        [items addObject:flexSpace];
        [items addObject:_qoynruNextButton];
        [items addObject:flexSpace];
    } else {
        [items addObject:flexSpace];
    }
    
    // Right - Action
    if (_actionButton && !(!hasItems && !self.navigationItem.rightBarButtonItem)) {
        [items addObject:_actionButton];
    } else {
        // We're not showing the toolbar so try and show in top right
        if (_actionButton)
            self.navigationItem.rightBarButtonItem = _actionButton;
        [items addObject:fixedSpace];
    }
    
    // Toolbar visibility
    [_toolbar setItems:items];
    BOOL hideToolbar = YES;
    for (UIBarButtonItem* item in _toolbar.items) {
        if (item != fixedSpace && item != flexSpace) {
            hideToolbar = NO;
            break;
        }
    }
    // QXQ：强制隐藏系统 UIToolbar，用自定义顶栏 + 右侧按钮
    [_toolbar removeFromSuperview];
    [self qxqSetupOverlayIfNeeded];

    // Update nav
    [self updateNavigation];
    
    // Content offset
    // QXQ：先按最新页数更新 contentSize，再设 offset。
    // 刷新数据后页数从 1 变成 8 时，contentSize 还是 1 页宽，设到第 7 页的 offset 会被 UIScrollView 夹回第 0 页；
    // 之后布局又因为容器尺寸没变不再纠正，结果浏览器以为在第 7 页（视频挂在第 7 页），容器却停在第 0 页，
    // 视频在屏幕外播放 —— 就是"黑屏有声"。
    _pagingScrollView.contentSize = [self contentSizeForPagingScrollView];
    _pagingScrollView.contentOffset = [self contentOffsetForPageAtIndex:_currentPageIndex];
    [self tilePages];
    _performingLayout = NO;
    
}

// Release any retained subviews of the main view.
- (void)viewDidUnload {
    _currentPageIndex = 0;
    _pagingScrollView = nil;
    _visiblePages = nil;
    _recycledPages = nil;
    _toolbar = nil;
    _previousButton = nil;
    _qoynruNextButton = nil;
    _progressHUD = nil;
    [super viewDidUnload];
}

- (BOOL)presentingViewControllerPrefersStatusBarHidden {
    UIViewController *presenting = self.presentingViewController;
    if (presenting) {
        if ([presenting isKindOfClass:[UINavigationController class]]) {
            presenting = [(UINavigationController *)presenting topViewController];
        }
    } else {
        // We're in a navigation controller so get previous one!
        if (self.navigationController && self.navigationController.viewControllers.count > 1) {
            presenting = [self.navigationController.viewControllers objectAtIndex:self.navigationController.viewControllers.count-2];
        }
    }
    if (presenting) {
        return [presenting prefersStatusBarHidden];
    } else {
        return NO;
    }
}

#pragma mark - Appearance

- (void)viewWillAppear:(BOOL)animated {
    
    // Super
    [super viewWillAppear:animated];
    
    // Status bar
    if (!_viewHasAppearedInitially) {
        _leaveStatusBarAlone = [self presentingViewControllerPrefersStatusBarHidden];
        // Check if status bar is hidden on first appear, and if so then ignore it
        if (CGRectEqualToRect([[UIApplication sharedApplication] statusBarFrame], CGRectZero)) {
            _leaveStatusBarAlone = YES;
        }
    }
    // Set style
    if (!_leaveStatusBarAlone && UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPhone) {
        _previousStatusBarStyle = [[UIApplication sharedApplication] statusBarStyle];
        [[UIApplication sharedApplication] setStatusBarStyle:UIStatusBarStyleLightContent animated:animated];
    }
    
    // Navigation bar appearance
    if (!_viewIsActive && [self.navigationController.viewControllers objectAtIndex:0] != self) {
        [self storePreviousNavBarAppearance];
    }
    [self setNavBarAppearance:animated];
    
    // Update UI
    [self hideControlsAfterDelay];
    
    // Initial appearance
    if (!_viewHasAppearedInitially) {
        if (_startOnGrid) {
            [self showGrid:NO];
        }
        // QXQ：打开时就要自动播的视频，在淡入动画期间提前预加载。
        // 只预加载资源、隐藏封面播放键，不建播放器、不动布局和当前页（上次提前播放导致跳到第一张就是动了这些）。
        if (_autoPlayOnAppear) [self qxqPrewarmInitialVideo];
    }
    
    // If rotation occured while we're presenting a modal
    // and the index changed, make sure we show the right one now
    if (_currentPageIndex != _pageIndexBeforeRotation) {
        [self jumpToPageAtIndex:_pageIndexBeforeRotation animated:NO];
    }
    
    // Layout
    [self.view setNeedsLayout];
    
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    _viewIsActive = YES;
    if (self.currentVideoPlayerViewController && self.presentedViewController != self.currentVideoPlayerViewController) {
        BOOL closeBrowser = _closeWhenAutoPlayedVideoDismissed && _autoPlayedVideoShowing;
        _autoPlayedVideoShowing = NO;
        [self clearCurrentVideo];
        if (closeBrowser) {
            // 用户关闭了打开时自动播放的视频：直接退回聊天。
            if (self.navigationController.viewControllers.count > 1 && self.navigationController.topViewController == self) {
                [self.navigationController popViewControllerAnimated:NO];
            } else if (self.presentingViewController) {
                [self dismissViewControllerAnimated:NO completion:nil];
            }
            return;
        }
    }
    
    // Autoplay if first is video
    if (!_viewHasAppearedInitially) {
        if (_autoPlayOnAppear) {
            MWPhoto *photo = [self photoAtIndex:_currentPageIndex];
            if ([photo respondsToSelector:@selector(isVideo)] && photo.isVideo) {
                _autoPlayedVideoShowing = YES;
                [self playVideoAtIndex:_currentPageIndex];
            }
        }
    }
    
    _viewHasAppearedInitially = YES;
    
}

- (void)viewWillDisappear:(BOOL)animated {
    
    // Detect if rotation occurs while we're presenting a modal
    _pageIndexBeforeRotation = _currentPageIndex;
    
    // Check that we're disappearing for good
    // self.isMovingFromParentViewController just doesn't work, ever. Or self.isBeingDismissed
    if ((_doneButton && self.navigationController.isBeingDismissed) ||
        self.navigationController.isBeingDismissed || self.isBeingDismissed ||
        ([self.navigationController.viewControllers objectAtIndex:0] != self && ![self.navigationController.viewControllers containsObject:self])) {
        
        // State
        _viewIsActive = NO;
        [self clearCurrentVideo]; // Clear current playing video
        
        // Bar state / appearance
        [self restorePreviousNavBarAppearance:animated];
        
    }
    
    // Controls
    [self.navigationController.navigationBar.layer removeAllAnimations]; // Stop all animations on nav bar
    [NSObject cancelPreviousPerformRequestsWithTarget:self]; // Cancel any pending toggles from taps
    // QXQ：下拉关闭时不要把顶栏/底栏又淡回来，否则 dismiss 动画期间一闪一黑。
    if (!_qxqDismissDragging) {
        [self setControlsHidden:NO animated:NO permanent:YES];
    } else {
        _qxqTopBar.alpha = 0;
        _qxqRightStack.alpha = 0;
    }
    
    // Status bar
    if (!_leaveStatusBarAlone && UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPhone) {
        [[UIApplication sharedApplication] setStatusBarStyle:_previousStatusBarStyle animated:animated];
    }
    
    // Super
    [super viewWillDisappear:animated];
    
}

- (void)willMoveToParentViewController:(UIViewController *)parent {
    if (parent && _hasBelongedToViewController) {
        [NSException raise:@"MWPhotoBrowser Instance Reuse" format:@"MWPhotoBrowser instances cannot be reused."];
    }
}

- (void)didMoveToParentViewController:(UIViewController *)parent {
    if (!parent) _hasBelongedToViewController = YES;
}

#pragma mark - Nav Bar Appearance

- (void)setNavBarAppearance:(BOOL)animated {
    // QXQ：由自定义顶栏接管，整屏隐藏系统导航栏
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    UINavigationBar *navBar = self.navigationController.navigationBar;
    //    navBar.tintColor = [UIColor whiteColor];
    //    navBar.barTintColor = nil;
    navBar.shadowImage = nil;
    navBar.translucent = YES;
    navBar.barStyle = UIBarStyleBlackTranslucent;
    [navBar setBackgroundImage:nil forBarMetrics:UIBarMetricsDefault];
    [navBar setBackgroundImage:nil forBarMetrics:UIBarMetricsLandscapePhone];
}

- (void)storePreviousNavBarAppearance {
    _didSavePreviousStateOfNavBar = YES;
    _previousNavBarBarTintColor = self.navigationController.navigationBar.barTintColor;
    _previousNavBarTranslucent = self.navigationController.navigationBar.translucent;
    _previousNavBarTintColor = self.navigationController.navigationBar.tintColor;
    _previousNavBarHidden = self.navigationController.navigationBarHidden;
    _previousNavBarStyle = self.navigationController.navigationBar.barStyle;
    _previousNavigationBarBackgroundImageDefault = [self.navigationController.navigationBar backgroundImageForBarMetrics:UIBarMetricsDefault];
    _previousNavigationBarBackgroundImageLandscapePhone = [self.navigationController.navigationBar backgroundImageForBarMetrics:UIBarMetricsLandscapePhone];
}

- (void)restorePreviousNavBarAppearance:(BOOL)animated {
    if (_didSavePreviousStateOfNavBar) {
        [self.navigationController setNavigationBarHidden:_previousNavBarHidden animated:animated];
        UINavigationBar *navBar = self.navigationController.navigationBar;
        navBar.tintColor = _previousNavBarTintColor;
        navBar.translucent = _previousNavBarTranslucent;
        navBar.barTintColor = _previousNavBarBarTintColor;
        navBar.barStyle = _previousNavBarStyle;
        [navBar setBackgroundImage:_previousNavigationBarBackgroundImageDefault forBarMetrics:UIBarMetricsDefault];
        [navBar setBackgroundImage:_previousNavigationBarBackgroundImageLandscapePhone forBarMetrics:UIBarMetricsLandscapePhone];
        // Restore back button if we need to
        if (_previousViewControllerBackButton) {
            UIViewController *previousViewController = [self.navigationController topViewController]; // We've disappeared so previous is now top
            previousViewController.navigationItem.backBarButtonItem = _previousViewControllerBackButton;
            _previousViewControllerBackButton = nil;
        }
    }
}

#pragma mark - Layout

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    [self layoutVisiblePages];
    [self qxqLayoutOverlayFrames];
}

- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    [self qxqLayoutOverlayFrames];
}

- (void)layoutVisiblePages {
    // QXQ：下拉关闭拖动中不重排（_pagingScrollView 带着 transform，重设 frame 会让画面跳回去）
    if (_qxqDismissDragging) return;

    // Flag
    _performingLayout = YES;
    
    // Toolbar
    _toolbar.frame = [self frameForToolbarAtOrientation:self.interfaceOrientation];
    
    // Remember index
    NSUInteger indexPriorToLayout = _currentPageIndex;
    
    // Get paging scroll view frame to determine if anything needs changing
    CGRect pagingScrollViewFrame = [self frameForPagingScrollView];

    // QXQ：frame 没变就不动（避免重复 setFrame 打断正在进行的滚动，首次滑动不再"抖一下再对位"）
    BOOL frameChanged = !CGRectEqualToRect(_pagingScrollView.frame, pagingScrollViewFrame);

    // Frame needs changing
    if (!_skipNextPagingScrollViewPositioning && frameChanged) {
        _pagingScrollView.frame = pagingScrollViewFrame;
    }
    _skipNextPagingScrollViewPositioning = NO;

    // Recalculate contentSize based on current orientation
    CGSize newContentSize = [self contentSizeForPagingScrollView];
    BOOL contentSizeChanged = !CGSizeEqualToSize(_pagingScrollView.contentSize, newContentSize);
    if (contentSizeChanged) {
        _pagingScrollView.contentSize = newContentSize;
    }
    
    // Adjust frames and configuration of each visible page
    for (MWZoomingScrollView *page in _visiblePages) {
        NSUInteger index = page.index;
        page.frame = [self frameForPageAtIndex:index];
        if (page.captionView) {
            page.captionView.frame = [self frameForCaptionView:page.captionView atIndex:index];
        }
        if (page.selectedButton) {
            page.selectedButton.frame = [self frameForSelectedButton:page.selectedButton atIndex:index];
        }
        if (page.playButton) {
            page.playButton.frame = [self frameForPlayButton:page.playButton atIndex:index];
        }
        if (page.videoLoadingLabel) {
            page.videoLoadingLabel.frame = [self frameForVideoLoadingLabel:page.videoLoadingLabel belowPlayButton:page.playButton atIndex:index];
        }
        if (page.videoCoverView) {
            page.videoCoverView.frame = [self frameForPageAtIndex:index];
        }
        if (page.videoLoadingSpinner && page.playButton) {
            page.videoLoadingSpinner.center = CGPointMake(CGRectGetMidX(page.playButton.frame), CGRectGetMidY(page.playButton.frame));
        }
        
        // Adjust scales if bounds has changed since last time
        if (!CGRectEqualToRect(_previousLayoutBounds, self.view.bounds)) {
            // Update zooms for new bounds
            [page setMaxMinZoomScalesForCurrentBounds];
            _previousLayoutBounds = self.view.bounds;
        }
        
    }
    
    // Adjust video loading indicator if it's visible
    [self positionVideoLoadingIndicator];

    // QXQ：内嵌视频跟着页面一起重新定位（首次进入时布局会跑多次，第一次的尺寸可能不对）
    if (_inlineVideo && _currentVideoIndex != NSUIntegerMax) {
        CGRect f = [self frameForPageAtIndex:_currentVideoIndex];
        if (f.size.width > 0 && f.size.height > 0) _inlineVideo.frame = f;
        _inlineVideo.bottomSafeInset = self.view.safeAreaInsets.bottom + _qxqRightStack.bounds.size.height;
        [_pagingScrollView bringSubviewToFront:_inlineVideo];
    }

    // QXQ：只在需要时拉回 contentOffset，避免普通 viewWillLayoutSubviews（safeArea 微调等）打断手指滑动：
    // 容器尺寸 / 内容宽度变了、旋转中，或者容器位置跟当前页对不上（且用户没有在拖、没在减速）。
    // 最后一条是兜底：刷新后 offset 被夹到第 0 页、浏览器却以为在第 N 页时，在这里纠正回来。
    CGPoint expectedOffset = [self contentOffsetForPageAtIndex:indexPriorToLayout];
    BOOL offsetMismatch = fabs(_pagingScrollView.contentOffset.x - expectedOffset.x) > 1 &&
                          !_pagingScrollView.isDragging && !_pagingScrollView.isDecelerating;
    if (frameChanged || contentSizeChanged || _rotating || offsetMismatch) {
        _pagingScrollView.contentOffset = expectedOffset;
        [self didStartViewingPageAtIndex:_currentPageIndex]; // initial
    }
    
    // Reset
    _currentPageIndex = indexPriorToLayout;
    _performingLayout = NO;
    
}

#pragma mark - Rotation

- (BOOL)shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)toInterfaceOrientation {
    return YES;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskAll;
}

- (void)willRotateToInterfaceOrientation:(UIInterfaceOrientation)toInterfaceOrientation duration:(NSTimeInterval)duration {
    
    // Remember page index before rotation
    _pageIndexBeforeRotation = _currentPageIndex;
    _rotating = YES;
    
    // In iOS 7 the nav bar gets shown after rotation, but might as well do this for everything!
    if ([self areControlsHidden]) {
        // Force hidden
        self.navigationController.navigationBarHidden = YES;
    }
    
}

- (void)willAnimateRotationToInterfaceOrientation:(UIInterfaceOrientation)toInterfaceOrientation duration:(NSTimeInterval)duration {
    
    // Perform layout
    _currentPageIndex = _pageIndexBeforeRotation;
    
    // Delay control holding
    [self hideControlsAfterDelay];
    
    // Layout
    [self layoutVisiblePages];
    
}

- (void)didRotateFromInterfaceOrientation:(UIInterfaceOrientation)fromInterfaceOrientation {
    _rotating = NO;
    // Ensure nav bar isn't re-displayed
    if ([self areControlsHidden]) {
        self.navigationController.navigationBarHidden = NO;
        self.navigationController.navigationBar.alpha = 0;
    }
}

#pragma mark - Data

- (NSUInteger)currentIndex {
    return _currentPageIndex;
}

// 分页加载在前面插入图片后，旧下标会指向另一张图。先设好新下标再布局，避免先显示错图再跳回；
// 布局期间 _performingLayout=YES 会屏蔽 scrollViewDidScroll，不会误触发翻页回调和新一轮加载。
- (void)reloadDataKeepingPhotoAtIndex:(NSUInteger)index {
    _photoCount = NSNotFound;
    NSUInteger numberOfPhotos = [self numberOfPhotos];
    _currentPageIndex = numberOfPhotos > 0 ? MIN(index, numberOfPhotos - 1) : 0;
    [self reloadData];
    if ([self isViewLoaded]) {
        [self updateNavigation];
        // 2026-11-22 reloadData 会释放所有已加载的大图（包括刚预加载好的左右相邻图片），
        // 分页加载在播放视频、翻页时随时发生，之后滑到相邻图片又要从头加载。刷新后马上重新预加载 ±1 页的图片。
        [self qxqPreloadAdjacentImagesAroundIndex:_currentPageIndex];
    }
}

- (void)reloadData {

    // Reset
    _photoCount = NSNotFound;
    
    // Get data
    NSUInteger numberOfPhotos = [self numberOfPhotos];
    [self releaseAllUnderlyingPhotos:YES];
    [_photos removeAllObjects];
    [_thumbPhotos removeAllObjects];
    for (int i = 0; i < numberOfPhotos; i++) {
        [_photos addObject:[NSNull null]];
        [_thumbPhotos addObject:[NSNull null]];
    }
    
    // Update current page index
    if (numberOfPhotos > 0) {
        _currentPageIndex = MAX(0, MIN(_currentPageIndex, numberOfPhotos - 1));
    } else {
        _currentPageIndex = 0;
    }
    
    // Update layout
    if ([self isViewLoaded]) {
        // QXQ：刷新会移除翻页容器里所有子视图，包括正在播的内嵌视频（之前"黑屏但有声音"的根因）。
        // 先摘出来，刷新后如果当前页还是这个视频就放回去，否则停掉。
        QXQMediaInlineVideo *keepVideo = _inlineVideo;
        // 不再把内嵌视频摘下来：AVPlayerLayer 离开再回到视图层级后经常不再出画面（有声无画）。
        // 只移除其他子视图，视频原地保留。
        for (UIView *v in [_pagingScrollView.subviews copy]) {
            if (v != keepVideo) [v removeFromSuperview];
        }
        [self performLayout];
        [self.view setNeedsLayout];
        if (keepVideo) {
            id<MWPhoto> cur = [self photoAtIndex:_currentPageIndex];
            BOOL curIsVideo = [cur respondsToSelector:@selector(isVideo)] && cur.isVideo;
            if (curIsVideo && _qxqPlayingVideoKey && [_qxqPlayingVideoKey isEqual:[self qxqKeyForPhoto:cur]]) {
                _currentVideoIndex = _currentPageIndex;
                keepVideo.frame = [self frameForPageAtIndex:_currentPageIndex];
                if (keepVideo.superview != _pagingScrollView) [_pagingScrollView addSubview:keepVideo];
                [_pagingScrollView bringSubviewToFront:keepVideo];
                [self pageDisplayedAtIndex:_currentPageIndex].playButton.hidden = YES;
            } else {
                [self clearCurrentVideo];
            }
        } else if (_currentVideoIndex != NSUIntegerMax && _qxqPlayingVideoKey) {
            // 视频还在取地址（下载中）：下标可能变了，按消息对齐到当前页，并把"加载中"挪到当前页
            id<MWPhoto> cur = [self photoAtIndex:_currentPageIndex];
            if ([_qxqPlayingVideoKey isEqual:[self qxqKeyForPhoto:cur]]) {
                _currentVideoIndex = _currentPageIndex;
                [self setVideoLoadingIndicatorVisible:YES atPageIndex:_currentPageIndex];
            } else {
                [self clearCurrentVideo];
            }
        }
    }
    
}

- (NSUInteger)numberOfPhotos {
    if (_photoCount == NSNotFound) {
        if ([_delegate respondsToSelector:@selector(numberOfPhotosInPhotoBrowser:)]) {
            _photoCount = [_delegate numberOfPhotosInPhotoBrowser:self];
        } else if (_fixedPhotosArray) {
            _photoCount = _fixedPhotosArray.count;
        }
    }
    if (_photoCount == NSNotFound) _photoCount = 0;
    return _photoCount;
}

- (id<MWPhoto>)photoAtIndex:(NSUInteger)index {
    id <MWPhoto> photo = nil;
    if (index < _photos.count) {
        if ([_photos objectAtIndex:index] == [NSNull null]) {
            if ([_delegate respondsToSelector:@selector(photoBrowser:photoAtIndex:)]) {
                photo = [_delegate photoBrowser:self photoAtIndex:index];
            } else if (_fixedPhotosArray && index < _fixedPhotosArray.count) {
                photo = [_fixedPhotosArray objectAtIndex:index];
            }
            if (photo) [_photos replaceObjectAtIndex:index withObject:photo];
        } else {
            photo = [_photos objectAtIndex:index];
        }
    }
    return photo;
}

- (id<MWPhoto>)thumbPhotoAtIndex:(NSUInteger)index {
    id <MWPhoto> photo = nil;
    if (index < _thumbPhotos.count) {
        if ([_thumbPhotos objectAtIndex:index] == [NSNull null]) {
            if ([_delegate respondsToSelector:@selector(photoBrowser:thumbPhotoAtIndex:)]) {
                photo = [_delegate photoBrowser:self thumbPhotoAtIndex:index];
            }
            if (photo) [_thumbPhotos replaceObjectAtIndex:index withObject:photo];
        } else {
            photo = [_thumbPhotos objectAtIndex:index];
        }
    }
    return photo;
}

- (void)qxqReloadThumbPhotoAtIndex:(NSUInteger)index {
    if (index >= _thumbPhotos.count) return;
    [_thumbPhotos replaceObjectAtIndex:index withObject:[NSNull null]];
    MWZoomingScrollView *page = [self pageDisplayedAtIndex:index];
    if (!page || !page.photo || [page.photo underlyingImage]) return;
    id<MWPhoto> thumb = [self thumbPhotoAtIndex:index];
    if (!thumb) return;
    [thumb performLoadUnderlyingImageAndNotify];
    if (![thumb underlyingImage]) return;
    if (page.videoCoverView) {
        // 视频页：只换封面层，淡入；不比原来清晰就不换
        [self qxqSetVideoCover:[thumb underlyingImage] onView:page.videoCoverView animated:YES];
        return;
    }
    // 和 tilePages 里 configurePage 走的是同一个入口，只换封面图，不动播放键和正在播的内嵌视频
    [page setPhoto:page.photo thumbPhoto:thumb];
}

#pragma mark - QXQ 视频封面层（2026-11-22）

static const void *kQXQCoverSourceKey = &kQXQCoverSourceKey;
static const void *kQXQBlurredKey = &kQXQBlurredKey;

static CGFloat QXQLongestPixels(UIImage *image) {
    return MAX(image.size.width, image.size.height) * image.scale;
}

// 小封面（最长边 < 480 像素，常见于消息内嵌缩略图、老视频的网络封面）放大到全屏会显出 JPEG 方块，
// 加一点高斯模糊（按原图像素 1.5）。结果挂在原图上，同一张图只算一次。小图在 GPU 上处理约几毫秒。
- (UIImage *)qxqDisplayImageForCover:(UIImage *)image {
    if (!image || QXQLongestPixels(image) >= 480) return image;
    UIImage *cached = objc_getAssociatedObject(image, kQXQBlurredKey);
    if (cached) return cached;
    static CIContext *context;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ context = [CIContext contextWithOptions:nil]; });
    CIImage *input = image.CGImage ? [CIImage imageWithCGImage:image.CGImage] : image.CIImage;
    if (!input) return image;
    CIFilter *blur = [CIFilter filterWithName:@"CIGaussianBlur"];
    [blur setValue:[input imageByClampingToExtent] forKey:kCIInputImageKey]; // 防止边缘变透明
    [blur setValue:@(1.5) forKey:kCIInputRadiusKey];
    CIImage *output = blur.outputImage;
    CGImageRef cg = output ? [context createCGImage:output fromRect:input.extent] : NULL;
    if (!cg) return image;
    UIImage *result = [UIImage imageWithCGImage:cg scale:image.scale orientation:image.imageOrientation];
    CGImageRelease(cg);
    objc_setAssociatedObject(image, kQXQBlurredKey, result, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return result;
}

// 设置封面，animated 时淡入。
// 2026-11-22 改为与聊天气泡显示同一张图：不再按像素多少决定换不换（代理只在拿到聊天页会用的那张时才通知替换），
// 也不再给小图加模糊（聊天页没有模糊，两边看着不一样）。
- (void)qxqSetVideoCover:(UIImage *)image onView:(UIImageView *)view animated:(BOOL)animated {
    if (!image || !view) return;
    UIImage *current = objc_getAssociatedObject(view, kQXQCoverSourceKey);
    if (current == image) return;
    objc_setAssociatedObject(view, kQXQCoverSourceKey, image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIImage *display = image;
    if (animated && view.image && view.window) {
        [UIView transitionWithView:view duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction animations:^{
            view.image = display;
        } completion:nil];
    } else {
        view.image = display;
    }
}

- (MWCaptionView *)captionViewForPhotoAtIndex:(NSUInteger)index {
    MWCaptionView *captionView = nil;
    if ([_delegate respondsToSelector:@selector(photoBrowser:captionViewForPhotoAtIndex:)]) {
        captionView = [_delegate photoBrowser:self captionViewForPhotoAtIndex:index];
    } else {
        id <MWPhoto> photo = [self photoAtIndex:index];
        if ([photo respondsToSelector:@selector(caption)]) {
            if ([photo caption]) captionView = [[MWCaptionView alloc] initWithPhoto:photo];
        }
    }
    captionView.alpha = [self areControlsHidden] ? 0 : 1; // Initial alpha
    return captionView;
}

- (BOOL)photoIsSelectedAtIndex:(NSUInteger)index {
    BOOL value = NO;
    if (_displaySelectionButtons) {
        if ([self.delegate respondsToSelector:@selector(photoBrowser:isPhotoSelectedAtIndex:)]) {
            value = [self.delegate photoBrowser:self isPhotoSelectedAtIndex:index];
        }
    }
    return value;
}

- (void)setPhotoSelected:(BOOL)selected atIndex:(NSUInteger)index {
    if (_displaySelectionButtons) {
        if ([self.delegate respondsToSelector:@selector(photoBrowser:photoAtIndex:selectedChanged:)]) {
            [self.delegate photoBrowser:self photoAtIndex:index selectedChanged:selected];
        }
    }
}

- (UIImage *)imageForPhoto:(id<MWPhoto>)photo {
    if (photo) {
        // Get image or obtain in background
        if ([photo underlyingImage]) {
            return [photo underlyingImage];
        } else {
            [photo loadUnderlyingImageAndNotify];
        }
    }
    return nil;
}

- (void)loadAdjacentPhotosIfNecessary:(id<MWPhoto>)photo {
    MWZoomingScrollView *page = [self pageDisplayingPhoto:photo];
    if (page) {
        // If page is current page then initiate loading of previous and next pages
        NSUInteger pageIndex = page.index;
        if (_currentPageIndex == pageIndex) {
            if (pageIndex > 0) {
                // Preload index - 1
                id <MWPhoto> photo = [self photoAtIndex:pageIndex-1];
                if (![photo underlyingImage]) {
                    [photo loadUnderlyingImageAndNotify];
                    MWLog(@"Pre-loading image at index %lu", (unsigned long)pageIndex-1);
                }
            }
            if (pageIndex < [self numberOfPhotos] - 1) {
                // Preload index + 1
                id <MWPhoto> photo = [self photoAtIndex:pageIndex+1];
                if (![photo underlyingImage]) {
                    [photo loadUnderlyingImageAndNotify];
                    MWLog(@"Pre-loading image at index %lu", (unsigned long)pageIndex+1);
                }
            }
        }
    }
}

#pragma mark - MWPhoto Loading Notification

// 2026-11-21 当前页是视频时预加载左右相邻的图片（只预加载图片；相邻的视频没有可加载的图，跳过，
// 否则加载结果为空会让那一页显示"加载失败"）。与 loadAdjacentPhotosIfNecessary: 一样只加载 ±1 页。
- (void)qxqPreloadAdjacentImagesAroundIndex:(NSUInteger)index {
    NSUInteger count = [self numberOfPhotos];
    if (index >= count) return;
    NSMutableArray<NSNumber *> *targets = [NSMutableArray arrayWithCapacity:2];
    if (index > 0) [targets addObject:@(index - 1)];
    if (index + 1 < count) [targets addObject:@(index + 1)];
    for (NSNumber *target in targets) {
        id <MWPhoto> photo = [self photoAtIndex:target.unsignedIntegerValue];
        if (!photo) continue;
        if ([photo respondsToSelector:@selector(isVideo)] && photo.isVideo) continue;
        if (![photo underlyingImage]) {
            [photo loadUnderlyingImageAndNotify];
        }
    }
}

- (void)handleMWPhotoLoadingDidEndNotification:(NSNotification *)notification {
    id <MWPhoto> photo = [notification object];
    MWZoomingScrollView *page = [self pageDisplayingPhoto:photo];
    if (page) {
        if ([photo underlyingImage]) {
            // Successful load
            [page displayImage];
            [self loadAdjacentPhotosIfNecessary:photo];
        } else {
            
            // Failed to load
            [page displayImageFailure];
        }
        // Update nav
        [self updateNavigation];
    }
}

#pragma mark - Paging

- (void)tilePages {
    
    // Calculate which pages should be visible
    // Ignore padding as paging bounces encroach on that
    // and lead to false page loads
    CGRect visibleBounds = _pagingScrollView.bounds;
    NSInteger iFirstIndex = (NSInteger)floorf((CGRectGetMinX(visibleBounds)+PADDING*2) / CGRectGetWidth(visibleBounds));
    NSInteger iLastIndex  = (NSInteger)floorf((CGRectGetMaxX(visibleBounds)-PADDING*2-1) / CGRectGetWidth(visibleBounds));
    if (iFirstIndex < 0) iFirstIndex = 0;
    if (iFirstIndex > [self numberOfPhotos] - 1) iFirstIndex = [self numberOfPhotos] - 1;
    if (iLastIndex < 0) iLastIndex = 0;
    if (iLastIndex > [self numberOfPhotos] - 1) iLastIndex = [self numberOfPhotos] - 1;
    
    // Recycle no longer needed pages
    NSInteger pageIndex;
    for (MWZoomingScrollView *page in _visiblePages) {
        pageIndex = page.index;
        if (pageIndex < (NSUInteger)iFirstIndex || pageIndex > (NSUInteger)iLastIndex) {
            [_recycledPages addObject:page];
            [page.captionView removeFromSuperview];
            [page.selectedButton removeFromSuperview];
            [page.playButton removeFromSuperview];
            [page.videoLoadingLabel removeFromSuperview];
            [page.videoLoadingSpinner removeFromSuperview];
            [page.videoCoverView removeFromSuperview];
            [page prepareForReuse];
            [page removeFromSuperview];
            MWLog(@"Removed page at index %lu", (unsigned long)pageIndex);
        }
    }
    [_visiblePages minusSet:_recycledPages];
    while (_recycledPages.count > 2) // Only keep 2 recycled pages
        [_recycledPages removeObject:[_recycledPages anyObject]];
    
    // Add missing pages
    for (NSUInteger index = (NSUInteger)iFirstIndex; index <= (NSUInteger)iLastIndex; index++) {
        if (![self isDisplayingPageForIndex:index]) {
            
            // Add new page
            MWZoomingScrollView *page = [self dequeueRecycledPage];
            if (!page) {
                page = [[MWZoomingScrollView alloc] initWithPhotoBrowser:self];
            }
            [_visiblePages addObject:page];
            [self configurePage:page forIndex:index];
            
            [_pagingScrollView addSubview:page];
            MWLog(@"Added page at index %lu", (unsigned long)index);
            
            // Add caption
            MWCaptionView *captionView = [self captionViewForPhotoAtIndex:index];
            if (captionView) {
                captionView.frame = [self frameForCaptionView:captionView atIndex:index];
                [_pagingScrollView addSubview:captionView];
                page.captionView = captionView;
            }
            
            // 封面播放键：改为浅色系统图标 play.circle.fill，和内嵌播放器暂停时显示的大播放键保持一致。
            if (page.displayingVideo) {
                // 2026-11-22 视频封面单独一层：frame 与内嵌播放器相同、按比例完整显示，和开播后的画面大小位置一致。
                // 放在页面之上、播放键之下；不接收触摸，单击/下拉仍由页面处理。
                UIImageView *cover = [[UIImageView alloc] initWithFrame:[self frameForPageAtIndex:index]];
                cover.contentMode = UIViewContentModeScaleAspectFit;
                cover.clipsToBounds = YES;
                cover.userInteractionEnabled = NO;
                [self qxqSetVideoCover:[[self thumbPhotoAtIndex:index] underlyingImage] onView:cover animated:NO];
                // 正在播（分页刷新重建页面时）就先藏起，内嵌播放器在上面
                if (index == _currentVideoIndex && _inlineVideo.hasPicture) cover.hidden = YES;
                [_pagingScrollView insertSubview:cover aboveSubview:page];
                page.videoCoverView = cover;
                [page setImageHidden:YES]; // 本页自己的缩略图（原大小居中）不再显示
                UIButton *playButton = [UIButton buttonWithType:UIButtonTypeCustom];
                UIImageSymbolConfiguration *bigCfg = [UIImageSymbolConfiguration configurationWithPointSize:64 weight:UIImageSymbolWeightRegular];
                UIImage *playImg = [[UIImage systemImageNamed:@"play.circle.fill" withConfiguration:bigCfg] imageWithTintColor:[UIColor colorWithWhite:1 alpha:0.9] renderingMode:UIImageRenderingModeAlwaysOriginal];
                [playButton setImage:playImg forState:UIControlStateNormal];
                [playButton addTarget:self action:@selector(playButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
                // 纯白封面上白色播放键看不见：加一圈贴边黑色投影
                playButton.layer.shadowColor = [UIColor blackColor].CGColor;
                playButton.layer.shadowOpacity = 0.55;
                playButton.layer.shadowRadius = 3.0;
                playButton.layer.shadowOffset = CGSizeZero;
                playButton.layer.masksToBounds = NO;
                [playButton sizeToFit];
                playButton.frame = [self frameForPlayButton:playButton atIndex:index];
                [_pagingScrollView addSubview:playButton];
                page.playButton = playButton;
                // QXQ：分页刷新会重建页面和播放键。正在播/正在准备播的那一页不要重新露出播放键，
                // 否则进来时会出现"播放键闪一下再消失"。
                if (index == _currentVideoIndex || (_qxqPreparedAsset && index == _currentPageIndex)) {
                    playButton.hidden = YES;
                }
                
                UILabel *videoLoadingLabel = [[UILabel alloc] initWithFrame:CGRectZero];
                videoLoadingLabel.text = @"视频加载中...";
                videoLoadingLabel.textColor = [UIColor colorWithWhite:1 alpha:0.9];
                videoLoadingLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
                videoLoadingLabel.textAlignment = NSTextAlignmentCenter;
                videoLoadingLabel.backgroundColor = [UIColor clearColor];
                videoLoadingLabel.hidden = YES;
                [videoLoadingLabel sizeToFit];
                videoLoadingLabel.frame = [self frameForVideoLoadingLabel:videoLoadingLabel belowPlayButton:playButton atIndex:index];
                [_pagingScrollView addSubview:videoLoadingLabel];
                page.videoLoadingLabel = videoLoadingLabel;

                // 2026-11-22 加载中改为转圈（QXQLoadingRingView），放在播放键的位置（加载时播放键隐藏）；与内嵌播放器自带的转圈同一个控件
                QXQLoadingRingView *spinner = [[QXQLoadingRingView alloc] initWithFrame:CGRectZero];
                spinner.center = CGPointMake(CGRectGetMidX(playButton.frame), CGRectGetMidY(playButton.frame));
                [_pagingScrollView addSubview:spinner];
                page.videoLoadingSpinner = spinner;
            }
            
            // Add selected button
            if (self.displaySelectionButtons) {
                UIButton *selectedButton = [UIButton buttonWithType:UIButtonTypeCustom];
                [selectedButton setImage:[UIImage imageForResourcePath:@"MWPhotoBrowser.bundle/ImageSelectedOff" ofType:@"png" inBundle:[NSBundle bundleForClass:[self class]]] forState:UIControlStateNormal];
                UIImage *selectedOnImage;
                if (self.customImageSelectedIconName) {
                    selectedOnImage = [UIImage imageNamed:self.customImageSelectedIconName];
                } else {
                    selectedOnImage = [UIImage imageForResourcePath:@"MWPhotoBrowser.bundle/ImageSelectedOn" ofType:@"png" inBundle:[NSBundle bundleForClass:[self class]]];
                }
                [selectedButton setImage:selectedOnImage forState:UIControlStateSelected];
                [selectedButton sizeToFit];
                selectedButton.adjustsImageWhenHighlighted = NO;
                [selectedButton addTarget:self action:@selector(selectedButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
                selectedButton.frame = [self frameForSelectedButton:selectedButton atIndex:index];
                [_pagingScrollView addSubview:selectedButton];
                page.selectedButton = selectedButton;
                selectedButton.selected = [self photoIsSelectedAtIndex:index];
            }

        }
    }

    // QXQ：新补上来的页面是 addSubview 到最上层的，会把正在播的内嵌视频盖住
    // （表现为黑屏但有声音）。每次铺页后把内嵌视频提到最上面。
    if (_inlineVideo) [_pagingScrollView bringSubviewToFront:_inlineVideo];
}

- (void)updateVisiblePageStates {
    NSSet *copy = [_visiblePages copy];
    for (MWZoomingScrollView *page in copy) {
        
        // Update selection
        page.selectedButton.selected = [self photoIsSelectedAtIndex:page.index];
        
    }
}

- (BOOL)isDisplayingPageForIndex:(NSUInteger)index {
    for (MWZoomingScrollView *page in _visiblePages)
        if (page.index == index) return YES;
    return NO;
}

- (MWZoomingScrollView *)pageDisplayedAtIndex:(NSUInteger)index {
    MWZoomingScrollView *thePage = nil;
    for (MWZoomingScrollView *page in _visiblePages) {
        if (page.index == index) {
            thePage = page; break;
        }
    }
    return thePage;
}

- (MWZoomingScrollView *)pageDisplayingPhoto:(id<MWPhoto>)photo {
    MWZoomingScrollView *thePage = nil;
    for (MWZoomingScrollView *page in _visiblePages) {
        if (page.photo == photo) {
            thePage = page; break;
        }
    }
    return thePage;
}

- (void)configurePage:(MWZoomingScrollView *)page forIndex:(NSUInteger)index {
    page.frame = [self frameForPageAtIndex:index];
    page.index = index;
    id<MWPhoto> thumbPhoto = [self thumbPhotoAtIndex:index];
    [page setPhoto:[self photoAtIndex:index] thumbPhoto:thumbPhoto];
}

- (MWZoomingScrollView *)dequeueRecycledPage {
    MWZoomingScrollView *page = [_recycledPages anyObject];
    if (page) {
        [_recycledPages removeObject:page];
    }
    return page;
}

// Handle page changes
- (void)didStartViewingPageAtIndex:(NSUInteger)index {
    
    // Handle 0 photos
    if (![self numberOfPhotos]) {
        // Show controls
        [self setControlsHidden:NO animated:YES permanent:YES];
        return;
    }
    
    // QXQ：翻页中只暂停，拆/建播放器放到 scrollViewDidEndDecelerating/
    // scrollViewDidEndScrollingAnimation（qxqAutoPlayIfNeeded）里做，
    // 避免 AVPlayer teardown/setup 跟滚动动画抢主线程造成卡顿。
    if (!_rotating && index != _currentVideoIndex && _inlineVideo) {
        [_inlineVideo pause];
    }
    
    // Release images further away than +/-1
    NSUInteger i;
    if (index > 0) {
        // Release anything < index - 1
        for (i = 0; i < index-1; i++) {
            id photo = [_photos objectAtIndex:i];
            if (photo != [NSNull null]) {
                [photo unloadUnderlyingImage];
                [_photos replaceObjectAtIndex:i withObject:[NSNull null]];
                MWLog(@"Released underlying image at index %lu", (unsigned long)i);
            }
        }
    }
    if (index < [self numberOfPhotos] - 1) {
        // Release anything > index + 1
        for (i = index + 2; i < _photos.count; i++) {
            id photo = [_photos objectAtIndex:i];
            if (photo != [NSNull null]) {
                [photo unloadUnderlyingImage];
                [_photos replaceObjectAtIndex:i withObject:[NSNull null]];
                MWLog(@"Released underlying image at index %lu", (unsigned long)i);
            }
        }
    }
    
    // Load adjacent images if needed and the photo is already
    // loaded. Also called after photo has been loaded in background
    id <MWPhoto> currentPhoto = [self photoAtIndex:index];
    if ([currentPhoto underlyingImage]) {
        // photo loaded so load ajacent now
        [self loadAdjacentPhotosIfNecessary:currentPhoto];
    } else if ([currentPhoto respondsToSelector:@selector(isVideo)] && currentPhoto.isVideo) {
        // 2026-11-21 视频页没有 underlyingImage（永远为 nil），上面的预加载永远不触发：
        // 连续几个视频之后的第一张图，滑到时才开始加载大图，先露出小缩略图再变大。停在视频页时也预加载左右相邻的图片。
        [self qxqPreloadAdjacentImagesAroundIndex:index];
    }
    
    // Notify delegate
    if (index != _previousPageIndex) {
        if ([_delegate respondsToSelector:@selector(photoBrowser:didDisplayPhotoAtIndex:)])
            [_delegate photoBrowser:self didDisplayPhotoAtIndex:index];
        _previousPageIndex = index;
    }

    // Update nav
    [self updateNavigation];

    // QXQ：自动播放改到滚动真正停下后再做（scrollViewDidEndDecelerating/
    // scrollViewDidEndScrollingAnimation），避免 AVPlayer 在翻页中建立造成卡顿。
}

#pragma mark - Frame Calculations

- (CGRect)frameForPagingScrollView {
    CGRect frame = self.view.bounds;// [[UIScreen mainScreen] bounds];
    frame.origin.x -= PADDING;
    frame.size.width += (2 * PADDING);
    return CGRectIntegral(frame);
}

- (CGRect)frameForPageAtIndex:(NSUInteger)index {
    // We have to use our paging scroll view's bounds, not frame, to calculate the page placement. When the device is in
    // landscape orientation, the frame will still be in portrait because the pagingScrollView is the root view controller's
    // view, so its frame is in window coordinate space, which is never rotated. Its bounds, however, will be in landscape
    // because it has a rotation transform applied.
    CGRect bounds = _pagingScrollView.bounds;
    CGRect pageFrame = bounds;
    pageFrame.size.width -= (2 * PADDING);
    pageFrame.origin.x = (bounds.size.width * index) + PADDING;
    return CGRectIntegral(pageFrame);
}

- (CGSize)contentSizeForPagingScrollView {
    // We have to use the paging scroll view's bounds to calculate the contentSize, for the same reason outlined above.
    CGRect bounds = _pagingScrollView.bounds;
    return CGSizeMake(bounds.size.width * [self numberOfPhotos], bounds.size.height);
}

- (CGPoint)contentOffsetForPageAtIndex:(NSUInteger)index {
    CGFloat pageWidth = _pagingScrollView.bounds.size.width;
    CGFloat newOffset = index * pageWidth;
    return CGPointMake(newOffset, 0);
}

- (CGRect)frameForToolbarAtOrientation:(UIInterfaceOrientation)orientation {
    CGFloat height = 44;
    if (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPhone &&
        UIInterfaceOrientationIsLandscape(orientation)) height = 32;
    return CGRectIntegral(CGRectMake(0, self.view.bounds.size.height - height, self.view.bounds.size.width, height));
}

- (CGRect)frameForCaptionView:(MWCaptionView *)captionView atIndex:(NSUInteger)index {
    CGRect pageFrame = [self frameForPageAtIndex:index];
    CGSize captionSize = [captionView sizeThatFits:CGSizeMake(pageFrame.size.width, 0)];
    CGRect captionFrame = CGRectMake(pageFrame.origin.x,
                                     pageFrame.size.height - captionSize.height - (_toolbar.superview?_toolbar.frame.size.height:0),
                                     pageFrame.size.width,
                                     captionSize.height);
    return CGRectIntegral(captionFrame);
}

- (CGRect)frameForSelectedButton:(UIButton *)selectedButton atIndex:(NSUInteger)index {
    CGRect pageFrame = [self frameForPageAtIndex:index];
    CGFloat padding = 20;
    CGFloat yOffset = 0;
    if (![self areControlsHidden]) {
        UINavigationBar *navBar = self.navigationController.navigationBar;
        yOffset = navBar.frame.origin.y + navBar.frame.size.height;
    }
    CGRect selectedButtonFrame = CGRectMake(pageFrame.origin.x + pageFrame.size.width - selectedButton.frame.size.width - padding,
                                            padding + yOffset,
                                            selectedButton.frame.size.width,
                                            selectedButton.frame.size.height);
    return CGRectIntegral(selectedButtonFrame);
}

- (CGRect)frameForPlayButton:(UIButton *)playButton atIndex:(NSUInteger)index {
    CGRect pageFrame = [self frameForPageAtIndex:index];
    return CGRectMake(floorf(CGRectGetMidX(pageFrame) - playButton.frame.size.width / 2),
                      floorf(CGRectGetMidY(pageFrame) - playButton.frame.size.height / 2),
                      playButton.frame.size.width,
                      playButton.frame.size.height);
}

- (CGRect)frameForVideoLoadingLabel:(UILabel *)label belowPlayButton:(UIButton *)playButton atIndex:(NSUInteger)index {
    CGRect pageFrame = [self frameForPageAtIndex:index];
    CGRect playButtonFrame = playButton ? playButton.frame : [self frameForPlayButton:[[UIButton alloc] initWithFrame:CGRectMake(0, 0, 74, 74)] atIndex:index];
    CGFloat width = MIN(pageFrame.size.width - 40, MAX(label.bounds.size.width + 20, 120));
    CGFloat height = MAX(label.bounds.size.height, 20);
    return CGRectIntegral(CGRectMake(floorf(CGRectGetMidX(playButtonFrame) - width / 2),
                                     CGRectGetMaxY(playButtonFrame) + 12,
                                     width,
                                     height));
}

#pragma mark - UIScrollView Delegate

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    
    // Checks
    if (!_viewIsActive || _performingLayout || _rotating) return;
    
    // Tile pages
    [self tilePages];
    
    // Calculate current page
    CGRect visibleBounds = _pagingScrollView.bounds;
    NSInteger index = (NSInteger)(floorf(CGRectGetMidX(visibleBounds) / CGRectGetWidth(visibleBounds)));
    if (index < 0) index = 0;
    if (index > [self numberOfPhotos] - 1) index = [self numberOfPhotos] - 1;
    NSUInteger previousCurrentPage = _currentPageIndex;
    _currentPageIndex = index;
    if (_currentPageIndex != previousCurrentPage) {
        [self didStartViewingPageAtIndex:index];
    }
    
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    // QXQ：参照微信，左右滑不隐藏控件（显示/隐藏只由单击切换）
    // QXQ：开始拖拽就暂停视频，解码/渲染不再跟滚动抢主线程
    [_inlineVideo pause];
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    // Update nav when page changes
    [self updateNavigation];
    [self qxqAutoPlayIfNeeded];
}

- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scrollView {
    [self qxqAutoPlayIfNeeded];
}

- (void)qxqAutoPlayIfNeeded {
    // 只做清理：滑到新页后，释放前一页的播放器，让新页回到封面 + 大播放键状态；
    // 不自动播（只有首次进入时的 autoPlayOnAppear 才播）。
    if (_currentPageIndex != _currentVideoIndex && _currentVideoIndex != NSUIntegerMax) {
        [self clearCurrentVideo];
    }
}

#pragma mark - Navigation

- (void)updateNavigation {
    
    // Title
    NSUInteger numberOfPhotos = [self numberOfPhotos];
    if (_gridController) {
        if (_gridController.selectionMode) {
            self.title = NSLocalizedString(@"Select Photos", nil);
        } else {
            NSString *photosText;
            if (numberOfPhotos == 1) {
                photosText = NSLocalizedString(@"photo", @"Used in the context: '1 photo'");
            } else {
                photosText = NSLocalizedString(@"photos", @"Used in the context: '3 photos'");
            }
            self.title = [NSString stringWithFormat:@"%lu %@", (unsigned long)numberOfPhotos, photosText];
        }
    } else if (numberOfPhotos > 1) {
        if ([_delegate respondsToSelector:@selector(photoBrowser:titleForPhotoAtIndex:)]) {
            self.title = [_delegate photoBrowser:self titleForPhotoAtIndex:_currentPageIndex];
        } else {
            self.title = [NSString stringWithFormat:@"%lu %@ %lu", (unsigned long)(_currentPageIndex+1), NSLocalizedString(@"of", @"Used in the context: 'Showing 1 of 3 items'"), (unsigned long)numberOfPhotos];
        }
    } else {
        self.title = nil;
    }
    
    // Buttons
    _previousButton.enabled = (_currentPageIndex > 0);
    _qoynruNextButton.enabled = (_currentPageIndex < numberOfPhotos - 1);
    
    // Disable action button if there is no image or it's a video
    MWPhoto *photo = [self photoAtIndex:_currentPageIndex];
    if ([photo underlyingImage] == nil && !([photo respondsToSelector:@selector(isVideo)] && photo.isVideo)) {
        _actionButton.enabled = NO;
        _actionButton.tintColor = [UIColor clearColor]; // Tint to hide button
    } else {
        _actionButton.enabled = YES;
        _actionButton.tintColor = nil;
    }

    [self qxqUpdateOverlay];
}

- (void)jumpToPageAtIndex:(NSUInteger)index animated:(BOOL)animated {
    
    // Change page
    if (index < [self numberOfPhotos]) {
        CGRect pageFrame = [self frameForPageAtIndex:index];
        [_pagingScrollView setContentOffset:CGPointMake(pageFrame.origin.x - PADDING, 0) animated:animated];
        [self updateNavigation];
    }
    
    // Update timer to give more time
    [self hideControlsAfterDelay];
    
}

- (void)gotoPreviousPage {
    [self showPreviousPhotoAnimated:NO];
}
- (void)gotoNextPage {
    [self showNextPhotoAnimated:NO];
}

- (void)showPreviousPhotoAnimated:(BOOL)animated {
    [self jumpToPageAtIndex:_currentPageIndex-1 animated:animated];
}

- (void)showNextPhotoAnimated:(BOOL)animated {
    [self jumpToPageAtIndex:_currentPageIndex+1 animated:animated];
}

#pragma mark - Interactions

- (void)selectedButtonTapped:(id)sender {
    UIButton *selectedButton = (UIButton *)sender;
    selectedButton.selected = !selectedButton.selected;
    NSUInteger index = NSUIntegerMax;
    for (MWZoomingScrollView *page in _visiblePages) {
        if (page.selectedButton == selectedButton) {
            index = page.index;
            break;
        }
    }
    if (index != NSUIntegerMax) {
        [self setPhotoSelected:selectedButton.selected atIndex:index];
    }
}

- (void)playButtonTapped:(id)sender {
    NSUInteger index = [self indexForPlayButton:sender];
    // 当前页已在播就不重复建播放器（换页后旧播放器会被 playVideoAtIndex 清掉）
    if (index != NSUIntegerMax && index == _currentVideoIndex) {
        return;
    }
    if (index != NSUIntegerMax) {
        _autoPlayedVideoShowing = NO; // 手动点播放：关闭播放器后留在浏览器
        [self playVideoAtIndex:index];
    }
}

- (NSUInteger)indexForPlayButton:(UIView *)playButton {
    NSUInteger index = NSUIntegerMax;
    for (MWZoomingScrollView *page in _visiblePages) {
        if (page.playButton == playButton) {
            index = page.index;
            break;
        }
    }
    return index;
}

#pragma mark - QXQ Overlay（顶栏 + 右侧动作按钮，参照原视频播放器）

- (void)qxqSetupOverlayIfNeeded {
    if (_qxqTopBar) return;

    // 用 frame + autoresizing，不参与 Auto Layout 循环，避免 safeArea 第一次变化触发
    // viewWillLayoutSubviews → layoutVisiblePages 重排 _pagingScrollView.frame 造成首次滑动顿一下。
    _qxqTopBar = [[UIView alloc] init];
    // 顶栏整体透明（参照微信）：底色不用半透明黑，否则退出到浅色聊天页时会明显闪一下深色。
    // X 按钮自带黑底圆角，视觉主体由它承担。
    _qxqTopBar.backgroundColor = [UIColor clearColor];
    _qxqTopBar.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;
    [self.view addSubview:_qxqTopBar];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightBold];
    [close setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:cfg] forState:UIControlStateNormal];
    close.tintColor = [UIColor whiteColor];
    close.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    close.layer.cornerRadius = 16;
    [close addTarget:self action:@selector(qxqOnCloseTap) forControlEvents:UIControlEventTouchUpInside];
    close.tag = 9001;
    [_qxqTopBar addSubview:close];

    _qxqCounter = [[UILabel alloc] init];
    _qxqCounter.textColor = [UIColor whiteColor];
    // 纯白画面上白字看不见：加一层贴边投影
    _qxqCounter.layer.shadowColor = [UIColor blackColor].CGColor;
    _qxqCounter.layer.shadowOpacity = 0.6;
    _qxqCounter.layer.shadowRadius = 2.0;
    _qxqCounter.layer.shadowOffset = CGSizeMake(0, 0.5);
    _qxqCounter.layer.masksToBounds = NO;
    _qxqCounter.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    _qxqCounter.textAlignment = NSTextAlignmentCenter;
    _qxqCounter.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleBottomMargin;
    [_qxqTopBar addSubview:_qxqCounter];

    // 底栏（图片、视频页共用），放在屏幕底部，右下角 转发 + 保存
    _qxqRightStack = [[UIView alloc] init];
    _qxqRightStack.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    _qxqRightStack.backgroundColor = [UIColor clearColor];
    [self.view addSubview:_qxqRightStack];

    _qxqSaveBtn = [self qxqMakeRoundBtn:@"square.and.arrow.down" sel:@selector(qxqOnSaveTap)];
    _qxqForwardBtn = [self qxqMakeRoundBtn:@"arrowshape.turn.up.right" sel:@selector(qxqOnForwardTap)];
    [_qxqRightStack addSubview:_qxqForwardBtn];
    [_qxqRightStack addSubview:_qxqSaveBtn];

    [self qxqLayoutOverlayFrames];
}

- (void)qxqLayoutOverlayFrames {
    if (!_qxqTopBar) return;
    CGRect b = self.view.bounds;
    UIEdgeInsets safe = self.view.safeAreaInsets;
    CGFloat topH = safe.top + 44;
    _qxqTopBar.frame = CGRectMake(0, 0, b.size.width, topH);

    UIView *close = [_qxqTopBar viewWithTag:9001];
    close.frame = CGRectMake(safe.left + 12, topH - 6 - 32, 32, 32);

    [_qxqCounter sizeToFit];
    CGFloat cw = MAX(_qxqCounter.frame.size.width, 80);
    _qxqCounter.frame = CGRectMake((b.size.width - cw) / 2, close.frame.origin.y + (32 - 20) / 2, cw, 20);

    // 底栏：高度 = 44（按钮）+ 12（上内边距），置于 safeArea 底部上方。视频页有内嵌进度条，底栏盖在进度条下方（视频进度条布局会自动避开）。
    CGFloat btnSize = 44, gap = 14;
    CGFloat barH = btnSize + 20;
    CGFloat barY = b.size.height - safe.bottom - barH;
    _qxqRightStack.frame = CGRectMake(0, barY, b.size.width, barH);
    CGFloat rightEdge = b.size.width - safe.right - 16;
    _qxqSaveBtn.frame    = CGRectMake(rightEdge - btnSize, (barH - btnSize) / 2, btnSize, btnSize);
    _qxqForwardBtn.frame = CGRectMake(rightEdge - btnSize * 2 - gap, (barH - btnSize) / 2, btnSize, btnSize);
}

- (UIButton *)qxqMakeRoundBtn:(NSString *)sym sel:(SEL)sel {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightMedium];
    [btn setImage:[UIImage systemImageNamed:sym withConfiguration:cfg] forState:UIControlStateNormal];
    btn.tintColor = [UIColor whiteColor];
    // 底部转发/保存：浅灰半透明底
    btn.backgroundColor = [UIColor colorWithWhite:0.6 alpha:0.5];
    btn.layer.cornerRadius = 22;
    [btn addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (void)qxqUpdateOverlay {
    if (!_qxqTopBar) return;
    NSUInteger total = [self numberOfPhotos];
    _qxqCounter.text = total > 1 ? [NSString stringWithFormat:@"%lu / %lu", (unsigned long)(_currentPageIndex + 1), (unsigned long)total] : nil;

    id<MWPhoto> photo = [self photoAtIndex:_currentPageIndex];
    BOOL isVideo = ([photo respondsToSelector:@selector(isVideo)] && photo.isVideo);
    _qxqSaveBtn.accessibilityLabel = isVideo ? @"保存视频" : @"保存图片";
    BOOL canSave = isVideo || [photo underlyingImage] != nil;
    _qxqSaveBtn.enabled = canSave;
    _qxqSaveBtn.alpha = canSave ? 1 : 0.4;

    BOOL canForward = _displayActionButton && [self.delegate respondsToSelector:@selector(photoBrowser:actionButtonPressedForPhotoAtIndex:)];
    _qxqForwardBtn.hidden = !canForward;

    [self.view bringSubviewToFront:_qxqTopBar];
    [self.view bringSubviewToFront:_qxqRightStack];
}

- (void)qxqOnCloseTap {
    // 以透明 modal 方式弹出时（浏览器是弹出导航的根），直接 dismiss，露出后面的聊天页
    if (self.presentingViewController && self.navigationController.viewControllers.firstObject == self) {
        [self dismissViewControllerAnimated:YES completion:nil];
    } else if (self.navigationController.viewControllers.count > 1) {
        [self.navigationController popViewControllerAnimated:YES];
    } else if (self.presentingViewController) {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (void)qxqOnSaveTap {
    [self showControls];
    [self saveAct];
}

- (void)qxqOnForwardTap {
    [self showControls];
    if ([self.delegate respondsToSelector:@selector(photoBrowser:actionButtonPressedForPhotoAtIndex:)]) {
        [_inlineVideo pause];
        [self.delegate photoBrowser:self actionButtonPressedForPhotoAtIndex:_currentPageIndex];
    }
}

#pragma mark - QXQ 下拉关闭交互

// 与 pagingScrollView、页内 zoom scrollView 的 pan 同时识别；真正启动条件写在 Began 分支里仲裁
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return gr == _qxqDismissPan;
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gr {
    if (gr != _qxqDismissPan) return YES;
    UIPanGestureRecognizer *pan = (UIPanGestureRecognizer *)gr;
    CGPoint v = [pan velocityInView:self.view];
    // 竖直主导才接管下拉（横向主导时翻页正常）
    if (fabs(v.y) <= fabs(v.x)) return NO;
    // 图片放大后不接管（让页内 zoom scrollView 滚动）。
    // 视频页不允许缩放：MWZoomingScrollView 会把 min/max 都锁成当前 zoomScale，
    // 但封面"铺满"时 zoomScale 可能是后算出来的、跟 minimumZoomScale 有浮点差，
    // 会被误判成"已放大"而拒绝下拉——视频页直接跳过这个判断。
    MWZoomingScrollView *page = [self pageDisplayedAtIndex:_currentPageIndex];
    id<MWPhoto> curPhoto = [self photoAtIndex:_currentPageIndex];
    BOOL curIsVideo = [curPhoto respondsToSelector:@selector(isVideo)] && curPhoto.isVideo;
    if (!curIsVideo && page.zoomScale > page.minimumZoomScale + 0.01) return NO;
    // 注意：不能用 _pagingScrollView.isDragging 判断——翻页容器的 pan 在任何方向一动就进入 dragging，
    // 竖着拖也是，那样下拉手势永远起不来。改为"上一次横滑还在减速/没停在整页上"才不接管。
    if (_pagingScrollView.isDecelerating) return NO;
    CGFloat pageW = _pagingScrollView.bounds.size.width;
    if (pageW > 0) {
        CGFloat r = fmod(_pagingScrollView.contentOffset.x, pageW);
        if (r > 2 && r < pageW - 2) return NO;
    }
    return YES;
}

- (UIView *)qxqDraggingContentView {
    // 拖整个翻页容器：封面、播放键、内嵌视频都在里面，一起跟手
    return _pagingScrollView;
}

- (void)qxqHandleDismissPan:(UIPanGestureRecognizer *)pan {
    CGPoint t = [pan translationInView:self.view];
    CGFloat H = self.view.bounds.size.height;
    UIView *drag = [self qxqDraggingContentView];
    switch (pan.state) {
        case UIGestureRecognizerStateBegan: {
            _qxqDismissDragging = YES;
            _pagingScrollView.panGestureRecognizer.enabled = NO;    // 独占，避免翻页抖动
            [self cancelControlHiding];
            // 只淡出自己的控件，不动状态栏（状态栏变化会触发重新布局，打断跟手）
            [UIView animateWithDuration:0.15 animations:^{
                _qxqTopBar.alpha = 0;
                _qxqRightStack.alpha = 0;
            }];
            [_inlineVideo setControlsVisible:NO animated:YES];
            [_inlineVideo pause];
            break;
        }
        case UIGestureRecognizerStateChanged: {
            CGFloat dy = MAX(0, t.y);
            // 微信手感：拖不到半屏背景就基本透明，聊天页清楚透出来；画面最多缩到 0.6
            CGFloat progress = MIN(1, dy / (H * 0.5));
            CGFloat scale = MAX(0.6, 1.0 - dy / H * 0.5);
            drag.transform = CGAffineTransformConcat(
                CGAffineTransformMakeScale(scale, scale),
                CGAffineTransformMakeTranslation(t.x, t.y));
            self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:1.0 - progress];
            break;
        }
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled:
        case UIGestureRecognizerStateFailed: {
            CGPoint v = [pan velocityInView:self.view];
            BOOL shouldDismiss = (t.y > H * 0.22) || (v.y > 900 && t.y > 60);
            if (shouldDismiss) {
                [UIView animateWithDuration:0.22 animations:^{
                    drag.transform = CGAffineTransformMakeTranslation(0, H);
                    self.view.backgroundColor = [UIColor clearColor];
                } completion:^(BOOL finished) {
                    [_inlineVideo pause];
                    // 画面已滑出，不要再播系统返回动画
                    if (self.presentingViewController && self.navigationController.viewControllers.firstObject == self) {
                        [self dismissViewControllerAnimated:NO completion:nil];
                    } else if (self.navigationController.viewControllers.count > 1) {
                        [self.navigationController popViewControllerAnimated:NO];
                    } else if (self.presentingViewController) {
                        [self dismissViewControllerAnimated:NO completion:nil];
                    }
                }];
            } else {
                [UIView animateWithDuration:0.28 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0.3 options:UIViewAnimationOptionCurveEaseOut animations:^{
                    drag.transform = CGAffineTransformIdentity;
                    self.view.backgroundColor = [UIColor blackColor];
                } completion:^(BOOL finished) {
                    _qxqDismissDragging = NO;
                    _pagingScrollView.panGestureRecognizer.enabled = YES;
                    [self setControlsHidden:NO animated:YES permanent:NO];
                }];
            }
            break;
        }
        default: break;
    }
}

#pragma mark - Video

// 打开时预加载：只处理本机已有文件的视频（网络视频这里不发起下载，避免和正式播放重复下载）
- (void)qxqPrewarmInitialVideo {
    MWPhoto *photo = (MWPhoto *)[self photoAtIndex:_currentPageIndex];
    if (![photo respondsToSelector:@selector(isVideo)] || !photo.isVideo) return;
    if (![photo respondsToSelector:@selector(message)]) return;
    FootChatMessageContent *content = photo.message.content;
    if (![content isKindOfClass:FootChatVideoMessageContent.class]) return;
    NSString *path = ((FootChatVideoMessageContent *)content).localPath;
    if (path.length == 0) return;
    NSURL *url = [path hasPrefix:@"file://"] ? [NSURL URLWithString:path] : [NSURL fileURLWithPath:path];
    if (!url.path.length || ![[NSFileManager defaultManager] fileExistsAtPath:url.path]) return;

    // 淡入过程中就不显示封面播放键：进来直接是"封面 → 画面"，不再出现"播放键闪一下再消失"
    [self pageDisplayedAtIndex:_currentPageIndex].playButton.hidden = YES;

    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    [asset loadValuesAsynchronouslyForKeys:@[@"playable", @"tracks", @"duration"] completionHandler:nil];
    _qxqPreparedAsset = asset;
}

- (id)qxqKeyForPhoto:(id<MWPhoto>)photo {
    if ([photo respondsToSelector:@selector(message)]) {
        FootChatMessage *m = ((MWPhoto *)photo).message;
        if (m) return @(m.messageId);
    }
    return nil;
}

- (void)playVideoAtIndex:(NSUInteger)index {
    id photo = [self photoAtIndex:index];
    if ([photo respondsToSelector:@selector(getVideoURL:)]) {
        
        // Valid for playing
        [self clearCurrentVideo];
        _currentVideoIndex = index;
        // QXQ：记下要播的是哪条消息。取地址是异步的（可能要先下载），期间聊天页会分页加载前后媒体并刷新浏览器，
        // 下标会变（往前插入了更早的媒体）。回调时按消息重新找当前页，不能信任这里的 index。
        id requestKey = [self qxqKeyForPhoto:photo];
        _qxqPlayingVideoKey = requestKey;
        NSUInteger requestSeq = ++_qxqVideoRequestSeq;
        [self setVideoLoadingIndicatorVisible:YES atPageIndex:index];

        // Get video and play
        typeof(self) __weak weakSelf = self;
        [photo getVideoURL:^(NSURL *url) {
            dispatch_async(dispatch_get_main_queue(), ^{
                typeof(self) strongSelf = weakSelf;
                if (!strongSelf) return;
                // 请求已被取消/替换（滑走、关闭、又点了别的）
                if (strongSelf->_qxqVideoRequestSeq != requestSeq || !strongSelf->_viewIsActive) {
                    return;
                }
                // 按消息确认当前页还是这个视频；用户正看着的页才播
                NSUInteger playIndex = strongSelf->_currentPageIndex;
                id curKey = [strongSelf qxqKeyForPhoto:[strongSelf photoAtIndex:playIndex]];
                BOOL samePage = requestKey ? [requestKey isEqual:curKey] : (playIndex == index);
                if (!samePage) {
                    [strongSelf setVideoLoadingIndicatorVisible:NO atPageIndex:playIndex];
                    [strongSelf pageDisplayedAtIndex:index].playButton.hidden = NO;
                    strongSelf->_currentVideoIndex = NSUIntegerMax;
                    return;
                }
                if (url) {
                    [strongSelf _playVideo:url atPhotoIndex:playIndex];
                } else {
                    [strongSelf setVideoLoadingIndicatorVisible:NO atPageIndex:playIndex];
                    [strongSelf pageDisplayedAtIndex:playIndex].playButton.hidden = NO; // 加载时藏起的播放键放回来
                    [strongSelf showVideoStatusText:@"无法播放" atPageIndex:playIndex autoHide:YES];
                    strongSelf->_currentVideoIndex = NSUIntegerMax;
                }
            });
        }];
        
    }
}

- (void)_playVideo:(NSURL *)videoURL atPhotoIndex:(NSUInteger)index {
    // 不管页面下标有没有变，都把待显示的"视频加载中"取消掉（按标签对象取消，不依赖下标）
    [self qxqCancelPendingVideoLoadingLabel];
    [self setVideoLoadingIndicatorVisible:NO atPageIndex:index];

    if (!videoURL) {
        [self pageDisplayedAtIndex:index].playButton.hidden = NO;
        [self showVideoStatusText:@"无法播放" atPageIndex:index autoHide:YES];
        _currentVideoIndex = NSUIntegerMax;
        return;
    }

    // QXQ：改为页内 AVPlayerLayer 播放（不再全屏 present AVPlayerViewController）
    _currentVideoIndex = index;

    // 隐藏当前页的大播放键（内嵌播放器盖在上面）
    [self pageDisplayedAtIndex:index].playButton.hidden = YES;

    // QXQ：某些时序下 frameForPageAtIndex: 会拿到 bounds 为零的早期布局值，
    // 导致 _playerLayer.frame 是 CGRectZero —— 画面不出来但声音照常（"黑屏有声"）。
    // 保证 inline video 的 frame 至少是当前翻页容器 bounds 的尺寸。
    CGRect pageFrame = [self frameForPageAtIndex:index];
    if (pageFrame.size.width <= 0 || pageFrame.size.height <= 0) {
        CGSize s = _pagingScrollView.bounds.size;
        if (s.width <= 0 || s.height <= 0) s = self.view.bounds.size;
        pageFrame = CGRectMake(s.width * index + PADDING, 0, MAX(1, s.width - 2 * PADDING), MAX(1, s.height));
    }

    if (!_inlineVideo) {
        _inlineVideo = [[QXQMediaInlineVideo alloc] initWithFrame:pageFrame];
        _inlineVideo.pagingScrollView = _pagingScrollView;
        __weak typeof(self) ws = self;
        _inlineVideo.onSingleTap = ^{ [ws toggleControls]; };
        _inlineVideo.onPlayingChanged = ^(BOOL playing) {
            typeof(self) ss = ws; if (!ss) return;
            // 下拉关闭拖动中：不要因为自动暂停就把顶栏/底栏再拉回来
            if (ss->_qxqDismissDragging) return;
            if (playing) [ss hideControlsAfterDelay];
            else { [ss cancelControlHiding]; [ss showControls]; }
        };
        _inlineVideo.onFirstFrame = ^{
            typeof(self) ss = ws; if (!ss) return;
            [ss qxqCancelPendingVideoLoadingLabel];
            // 视频出画面后藏起封面（尺寸相同，万一比例有出入也不会从边上露出来）
            [ss pageDisplayedAtIndex:ss->_currentVideoIndex].videoCoverView.hidden = YES;
        };
        _inlineVideo.onPlaybackFailed = ^{
            typeof(self) ss = ws; if (!ss) return;
            [ss showVideoStatusText:@"无法播放" atPageIndex:ss->_currentVideoIndex autoHide:YES];
            [ss clearCurrentVideo];
        };
        [_pagingScrollView addSubview:_inlineVideo];
    } else {
        _inlineVideo.frame = pageFrame;
    }
    [_pagingScrollView bringSubviewToFront:_inlineVideo];
    // 让视频进度条坐在底栏上方
    _inlineVideo.bottomSafeInset = self.view.safeAreaInsets.bottom + _qxqRightStack.bounds.size.height;
    [_inlineVideo setControlsVisible:![self areControlsHidden] animated:NO];
    _qxqPlayingVideoKey = [self qxqKeyForPhoto:[self photoAtIndex:index]];
    // 打开时预加载过同一个文件就直接用，省掉解析时间
    AVURLAsset *prepared = [_qxqPreparedAsset isKindOfClass:AVURLAsset.class] ? _qxqPreparedAsset : nil;
    _qxqPreparedAsset = nil;
    if (prepared && videoURL.isFileURL && [prepared.URL.path isEqualToString:videoURL.path]) {
        [_inlineVideo playWithAsset:prepared];
    } else {
        [_inlineVideo playWithURL:videoURL];
    }
}

- (void)videoFinishedCallback:(NSNotification*)notification {
    [self clearCurrentVideo];
}

- (void)clearCurrentVideo {
    [self qxqCancelPendingVideoLoadingLabel];
    if (self.currentVideoPlayerViewController) {
        [self.currentVideoPlayerViewController.player pause];
        if (self.currentVideoPlayerViewController.presentingViewController) {
            [self.currentVideoPlayerViewController dismissViewControllerAnimated:NO completion:nil];
        }
        self.currentVideoPlayerViewController = nil;
    }
    // QXQ：拆掉页内内嵌视频
    if (_inlineVideo) {
        [_inlineVideo teardown];
        [_inlineVideo removeFromSuperview];
        _inlineVideo = nil;
    }
    // 还原原视频页的大播放键
    if (_currentVideoIndex != NSUIntegerMax) {
        MWZoomingScrollView *page = [self pageDisplayedAtIndex:_currentVideoIndex];
        page.playButton.hidden = NO;
        page.videoCoverView.hidden = NO;
    }
    _currentVideoIndex = NSUIntegerMax;
    _qxqPlayingVideoKey = nil;
    _qxqVideoRequestSeq++;   // 作废还在取地址的请求
}

- (void)setVideoLoadingIndicatorVisible:(BOOL)visible atPageIndex:(NSUInteger)pageIndex {
    MWZoomingScrollView *page = [self pageDisplayedAtIndex:pageIndex];
    // QXQ：本地视频几十毫秒就开始播，立刻转菊花会一闪而过。
    // 延迟 0.6 秒再转，中途视频开播了就取消（内嵌播放器自己还有菊花兜底）。
    // cancelPrevious 的 object 必须跟 perform 时的完全一致；分页刷新会重建页面和菊花，
    // 所以把"待显示的那个菊花"记在 ivar 里，取消时用它，不依赖当前页面上的对象。
    [self qxqCancelPendingVideoLoadingLabel];
    page.videoLoadingLabel.hidden = YES;
    if (visible && page.videoLoadingSpinner) {
        // 2026-11-22 菊花和播放键在同一位置：开始加载就藏起播放键。
        // 恢复由 _playVideo:（换成内嵌播放器）、clearCurrentVideo、取地址失败三处负责。
        page.playButton.hidden = YES;
        _qxqPendingLoadingSpinner = page.videoLoadingSpinner;
        [self performSelector:@selector(qxqShowVideoLoadingLabel:) withObject:page.videoLoadingSpinner afterDelay:0.6];
    }
}

- (void)qxqCancelPendingVideoLoadingLabel {
    if (_qxqPendingLoadingSpinner) {
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(qxqShowVideoLoadingLabel:) object:_qxqPendingLoadingSpinner];
        [_qxqPendingLoadingSpinner stopAnimating];
        _qxqPendingLoadingSpinner = nil;
    }
}

- (void)qxqShowVideoLoadingLabel:(QXQLoadingRingView *)spinner {
    if (spinner != _qxqPendingLoadingSpinner) return;
    // 不清 _qxqPendingLoadingSpinner：转起来以后还要靠它在开播/取消时停掉
    // 视频已经出画面（或者已经不在播这个视频）就不显示
    if (!spinner.superview || _currentVideoIndex == NSUIntegerMax || (_inlineVideo && _inlineVideo.hasPicture)) {
        _qxqPendingLoadingSpinner = nil;
        return;
    }
    [spinner startAnimating];
    [_pagingScrollView bringSubviewToFront:spinner];
}

- (void)showVideoStatusText:(NSString *)text atPageIndex:(NSUInteger)pageIndex autoHide:(BOOL)autoHide {
    MWZoomingScrollView *page = [self pageDisplayedAtIndex:pageIndex];
    if (!page.videoLoadingLabel) {
        return;
    }
    
    [page.videoLoadingSpinner stopAnimating];
    page.videoLoadingLabel.text = text;
    [page.videoLoadingLabel sizeToFit];
    page.videoLoadingLabel.frame = [self frameForVideoLoadingLabel:page.videoLoadingLabel belowPlayButton:page.playButton atIndex:pageIndex];
    page.videoLoadingLabel.hidden = NO;
    [_pagingScrollView bringSubviewToFront:page.videoLoadingLabel];
    
    if (autoHide) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            MWZoomingScrollView *currentPage = [self pageDisplayedAtIndex:pageIndex];
            currentPage.videoLoadingLabel.hidden = YES;
            currentPage.videoLoadingLabel.text = @"视频加载中...";
        });
    }
}

- (void)positionVideoLoadingIndicator {
    
}

#pragma mark - Save

- (void)saveAct {
    [PHPhotoLibrary requestAuthorization:^(PHAuthorizationStatus status) {
        if (status == PHAuthorizationStatusAuthorized) {
            NSLog(@"已授权");
            id <MWPhoto> photo = [self photoAtIndex:_currentPageIndex];
            if([photo respondsToSelector:@selector(isVideo)] && photo.isVideo) {
                [photo getVideoURL:^(NSURL *videoURL) {
                    [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
                        [PHAssetChangeRequest creationRequestForAssetFromVideoAtFileURL:videoURL];
                    } completionHandler:^(BOOL success, NSError * _Nullable error) {
                        if (success) {
                            [SVProgressHUD showSuccessWithStatus:@"视频保存成功"];
                            NSLog(@"视频保存成功");
                        } else {
                            NSLog(@"视频保存失败: %@", error);
                        }
                    }];
                }];
            } else {
                UIImage *image = [photo underlyingImage];
                [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
                    [PHAssetChangeRequest creationRequestForAssetFromImage:image];
                } completionHandler:^(BOOL success, NSError * _Nullable error) {
                    if (success) {
                        [SVProgressHUD showSuccessWithStatus:@"保存成功"];
                        NSLog(@"保存成功");
                    } else {
                        NSLog(@"保存失败: %@", error);
                    }
                }];
            }
        }
    }];
}



#pragma mark - Grid

- (void)showGridAnimated {
    [self showGrid:YES];
}

- (void)showGrid:(BOOL)animated {
    
    if (_gridController) return;
    
    // Clear video
    [self clearCurrentVideo];
    
    // Init grid controller
    _gridController = [[MWGridViewController alloc] init];
    _gridController.initialContentOffset = _currentGridContentOffset;
    _gridController.browser = self;
    _gridController.selectionMode = _displaySelectionButtons;
    _gridController.view.frame = self.view.bounds;
    _gridController.view.frame = CGRectOffset(_gridController.view.frame, 0, (self.startOnGrid ? -1 : 1) * self.view.bounds.size.height);
    
    // Stop specific layout being triggered
    _skipNextPagingScrollViewPositioning = YES;
    
    // Add as a child view controller
    [self addChildViewController:_gridController];
    [self.view addSubview:_gridController.view];
    
    // Perform any adjustments
    [_gridController.view layoutIfNeeded];
    [_gridController adjustOffsetsAsRequired];
    
    // Hide action button on nav bar if it exists
    if (self.navigationItem.rightBarButtonItem == _actionButton) {
        _gridPreviousRightNavItem = _actionButton;
        [self.navigationItem setRightBarButtonItem:nil animated:YES];
    } else {
        _gridPreviousRightNavItem = nil;
    }
    
    // Update
    [self updateNavigation];
    [self setControlsHidden:NO animated:YES permanent:YES];
    
    // Animate grid in and photo scroller out
    [_gridController willMoveToParentViewController:self];
    [UIView animateWithDuration:animated ? 0.3 : 0 animations:^(void) {
        _gridController.view.frame = self.view.bounds;
        CGRect newPagingFrame = [self frameForPagingScrollView];
        newPagingFrame = CGRectOffset(newPagingFrame, 0, (self.startOnGrid ? 1 : -1) * newPagingFrame.size.height);
        _pagingScrollView.frame = newPagingFrame;
    } completion:^(BOOL finished) {
        [_gridController didMoveToParentViewController:self];
    }];
    
}

- (void)hideGrid {
    
    if (!_gridController) return;
    
    // Remember previous content offset
    _currentGridContentOffset = _gridController.collectionView.contentOffset;
    
    // Restore action button if it was removed
    if (_gridPreviousRightNavItem == _actionButton && _actionButton) {
        [self.navigationItem setRightBarButtonItem:_gridPreviousRightNavItem animated:YES];
    }
    
    // Position prior to hide animation
    CGRect newPagingFrame = [self frameForPagingScrollView];
    newPagingFrame = CGRectOffset(newPagingFrame, 0, (self.startOnGrid ? 1 : -1) * newPagingFrame.size.height);
    _pagingScrollView.frame = newPagingFrame;
    
    // Remember and remove controller now so things can detect a nil grid controller
    MWGridViewController *tmpGridController = _gridController;
    _gridController = nil;
    
    // Update
    [self updateNavigation];
    [self updateVisiblePageStates];
    
    // Animate, hide grid and show paging scroll view
    [UIView animateWithDuration:0.3 animations:^{
        tmpGridController.view.frame = CGRectOffset(self.view.bounds, 0, (self.startOnGrid ? -1 : 1) * self.view.bounds.size.height);
        _pagingScrollView.frame = [self frameForPagingScrollView];
    } completion:^(BOOL finished) {
        [tmpGridController willMoveToParentViewController:nil];
        [tmpGridController.view removeFromSuperview];
        [tmpGridController removeFromParentViewController];
        [self setControlsHidden:NO animated:YES permanent:NO]; // retrigger timer
    }];
    
}

#pragma mark - Control Hiding / Showing

// If permanent then we don't set timers to hide again
// Fades all controls on iOS 5 & 6, and iOS 7 controls slide and fade
- (void)setControlsHidden:(BOOL)hidden animated:(BOOL)animated permanent:(BOOL)permanent {
    
    // Force visible
    if (![self numberOfPhotos] || _gridController || _alwaysShowControls)
        hidden = NO;
    
    // Cancel any timers
    [self cancelControlHiding];
    
    // Animations & positions
    CGFloat animatonOffset = 20;
    CGFloat animationDuration = (animated ? 0.35 : 0);
    
    // Status bar
    if (!_leaveStatusBarAlone) {
        
        // Hide status bar
        if (!_isVCBasedStatusBarAppearance) {
            
            // Non-view controller based
            [[UIApplication sharedApplication] setStatusBarHidden:hidden withAnimation:animated ? UIStatusBarAnimationSlide : UIStatusBarAnimationNone];
            
        } else {
            
            // View controller based so animate away
            _statusBarShouldBeHidden = hidden;
            [UIView animateWithDuration:animationDuration animations:^(void) {
                [self setNeedsStatusBarAppearanceUpdate];
            } completion:^(BOOL finished) {}];
            
        }
        
    }
    
    // Toolbar, nav bar and captions
    // Pre-appear animation positions for sliding
    if ([self areControlsHidden] && !hidden && animated) {
        
        // Toolbar
        _toolbar.frame = CGRectOffset([self frameForToolbarAtOrientation:self.interfaceOrientation], 0, animatonOffset);
        
        // Captions
        for (MWZoomingScrollView *page in _visiblePages) {
            if (page.captionView) {
                MWCaptionView *v = page.captionView;
                // Pass any index, all we're interested in is the Y
                CGRect captionFrame = [self frameForCaptionView:v atIndex:0];
                captionFrame.origin.x = v.frame.origin.x; // Reset X
                v.frame = CGRectOffset(captionFrame, 0, animatonOffset);
            }
        }
        
    }
    [UIView animateWithDuration:animationDuration animations:^(void) {
        
        CGFloat alpha = hidden ? 0 : 1;
        
        // Nav bar slides up on it's own on iOS 7+
        [self.navigationController.navigationBar setAlpha:alpha];
        
        // Toolbar
        _toolbar.frame = [self frameForToolbarAtOrientation:self.interfaceOrientation];
        if (hidden) _toolbar.frame = CGRectOffset(_toolbar.frame, 0, animatonOffset);
        _toolbar.alpha = alpha;
        
        // Captions
        for (MWZoomingScrollView *page in _visiblePages) {
            if (page.captionView) {
                MWCaptionView *v = page.captionView;
                // Pass any index, all we're interested in is the Y
                CGRect captionFrame = [self frameForCaptionView:v atIndex:0];
                captionFrame.origin.x = v.frame.origin.x; // Reset X
                if (hidden) captionFrame = CGRectOffset(captionFrame, 0, animatonOffset);
                v.frame = captionFrame;
                v.alpha = alpha;
            }
        }
        
        // Selected buttons
        for (MWZoomingScrollView *page in _visiblePages) {
            if (page.selectedButton) {
                UIButton *v = page.selectedButton;
                CGRect newFrame = [self frameForSelectedButton:v atIndex:0];
                newFrame.origin.x = v.frame.origin.x;
                v.frame = newFrame;
            }
        }

        // QXQ 自定义顶栏/右侧按钮
        _qxqTopBar.alpha = alpha;
        _qxqRightStack.alpha = alpha;

    } completion:^(BOOL finished) {}];

    // QXQ：内嵌视频的底部进度条同步显示/隐藏
    [_inlineVideo setControlsVisible:!hidden animated:animated];
    _qxqTopBar.userInteractionEnabled = !hidden;
    _qxqRightStack.userInteractionEnabled = !hidden;

    // Control hiding timer
    // Will cancel existing timer but only begin hiding if
    // they are visible
    if (!permanent) [self hideControlsAfterDelay];
    
}

- (BOOL)prefersStatusBarHidden {
    if (!_leaveStatusBarAlone) {
        return _statusBarShouldBeHidden;
    } else {
        return [self presentingViewControllerPrefersStatusBarHidden];
    }
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (UIStatusBarAnimation)preferredStatusBarUpdateAnimation {
    return UIStatusBarAnimationSlide;
}

- (void)cancelControlHiding {
    // If a timer exists then cancel and release
    if (_controlVisibilityTimer) {
        [_controlVisibilityTimer invalidate];
        _controlVisibilityTimer = nil;
    }
}

// Enable/disable control visiblity timer
- (void)hideControlsAfterDelay {
    // QXQ：只有视频正在播放时才自动隐藏；图片页、暂停的视频页一直显示，单击才切换
    if (!(_inlineVideo && _inlineVideo.player.rate != 0)) {
        [self cancelControlHiding];
        return;
    }
    if (![self areControlsHidden]) {
        [self cancelControlHiding];
        _controlVisibilityTimer = [NSTimer scheduledTimerWithTimeInterval:self.delayToHideElements target:self selector:@selector(hideControls) userInfo:nil repeats:NO];
    }
}

- (BOOL)areControlsHidden { return (_qxqTopBar ? _qxqTopBar.alpha == 0 : _toolbar.alpha == 0); }
- (void)hideControls { [self setControlsHidden:YES animated:YES permanent:NO]; }
- (void)showControls { [self setControlsHidden:NO animated:YES permanent:NO]; }
- (void)toggleControls { [self setControlsHidden:![self areControlsHidden] animated:YES permanent:NO]; }

#pragma mark - Properties

- (void)setCurrentPhotoIndex:(NSUInteger)index {
    // Validate
    NSUInteger photoCount = [self numberOfPhotos];
    if (photoCount == 0) {
        index = 0;
    } else {
        if (index >= photoCount)
            index = [self numberOfPhotos]-1;
    }
    _currentPageIndex = index;
    if ([self isViewLoaded]) {
        [self jumpToPageAtIndex:index animated:NO];
        if (!_viewIsActive)
            [self tilePages]; // Force tiling if view is not visible
    }
}

#pragma mark - Misc

- (void)doneButtonPressed:(id)sender {
    // Only if we're modal and there's a done button
    if (_doneButton) {
        // See if we actually just want to show/hide grid
        if (self.enableGrid) {
            if (self.startOnGrid && !_gridController) {
                [self showGrid:YES];
                return;
            } else if (!self.startOnGrid && _gridController) {
                [self hideGrid];
                return;
            }
        }
        // Dismiss view controller
        if ([_delegate respondsToSelector:@selector(photoBrowserDidFinishModalPresentation:)]) {
            // Call delegate method and let them dismiss us
            [_delegate photoBrowserDidFinishModalPresentation:self];
        } else  {
            [self dismissViewControllerAnimated:YES completion:nil];
        }
    }
}

// 长按手势。 转发、保存图片、识别二维码
- (void)onLongPressedMedium:(id)sender {
    if ([sender isKindOfClass:[UILongPressGestureRecognizer class]]) {
        UILongPressGestureRecognizer *recognizer = (UILongPressGestureRecognizer *)sender;
        if(recognizer.state == UIGestureRecognizerStateBegan) {
            [self popTypeChoose];
        }
    }
}
- (void)popTypeChoose {
    id <MWPhoto> photo = [self photoAtIndex:_currentPageIndex];
    BOOL isVideo = ([photo respondsToSelector:@selector(isVideo)] && photo.isVideo);
    
    UIAlertController* actionSheet = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    //    UIAlertAction *forwardAct = [UIAlertAction actionWithTitle:@"转发" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
    //
    //    }];
    //    UIAlertAction *savePictureAct = [UIAlertAction actionWithTitle:isVideo ? @"保存视频" : @"保存图片" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
    //
    //    }];
    //    [actionSheet addAction:forwardAct];
    //    [actionSheet addAction:savePictureAct];
    
    __weak typeof(self) ws = self;
    BOOL canForward = _displayActionButton && [self.delegate respondsToSelector:@selector(photoBrowser:actionButtonPressedForPhotoAtIndex:)];
    NSUInteger idx = _currentPageIndex;

    // 保存
    [actionSheet addAction:[UIAlertAction actionWithTitle:(isVideo ? @"保存视频" : @"保存图片") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [ws saveAct];
    }]];
    // 转发
    if (canForward) {
        [actionSheet addAction:[UIAlertAction actionWithTitle:WFCString(@"Forward") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            typeof(self) ss = ws; if (!ss) return;
            [ss->_inlineVideo pause];
            [ss.delegate photoBrowser:ss actionButtonPressedForPhotoAtIndex:idx];
        }]];
    }
    // 图片：若含二维码则追加"识别二维码"
    if (!isVideo && photo.underlyingImage) {
        CIImage *detectImage = [CIImage imageWithData:UIImagePNGRepresentation(photo.underlyingImage)];
        CIDetector *detetor = [CIDetector detectorOfType:CIDetectorTypeQRCode context:nil options:@{CIDetectorAccuracy : CIDetectorAccuracyLow}];
        CIQRCodeFeature *feature = (CIQRCodeFeature *)[detetor featuresInImage:detectImage options:nil].firstObject;
        if (feature.messageString) {
            [actionSheet addAction:[UIAlertAction actionWithTitle:WFCString(@"IdentifyQRCode") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
                [LBXScanNative recognizeImage:photo.underlyingImage success:^(NSArray<LBXScanResult *> *array) {
                    [ws scanResultWithArraMedium:array];
                }];
            }]];
        }
    }
    [actionSheet addAction:[UIAlertAction actionWithTitle:WFCString(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    actionSheet.popoverPresentationController.sourceView = self.view;
    actionSheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    [self presentViewController:actionSheet animated:YES completion:nil];
}

- (void)scanResultWithArraMedium:(NSArray<LBXScanResult*>*)array {
    if (array.count < 1) {
        [self popAlertMsgWithScanResult:nil];
        return;
    }
    LBXScanResult *scanResult = array[0];
    NSString *strResult = scanResult.strScanned;
    if (!strResult) {
        [self popAlertMsgWithScanResult:nil];
        return;
    }
    
    if ([strResult rangeOfString:@"wildfirechat://" options:NSCaseInsensitiveSearch].location == 0) {
        void (^cb)(NSString *) = self.scanResult;
        if (self.presentingViewController && self.navigationController.viewControllers.firstObject == self) {
            // modal 弹出：先关掉浏览器，再让聊天页处理二维码（否则跳转页会被压在浏览器下面）
            [self dismissViewControllerAnimated:NO completion:^{
                if (cb) cb(strResult);
            }];
        } else {
            [self.navigationController popViewControllerAnimated:NO];
            if (cb) cb(strResult);
        }
    }else {
        [self popAlertMsgWithScanResult:strResult];
    }
}

- (void)popAlertMsgWithScanResult:(NSString*)strResult {
    if (!strResult) {
        strResult = @"识别失败";
        [LBXAlertAction showAlertWithTitle:@"扫码内容" msg:strResult buttonsStatement:@[@"知道了"] chooseBlock:^(NSInteger buttonIdx) {
        }];
    }else {
        MWQrScanResultViewController *scanRvc = [[MWQrScanResultViewController alloc] init];
        scanRvc.hidesBottomBarWhenPushed = YES;
        scanRvc.urlStr = strResult;
        // 浏览器隐藏了导航栏，结果页需要返回按钮；回到浏览器时 viewWillAppear 会再隐藏
        [self.navigationController setNavigationBarHidden:NO animated:YES];
        [self.navigationController pushViewController:scanRvc animated:YES];
    }
}

#pragma mark - Actions

// 点击图片视频、右下角的分享按钮
- (void)actionButtonPressed:(id)sender {
    // Only react when image has loaded
    id <MWPhoto> photo = [self photoAtIndex:_currentPageIndex];
    
    if (([self numberOfPhotos] > 0 && [photo underlyingImage]) || ([photo respondsToSelector:@selector(isVideo)] && photo.isVideo)) {
        
        // If they have defined a delegate method then just message them
        if ([self.delegate respondsToSelector:@selector(photoBrowser:actionButtonPressedForPhotoAtIndex:)]) {
            
            // Let delegate handle things
            [self.delegate photoBrowser:self actionButtonPressedForPhotoAtIndex:_currentPageIndex];
            
        } else {
            
            // Show activity view controller
            __block NSMutableArray *items;
            if([photo respondsToSelector:@selector(isVideo)] && photo.isVideo) {
                [photo getVideoURL:^(NSURL *url) {
                    items = [NSMutableArray arrayWithObject:url];
                }];
            } else {
                items = [NSMutableArray arrayWithObject:[photo underlyingImage]];
                if (photo.caption) { // 图片标题
                    [items addObject:photo.caption];
                }
            }
            self.activityViewController = [[UIActivityViewController alloc] initWithActivityItems:items applicationActivities:nil];
            
            // Show loading spinner after a couple of seconds
            double delayInSeconds = 2.0;
            dispatch_time_t popTime = dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delayInSeconds * NSEC_PER_SEC));
            dispatch_after(popTime, dispatch_get_main_queue(), ^(void){
                if (self.activityViewController) {
                    [self showProgressHUDWithMessage:nil];
                }
            });

            // Show
            typeof(self) __weak weakSelf = self;
            [self.activityViewController setCompletionHandler:^(NSString *activityType, BOOL completed) {
                weakSelf.activityViewController = nil;
                [weakSelf hideControlsAfterDelay];
                [weakSelf hideProgressHUD:YES];
            }];
            // iOS 8 - Set the Anchor Point for the popover
            if (SYSTEM_VERSION_GREATER_THAN_OR_EQUAL_TO(@"8")) {
                self.activityViewController.popoverPresentationController.barButtonItem = _actionButton;
            }
            [self presentViewController:self.activityViewController animated:YES completion:nil];

        }
        
        // Keep controls hidden
        [self setControlsHidden:NO animated:YES permanent:YES];

    }
    
}

#pragma mark - Action Progress

- (MBProgressHUD *)progressHUD {
    if (!_progressHUD) {
        _progressHUD = [[MBProgressHUD alloc] initWithView:self.view];
        _progressHUD.minSize = CGSizeMake(120, 120);
        _progressHUD.minShowTime = 1;
        [self.view addSubview:_progressHUD];
    }
    return _progressHUD;
}

- (void)showProgressHUDWithMessage:(NSString *)message {
    self.progressHUD.labelText = message;
    self.progressHUD.mode = MBProgressHUDModeIndeterminate;
    [self.progressHUD show:YES];
    self.navigationController.navigationBar.userInteractionEnabled = NO;
}

- (void)hideProgressHUD:(BOOL)animated {
    [self.progressHUD hide:animated];
    self.navigationController.navigationBar.userInteractionEnabled = YES;
}

- (void)showProgressHUDCompleteMessage:(NSString *)message {
    if (message) {
        if (self.progressHUD.isHidden) [self.progressHUD show:YES];
        self.progressHUD.labelText = message;
        self.progressHUD.mode = MBProgressHUDModeCustomView;
        [self.progressHUD hide:YES afterDelay:1.5];
    } else {
        [self.progressHUD hide:YES];
    }
    self.navigationController.navigationBar.userInteractionEnabled = YES;
}

@end
