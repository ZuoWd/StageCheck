//
//  FootChatCompositeUnknownCell.m
//  WFChatUIKit
//
//  Created by Tom Lee on 2020/10/4.
//  Copyright © 2020 WildFireChat. All rights reserved.
//

#import "FootChatCompositeUnknownCell.h"
#import <WFChatClient/WFCChatClient.h>
#import <SDWebImage/SDWebImage.h>
#import "FootChatUIKitUtilities.h"

// 聊天记录（合并转发）详情里，视频、语音原来走这里只显示摘要"[视频]""[声音]"。
// 改为：视频显示封面 + 播放图标 + 时长（点击由聊天记录页打开播放）；
// 语音显示气泡 + 喇叭 + 时长，播放中高亮（点击由聊天记录页播放 / 停止）。其他类型仍显示摘要文字。
static const CGFloat kCompositeVideoMaxSide = 200.0;
static const CGFloat kCompositeVoiceHeight = 40.0;

@interface FootChatCompositeUnknownCell ()
@property(nonatomic, strong)UIImageView *videoCoverView;
@property(nonatomic, strong)UIImageView *videoPlayIcon;
@property(nonatomic, strong)UILabel *videoDurationLabel;
@property(nonatomic, strong)UIView *voiceBubble;
@property(nonatomic, strong)UIImageView *voiceIcon;
@property(nonatomic, strong)UILabel *voiceDurationLabel;
@end

@implementation FootChatCompositeUnknownCell

+ (NSString *)durationText:(long)seconds {
    if (seconds <= 0) return @"";
    if (seconds < 60) return [NSString stringWithFormat:@"%ld\"", seconds];
    return [NSString stringWithFormat:@"%ld:%02ld", seconds / 60, seconds % 60];
}

+ (NSURL *)URLFromString:(NSString *)s {
    if (s.length == 0) return nil;
    return [NSURL URLWithString:s] ?:
           [NSURL URLWithString:[s stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet]];
}

+ (CGSize)videoSizeForContent:(FootChatVideoMessageContent *)content {
    CGSize source = content.size;
    if (source.width <= 0 || source.height <= 0) source = content.thumbnail.size;
    if (source.width <= 0 || source.height <= 0) return CGSizeMake(160, 120);
    CGFloat maxW = MIN(kCompositeVideoMaxSide, [self contentFrame].size.width);
    CGFloat scale = MIN(1.0, MIN(maxW / source.width, kCompositeVideoMaxSide / source.height));
    return CGSizeMake(MAX(80, floor(source.width * scale)), MAX(80, floor(source.height * scale)));
}

// 语音气泡宽度随时长变长（与聊天页语音气泡一致的思路），60 秒封顶
+ (CGFloat)voiceWidthForDuration:(long)seconds {
    CGFloat maxW = MIN(220.0, [self contentFrame].size.width);
    CGFloat minW = 80.0;
    CGFloat ratio = MIN(MAX(seconds, 1), 60) / 60.0;
    return floor(minW + (maxW - minW) * ratio);
}

+ (CGFloat)heightForMessageContent:(FootChatMessage *)message {
    if ([message.content isKindOfClass:FootChatVideoMessageContent.class]) {
        return [self videoSizeForContent:(FootChatVideoMessageContent *)message.content].height;
    }
    if ([message.content isKindOfClass:FootChatSoundMessageContent.class]) {
        return kCompositeVoiceHeight;
    }
    CGRect frame = [self.class contentFrame];
    CGSize size = [FootChatUIKitUtilities getTextDrawingSize:[message.content digest:message] font:[UIFont systemFontOfSize:18] constrainedSize:CGSizeMake(frame.size.width, 8000)];
    return size.height;
}

- (void)setMessage:(FootChatMessage *)message {
    [super setMessage:message];
    BOOL isVideo = [message.content isKindOfClass:FootChatVideoMessageContent.class];
    BOOL isVoice = [message.content isKindOfClass:FootChatSoundMessageContent.class];
    _contentLabel.hidden = isVideo || isVoice;
    _videoCoverView.hidden = !isVideo;
    _voiceBubble.hidden = !isVoice;

    if (isVideo) {
        [self showVideo:(FootChatVideoMessageContent *)message.content];
    } else if (isVoice) {
        [self showVoice:(FootChatSoundMessageContent *)message.content];
    } else {
        CGRect frame = [self.class contentFrame];
        frame.size.height = [self.class heightForMessageContent:message];
        self.contentLabel.frame = frame;
        self.contentLabel.text = [message.content digest:message];
        self.contentLabel.hidden = NO;
    }
}

- (void)showVideo:(FootChatVideoMessageContent *)content {
    BOOL zh = [FootChatIMService.main isChinese];
    CGSize size = [self.class videoSizeForContent:content];
    CGRect frame = [self.class contentFrame];
    frame.size = size;
    self.videoCoverView.frame = frame;
    self.videoCoverView.hidden = NO;
    self.videoPlayIcon.frame = CGRectMake((size.width - 44) / 2, (size.height - 44) / 2, 44, 44);
    NSString *duration = [self.class durationText:content.duration];
    self.videoDurationLabel.text = duration;
    self.videoDurationLabel.hidden = duration.length == 0;
    [self.videoDurationLabel sizeToFit];
    CGSize ds = self.videoDurationLabel.frame.size;
    self.videoDurationLabel.frame = CGRectMake(size.width - ds.width - 8, size.height - ds.height - 6, ds.width, ds.height);

    // 封面：本地缩略图 → 封面地址；都没有时显示深色底 + 播放图标
    UIImage *thumb = content.thumbnail;
    NSURL *url = [self.class URLFromString:content.thumbnailUrl];
    if (url) {
        CGFloat scale = UIScreen.mainScreen.scale;
        [self.videoCoverView sd_setImageWithURL:url
                               placeholderImage:thumb
                                        options:SDWebImageRetryFailed
                                        context:@{SDWebImageContextImageThumbnailPixelSize:
                                                      [NSValue valueWithCGSize:CGSizeMake(size.width * scale, size.height * scale)]}
                                       progress:nil
                                      completed:nil];
    } else {
        [self.videoCoverView sd_cancelCurrentImageLoad];
        self.videoCoverView.image = thumb;
    }
    self.videoCoverView.isAccessibilityElement = YES;
    self.videoCoverView.accessibilityTraits = UIAccessibilityTraitButton;
    self.videoCoverView.accessibilityLabel = duration.length
        ? [NSString stringWithFormat:(zh ? @"视频，%@" : @"Video, %@"), duration]
        : (zh ? @"视频" : @"Video");
}

- (void)showVoice:(FootChatSoundMessageContent *)content {
    BOOL zh = [FootChatIMService.main isChinese];
    CGRect frame = [self.class contentFrame];
    frame.size = CGSizeMake([self.class voiceWidthForDuration:content.duration], kCompositeVoiceHeight);
    self.voiceBubble.frame = frame;
    self.voiceBubble.hidden = NO;
    self.voiceIcon.frame = CGRectMake(12, (kCompositeVoiceHeight - 22) / 2, 22, 22);
    NSString *duration = [self.class durationText:content.duration];
    self.voiceDurationLabel.text = duration;
    self.voiceDurationLabel.frame = CGRectMake(40, 0, frame.size.width - 48, kCompositeVoiceHeight);
    [self updateVoicePlayingAppearance];
    self.voiceBubble.isAccessibilityElement = YES;
    self.voiceBubble.accessibilityTraits = UIAccessibilityTraitButton;
    self.voiceBubble.accessibilityLabel = duration.length
        ? [NSString stringWithFormat:(zh ? @"语音，%@" : @"Voice, %@"), duration]
        : (zh ? @"语音" : @"Voice");
}

- (void)setVoicePlaying:(BOOL)voicePlaying {
    _voicePlaying = voicePlaying;
    [self updateVoicePlayingAppearance];
}

- (void)updateVoicePlayingAppearance {
    if (!_voiceBubble) return;
    UIColor *tint = self.voicePlaying ? UIColor.systemBlueColor : UIColor.labelColor;
    self.voiceIcon.image = [UIImage systemImageNamed:(self.voicePlaying ? @"speaker.wave.3.fill" : @"speaker.wave.2.fill")];
    self.voiceIcon.tintColor = tint;
    self.voiceDurationLabel.textColor = tint;
    self.voiceBubble.accessibilityValue = self.voicePlaying ? ([FootChatIMService.main isChinese] ? @"播放中" : @"Playing") : nil;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [_videoCoverView sd_cancelCurrentImageLoad];
    _videoCoverView.image = nil;
    _voicePlaying = NO;
}

#pragma mark - views

- (UILabel *)contentLabel {
    if (!_contentLabel) {
        _contentLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _contentLabel.numberOfLines = 0;
        [self.contentView addSubview:_contentLabel];
    }
    return _contentLabel;
}

- (UIImageView *)videoCoverView {
    if (!_videoCoverView) {
        _videoCoverView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _videoCoverView.contentMode = UIViewContentModeScaleAspectFill;
        _videoCoverView.clipsToBounds = YES;
        _videoCoverView.layer.cornerRadius = 4;
        _videoCoverView.backgroundColor = [UIColor colorWithWhite:0.15 alpha:1];
        [self.contentView addSubview:_videoCoverView];
    }
    return _videoCoverView;
}

- (UIImageView *)videoPlayIcon {
    if (!_videoPlayIcon) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:40 weight:UIImageSymbolWeightRegular];
        _videoPlayIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"play.circle.fill" withConfiguration:cfg]];
        _videoPlayIcon.tintColor = [UIColor colorWithWhite:1 alpha:0.9];
        _videoPlayIcon.contentMode = UIViewContentModeScaleAspectFit;
        [self.videoCoverView addSubview:_videoPlayIcon];
    }
    return _videoPlayIcon;
}

- (UILabel *)videoDurationLabel {
    if (!_videoDurationLabel) {
        _videoDurationLabel = [UILabel new];
        _videoDurationLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
        _videoDurationLabel.textColor = UIColor.whiteColor;
        _videoDurationLabel.shadowColor = [UIColor colorWithWhite:0 alpha:0.6];
        _videoDurationLabel.shadowOffset = CGSizeMake(0, 1);
        [self.videoCoverView addSubview:_videoDurationLabel];
    }
    return _videoDurationLabel;
}

- (UIView *)voiceBubble {
    if (!_voiceBubble) {
        _voiceBubble = [[UIView alloc] initWithFrame:CGRectZero];
        _voiceBubble.backgroundColor = UIColor.secondarySystemBackgroundColor;
        _voiceBubble.layer.cornerRadius = 8;
        [self.contentView addSubview:_voiceBubble];
    }
    return _voiceBubble;
}

- (UIImageView *)voiceIcon {
    if (!_voiceIcon) {
        _voiceIcon = [UIImageView new];
        _voiceIcon.contentMode = UIViewContentModeScaleAspectFit;
        [self.voiceBubble addSubview:_voiceIcon];
    }
    return _voiceIcon;
}

- (UILabel *)voiceDurationLabel {
    if (!_voiceDurationLabel) {
        _voiceDurationLabel = [UILabel new];
        _voiceDurationLabel.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightRegular];
        [self.voiceBubble addSubview:_voiceDurationLabel];
    }
    return _voiceDurationLabel;
}
@end
