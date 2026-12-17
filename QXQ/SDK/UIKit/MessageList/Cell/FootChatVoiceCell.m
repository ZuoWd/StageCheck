//
//  VoiceCell.m
//  WFChat UIKit
//
//  Created by WF Chat on 2017/9/9.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatVoiceCell.h"
#import <WFChatClient/WFCChatClient.h>
#import "FootChatImage.h"

// 2026-11-21 时长文字：原来固定 18×9，"38''" 这类两位数显示成 "3..."。改为按文字算宽度，高度够一行。
static const CGFloat kQXQVoiceIconSize = 22;
static const CGFloat kQXQVoiceIconInset = 4;
static const CGFloat kQXQVoiceLabelGap = 4;
static const CGFloat kQXQVoiceLabelHeight = 14;

@interface FootChatVoiceCell ()
@end

@implementation FootChatVoiceCell

+ (UIFont *)qxq_durationFont {
    return [UIFont systemFontOfSize:12];
}

+ (NSString *)qxq_durationTextForModel:(FootChatMessageModel *)msgModel {
    FootChatSoundMessageContent *soundContent = (FootChatSoundMessageContent *)msgModel.message.content;
    return [NSString stringWithFormat:@"%ld''", soundContent.duration];
}

+ (CGFloat)qxq_durationWidthForText:(NSString *)text {
    CGSize size = [text sizeWithAttributes:@{NSFontAttributeName : [self qxq_durationFont]}];
    return ceil(size.width) + 2;
}

+ (CGSize)sizeForClientArea:(FootChatMessageModel *)msgModel withViewWidth:(CGFloat)width {
    FootChatSoundMessageContent *soundContent = (FootChatSoundMessageContent *)msgModel.message.content;
    long duration = soundContent.duration;
    CGFloat w = 50 + 30 * (MIN(MAX(0, duration-5), 20)/20.0);
    // 保证图标 + 时长文字放得下
    CGFloat labelWidth = [self qxq_durationWidthForText:[self qxq_durationTextForModel:msgModel]];
    CGFloat minWidth = kQXQVoiceIconInset + kQXQVoiceIconSize + kQXQVoiceLabelGap + labelWidth + kQXQVoiceIconInset;
    return CGSizeMake(MAX(w, minWidth), 30);
}

- (void)setModel:(FootChatMessageModel *)model {
    [super setModel:model];

    CGRect bounds = self.tzboeuContentArea.bounds;
    NSString *durationText = [[self class] qxq_durationTextForModel:model];
    CGFloat labelWidth = [[self class] qxq_durationWidthForText:durationText];
    CGFloat iconY = (bounds.size.height - kQXQVoiceIconSize) / 2.0;
    CGFloat labelY = (bounds.size.height - kQXQVoiceLabelHeight) / 2.0;
    if (model.message.direction == MessageDirection_Send) {
        self.tzboeuVoiceBtn.frame = CGRectMake(bounds.size.width - kQXQVoiceIconInset - kQXQVoiceIconSize, iconY, kQXQVoiceIconSize, kQXQVoiceIconSize);
        self.tzboeuDurationLabel.frame = CGRectMake(CGRectGetMinX(self.tzboeuVoiceBtn.frame) - kQXQVoiceLabelGap - labelWidth, labelY, labelWidth, kQXQVoiceLabelHeight);
        self.tzboeuDurationLabel.textAlignment = NSTextAlignmentRight;
        self.tzboeuUnplayedView.hidden = YES;
    } else {
        self.tzboeuVoiceBtn.frame = CGRectMake(kQXQVoiceIconInset, iconY, kQXQVoiceIconSize, kQXQVoiceIconSize);
        self.tzboeuDurationLabel.frame = CGRectMake(CGRectGetMaxX(self.tzboeuVoiceBtn.frame) + kQXQVoiceLabelGap, labelY, labelWidth, kQXQVoiceLabelHeight);
        self.tzboeuDurationLabel.textAlignment = NSTextAlignmentLeft;

        if (model.message.status == Message_Status_Played) {
            self.tzboeuUnplayedView.hidden = YES;
        } else {
            self.tzboeuUnplayedView.hidden = NO;
            CGRect frame = [self.contentView convertRect:CGRectMake(self.tzboeuContentArea.bounds.size.width + 10, 12, 10, 10) fromView:self.tzboeuContentArea];
            self.tzboeuUnplayedView.frame = frame;
        }
    }
    self.tzboeuDurationLabel.text = durationText;

    // 2026-11-21 播放中看不出来：原来按通知 object（NSNumber 指针）匹配、每次 setModel 都重复注册，复用格子会收到别的消息的通知，
    // 动画用 0.5 秒 NSTimer 换图，格子刷新时会被重置。改为：只注册一次、按当前消息 ID 判断；帧动画交给 UIImageView 自己播。
    [[NSNotificationCenter defaultCenter] removeObserver:self name:kVoiceMessageStartPlaying object:nil];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:kVoiceMessagePlayStoped object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(qxq_onVoiceStartPlaying:) name:kVoiceMessageStartPlaying object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(qxq_onVoicePlayStopped:) name:kVoiceMessagePlayStoped object:nil];
    if (model.voicePlaying) {
        [self startAnimationTimer];
    } else {
        [self stopAnimationTimer];
    }
}

- (void)qxq_onVoiceStartPlaying:(NSNotification *)notification {
    id object = notification.object;
    if (![object respondsToSelector:@selector(longValue)]) return;
    if ([object longValue] != self.model.message.messageId) return;
    [self startAnimationTimer];
}

- (void)qxq_onVoicePlayStopped:(NSNotification *)notification {
    // 同一时间只有一条语音在播，停止通知不带消息 ID，所有格子都回到静止图标（与原来一致）
    [self stopAnimationTimer];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.tzboeuVoiceBtn stopAnimating];
    self.tzboeuVoiceBtn.animationImages = nil;
}

- (UIView *)tzboeuUnplayedView {
    if (!_tzboeuUnplayedView) {
        _tzboeuUnplayedView = [[UIView alloc] init];
        _tzboeuUnplayedView.layer.cornerRadius = 5.f;
        _tzboeuUnplayedView.layer.masksToBounds = YES;
        _tzboeuUnplayedView.backgroundColor = [UIColor redColor];

        [self.contentView addSubview:_tzboeuUnplayedView];
    }
    return _tzboeuUnplayedView;
}

- (UIImageView *)tzboeuVoiceBtn {
    if (!_tzboeuVoiceBtn) {
        _tzboeuVoiceBtn = [[UIImageView alloc] init];
        [self.tzboeuContentArea addSubview:_tzboeuVoiceBtn];
    }
    return _tzboeuVoiceBtn;
}

- (UILabel *)tzboeuDurationLabel {
    if (!_tzboeuDurationLabel) {
        _tzboeuDurationLabel = [[UILabel alloc] init];
        _tzboeuDurationLabel.font = [[self class] qxq_durationFont];
        [self.tzboeuContentArea addSubview:_tzboeuDurationLabel];
    }
    return _tzboeuDurationLabel;
}

// 方法名保留（外部可能调用），内部改为 UIImageView 帧动画：不依赖 NSTimer / RunLoop 模式，滑动时也在动。
- (void)startAnimationTimer {
    NSString *prefix = MessageDirection_Send == self.model.message.direction ? @"sent_voice" : @"received_voice";
    if (self.tzboeuVoiceBtn.isAnimating && [self.tzboeuVoiceBtn.accessibilityIdentifier isEqualToString:prefix]) {
        return; // 已在播放动画，格子刷新时不重置
    }
    NSMutableArray<UIImage *> *frames = [NSMutableArray arrayWithCapacity:3];
    for (int i = 1; i <= 3; i++) {
        UIImage *image = [FootChatImage imageNamed:[NSString stringWithFormat:@"%@_%d", prefix, i]];
        if (image) [frames addObject:image];
    }
    if (frames.count == 0) return;
    self.tzboeuVoiceBtn.accessibilityIdentifier = prefix;
    self.tzboeuVoiceBtn.animationImages = frames;
    self.tzboeuVoiceBtn.animationDuration = 1.0; // 每帧约 0.33 秒，接近微信
    self.tzboeuVoiceBtn.animationRepeatCount = 0;
    self.tzboeuVoiceBtn.image = frames.lastObject;
    [self.tzboeuVoiceBtn startAnimating];
}

- (void)stopAnimationTimer {
    [self.tzboeuVoiceBtn stopAnimating];
    self.tzboeuVoiceBtn.animationImages = nil;
    self.tzboeuVoiceBtn.accessibilityIdentifier = nil;

    if (self.model.message.direction == MessageDirection_Send) {
        [self.tzboeuVoiceBtn setImage:[FootChatImage imageNamed:@"sent_voice"]];
    } else {
        [self.tzboeuVoiceBtn setImage:[FootChatImage imageNamed:@"received_voice"]];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}
@end
