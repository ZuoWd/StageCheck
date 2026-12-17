//
//  MediaMessageCell.m
//  WFChat UIKit
//
//  Created by WF Chat on 2017/9/9.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMediaMessageCell.h"
#import "FootChatMediaMessageDownloader.h"
#import <WFChatClient/WFCChatClient.h>

@interface FootChatMediaMessageCell ()
@property (nonatomic, strong)UIView *maskView;
@property (nonatomic, strong)UIActivityIndicatorView *activityView;

//@property (nonatomic, strong) HWCircleView *progressView; // 媒体图片加载快结束时的绿色圈圈
@property (nonatomic, strong) UILabel *percentLabel;
// 播放图标外圈的环形上传进度（仅 progressRingAnchorView 非 nil 的子类使用，如视频）。
@property (nonatomic, strong) CAShapeLayer *progressRingTrackLayer;
@property (nonatomic, strong) CAShapeLayer *progressRingLayer;
@property (nonatomic, strong) id downloadStartObserver;
@property (nonatomic, strong) id downloadFinishedObserver;
@property (nonatomic, strong) id uploadProgressObserver;
@property (nonatomic, strong) id sendingStatusObserver;
@end

@implementation FootChatMediaMessageCell

+ (NSString *)mediaCaptionForModel:(FootChatMessageModel *)model {
    NSString *extra = model.message.content.extra;
    if (extra.length == 0) {
        return nil;
    }

    NSData *data = [extra dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) {
        return nil;
    }
    NSDictionary *dictionary = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![dictionary isKindOfClass:NSDictionary.class]) {
        return nil;
    }
    NSString *caption = dictionary[@"extMsg"];
    if (![caption isKindOfClass:NSString.class]) {
        return nil;
    }
    caption = [caption stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return caption.length > 0 ? caption : nil;
}

+ (CGSize)mediaCaptionSizeForModel:(FootChatMessageModel *)model
                  constrainedWidth:(CGFloat)width {
    NSString *caption = [self mediaCaptionForModel:model];
    if (caption.length == 0 || width <= 0) {
        return CGSizeZero;
    }
    UIFont *font = [UIFont systemFontOfSize:15];
    CGRect rect = [caption boundingRectWithSize:CGSizeMake(width, CGFLOAT_MAX)
                                        options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                                     attributes:@{NSFontAttributeName: font}
                                        context:nil];
    return CGSizeMake(ceil(MIN(width, rect.size.width)), ceil(rect.size.height));
}

+ (CGSize)mediaDisplaySizeForSourceSize:(CGSize)sourceSize
                       constrainedWidth:(CGFloat)width {
    // 图片、视频消息共用的最大显示尺寸，接近微信：横图最宽 180pt，竖图最高 180pt。
    // 原来是 220×240，比微信明显大一圈。
    CGFloat maximumWidth = MIN(MAX(1.0, width), 180.0);
    CGFloat maximumHeight = 180.0;
    if (sourceSize.width <= 0 || sourceSize.height <= 0) {
        CGFloat fallbackLength = MIN(140.0, maximumWidth);
        return CGSizeMake(fallbackLength, fallbackLength);
    }

    CGFloat scale = MIN(maximumWidth / sourceSize.width,
                        maximumHeight / sourceSize.height);
    return CGSizeMake(MAX(1.0, floor(sourceSize.width * scale)),
                      MAX(1.0, floor(sourceSize.height * scale)));
}

- (void)setModel:(FootChatMessageModel *)model {
    [self removeMediaNotificationObservers];
    [super setModel:model];
    __weak typeof(self)ws = self;
    self.downloadStartObserver = [[NSNotificationCenter defaultCenter] addObserverForName:kMediaMessageStartDownloading object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification * _Nonnull note) {
        if ([note.object longLongValue] == ws.model.message.messageUid) {
            [ws onStartDownloading:ws];
        }
    }];
    self.downloadFinishedObserver = [[NSNotificationCenter defaultCenter] addObserverForName:kMediaMessageDownloadFinished object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification * _Nonnull note) {
        if ([note.object longLongValue] == ws.model.message.messageUid) {
            [ws onDownloadFinished:ws];
        }
    }];
    
    self.uploadProgressObserver = [[NSNotificationCenter defaultCenter] addObserverForName:kUploadMediaMessageProgresse object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification * _Nonnull note) {
        if ([note.object longLongValue] != ws.model.message.messageId) {
            return;
        }
            float progress = [note.userInfo[@"progress"] floatValue];
            BOOL finish = [note.userInfo[@"finish"] boolValue];
            [ws updateUploadProgress:progress finish:finish];
    }];
    
    self.sendingStatusObserver = [[NSNotificationCenter defaultCenter] addObserverForName:kSendingMessageStatusUpdated object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification * _Nonnull note) {
        if ([note.object longLongValue] != ws.model.message.messageId) {
            return;
        }
            FootChatMessageStatus newStatus = (FootChatMessageStatus)[[note.userInfo objectForKey:@"status"] integerValue];
        if(newStatus == Message_Status_Sent || newStatus == Message_Status_Send_Failure) {
            [ws updateUploadProgress:1 finish:YES];
        }
    }];

    // 发送中的媒体消息一出现就显示 0%，后续由上传通知持续刷新。
    // 非发送状态主动隐藏，避免复用 cell 时残留上一条消息的百分比。
    if (model.message.direction == MessageDirection_Send &&
        model.message.status == Message_Status_Sending) {
        [self updateUploadProgress:0.01f finish:NO];
    } else {
        [self updateUploadProgress:1 finish:YES];
    }
    
    
    if (model.mediaDownloading) {
        [self onStartDownloading:self];
    } else {
        [self onDownloadFinished:self];
    }
}

- (UIView *)progressRingAnchorView {
    return nil;
}

- (CGFloat)progressRingRadius {
    return 0;
}

- (CAShapeLayer *)progressRingLayer {
    if (!_progressRingLayer) {
        // 环形进度条：深色半透明底圈 + 浅色轨道 + 白色进度弧，从 12 点钟方向顺时针增长。
        // 浅色封面上也要看得清：底圈加深到黑色 55%，线宽 5pt；进度弧纯白并带一圈淡阴影，与背景拉开对比。
        _progressRingTrackLayer = [CAShapeLayer layer];
        _progressRingTrackLayer.fillColor = [UIColor colorWithWhite:0 alpha:0.55].CGColor;
        _progressRingTrackLayer.strokeColor = [UIColor colorWithWhite:1 alpha:0.3].CGColor;
        _progressRingTrackLayer.lineWidth = 5.0;
        _progressRingLayer = [CAShapeLayer layer];
        _progressRingLayer.fillColor = UIColor.clearColor.CGColor;
        _progressRingLayer.strokeColor = UIColor.whiteColor.CGColor;
        _progressRingLayer.lineWidth = 5.0;
        _progressRingLayer.lineCap = kCALineCapRound;
        _progressRingLayer.strokeEnd = 0;
        _progressRingLayer.shadowColor = UIColor.blackColor.CGColor;
        _progressRingLayer.shadowOpacity = 0.4;
        _progressRingLayer.shadowRadius = 2.0;
        _progressRingLayer.shadowOffset = CGSizeZero;
    }
    return _progressRingLayer;
}

- (void)layoutProgressRingAroundAnchor:(UIView *)anchor {
    UIView *host = anchor.superview;
    if (!host) return;
    CAShapeLayer *ring = [self progressRingLayer];
    // 环比锚点大一圈（40pt 播放图标 → 半径 29pt），圆心与锚点对齐，环和锚点之间留出间隙不贴边。
    // 子类可通过 progressRingRadius 指定更小的环（如文件图标），避免超出气泡。
    CGFloat customRadius = [self progressRingRadius];
    CGFloat radius = customRadius > 0 ? customRadius
                                      : MAX(anchor.bounds.size.width, anchor.bounds.size.height) / 2.0 + 9.0;
    CGFloat lineWidth = radius < 20 ? 3.0 : 5.0;
    _progressRingTrackLayer.lineWidth = lineWidth;
    ring.lineWidth = lineWidth;
    CGPoint center = anchor.center;
    UIBezierPath *path = [UIBezierPath bezierPathWithArcCenter:center radius:radius
                                                    startAngle:-M_PI_2 endAngle:-M_PI_2 + 2 * M_PI clockwise:YES];
    // 每次布局都重新排层级：底圈在锚点（播放图标）下方、进度弧在上方。
    // 原来只在第一次插入时排一次：新建的 cell 里，子类随后才创建并 addSubview 封面图，
    // 封面盖在环上面，发送时完全看不到进度环。
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _progressRingTrackLayer.path = path.CGPath;
    ring.path = path.CGPath;
    [_progressRingTrackLayer removeFromSuperlayer];
    [ring removeFromSuperlayer];
    [host.layer insertSublayer:_progressRingTrackLayer below:anchor.layer];
    [host.layer insertSublayer:ring above:anchor.layer];
    [CATransaction commit];
}

- (void)updateUploadProgress:(float)progress finish:(BOOL)finish {
    UIView *anchor = [self progressRingAnchorView];
    if (anchor) {
        _percentLabel.hidden = YES;
        if (finish) {
            _progressRingTrackLayer.hidden = YES;
            _progressRingLayer.hidden = YES;
            self.accessibilityValue = nil;
            return;
        }
        [self layoutProgressRingAroundAnchor:anchor];
        _progressRingTrackLayer.hidden = NO;
        _progressRingLayer.hidden = NO;
        [CATransaction begin];
        [CATransaction setAnimationDuration:0.2];
        _progressRingLayer.strokeEnd = MAX(0.02, MIN(1.0, progress));
        [CATransaction commit];
        // 不显示数字，VoiceOver 仍读出百分比。
        self.accessibilityValue = [NSString stringWithFormat:@"%.0lf%%", progress * 100];
        return;
    }
    if(finish) {
//        self.progressView.hidden = YES;
        self.percentLabel.hidden = YES;
    } else {
//        UIView *parentView = [self getProgressParentView];
//        self.progressView.hidden = NO;
//        self.progressView.progress = progress;
//        [parentView bringSubviewToFront:self.progressView];
        
        UIView *parentView = [self getProgressParentView];
        if (!parentView) {
            return;
        }
        self.percentLabel.frame = parentView.bounds;
        self.percentLabel.hidden = NO;
        self.percentLabel.text = [NSString stringWithFormat:@"%.0lf%%",progress * 100];
        [parentView bringSubviewToFront:self.percentLabel];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    UIView *anchor = [self progressRingAnchorView];
    if (anchor && _progressRingLayer && !_progressRingLayer.hidden) {
        [self layoutProgressRingAroundAnchor:anchor];
    }
    if (_percentLabel && _percentLabel.superview) {
        _percentLabel.frame = _percentLabel.superview.bounds;
        [_percentLabel.superview bringSubviewToFront:_percentLabel];
    }
}

- (void)onStartDownloading:(id)sender {
    if (!_maskView) {
        _maskView = [[UIView alloc] init];
        [self.tzboeuBubbleView addSubview:_maskView];
        [_maskView setBackgroundColor:[UIColor grayColor]];
        [_maskView setAlpha:0.5];
        [_maskView setClipsToBounds:YES];
    }
    _maskView.frame = self.tzboeuBubbleView.bounds;
    [self.tzboeuBubbleView bringSubviewToFront:_maskView];
    
    if (!_activityView) {
        _activityView = [[UIActivityIndicatorView alloc] init];
        [_maskView addSubview:_activityView];
    }
    _activityView.center = CGPointMake(self.maskView.bounds.size.width/2, self.maskView.bounds.size.height/2);
    [_activityView startAnimating];
    
}

- (void)onDownloadFinished:(id)sender {
    if (_maskView) {
        [_maskView removeFromSuperview];
        _maskView = nil;
    }

    if (_activityView) {
        [_activityView removeFromSuperview];
        [_activityView stopAnimating];
        _activityView = nil;
    }
    
    if ([sender isKindOfClass:[NSNotification class]]) {
        NSNotification *noti = (NSNotification *)sender;
        if ([noti.userInfo[@"result"] boolValue]) {
            [self setModel:self.model];
        }
    }
}

//- (UIView *)progressView {
//    if(!_progressView) {
//        _progressView = [[HWCircleView alloc] initWithFrame:[self getProgressParentView].bounds];
//        [[self getProgressParentView] addSubview:_progressView];
//    }
//    return _progressView;
//}
- (UILabel *)percentLabel {
    if (!_percentLabel) {
        _percentLabel = [[UILabel alloc] initWithFrame:[self getProgressParentView].bounds];
        _percentLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _percentLabel.textAlignment = NSTextAlignmentCenter;
        _percentLabel.textColor = UIColor.whiteColor;
        _percentLabel.font = [UIFont fontWithName:@"PingFangSC-Medium" size:14.0];
        _percentLabel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.28];
        _percentLabel.accessibilityIdentifier = @"mediaUploadProgress";
        [[self getProgressParentView] addSubview:_percentLabel];
    }
    return _percentLabel;
}

- (UIView *)getProgressParentView {
    return nil;
}

- (void)removeMediaNotificationObservers {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    if (self.downloadStartObserver) {
        [center removeObserver:self.downloadStartObserver];
        self.downloadStartObserver = nil;
    }
    if (self.downloadFinishedObserver) {
        [center removeObserver:self.downloadFinishedObserver];
        self.downloadFinishedObserver = nil;
    }
    if (self.uploadProgressObserver) {
        [center removeObserver:self.uploadProgressObserver];
        self.uploadProgressObserver = nil;
    }
    if (self.sendingStatusObserver) {
        [center removeObserver:self.sendingStatusObserver];
        self.sendingStatusObserver = nil;
    }
}

- (void)dealloc {
    [self removeMediaNotificationObservers];
}
@end
