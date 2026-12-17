//
//  FootChatCompositeImageCell.m
//  WFChatUIKit
//
//  Created by Tom Lee on 2020/10/4.
//  Copyright © 2020 WildFireChat. All rights reserved.
//

#import "FootChatCompositeImageCell.h"
#import <WFChatClient/WFCChatClient.h>
#import <SDWebImage/SDWebImage.h>
#import "FootChatUIKitUtilities.h"
#import <SDWebImage/SDAnimatedImageView.h>

// 聊天记录里图片的最大显示尺寸（pt）。
static const CGFloat kCompositeImageMaxWidth = 200.0;
static const CGFloat kCompositeImageMaxHeight = 200.0;

@implementation FootChatCompositeImageCell

// 合并转发后，图片消息只带缩略图 URL（extra.thumbnail）和原图 URL，没有本地 thumbnail 数据；
// 原代码只用 content.thumbnail，接收方打开聊天记录时一直是占位图。这里按 缩略图 URL → 原图 URL 加载。
+ (NSURL *)imageURLForContent:(FootChatImageMessageContent *)content {
    NSString *urlString = nil;
    if (content.extra.length) {
        id extra = [FootChatJSONHelper jsonObjectFromString:content.extra];
        id thumb = [extra isKindOfClass:NSDictionary.class] ? ((NSDictionary *)extra)[@"thumbnail"] : nil;
        if ([thumb isKindOfClass:NSString.class] && [thumb length] > 0) urlString = thumb;
    }
    if (urlString.length == 0) urlString = content.remoteUrl;
    if (urlString.length == 0) return nil;
    // 先原样解析：地址已含 %xx 时再百分号编码会变成 %25xx，服务器找不到文件。原样解析失败（含中文/空格）才编码。
    return [NSURL URLWithString:urlString] ?:
           [NSURL URLWithString:[urlString stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet]];
}

// 优先按原图宽高比计算显示尺寸，不依赖是否有本地 thumbnail，避免行高为 0 或加载后跳动。
+ (CGSize)displaySizeForContent:(FootChatImageMessageContent *)content {
    CGSize source = content.size;
    if (source.width <= 0 || source.height <= 0) source = content.thumbnail.size;
    if (source.width <= 0 || source.height <= 0) return CGSizeMake(120, 120);
    CGFloat maxWidth = MIN(kCompositeImageMaxWidth, [self contentFrame].size.width);
    CGFloat scale = MIN(1.0, MIN(maxWidth / source.width, kCompositeImageMaxHeight / source.height));
    return CGSizeMake(MAX(1, floor(source.width * scale)), MAX(1, floor(source.height * scale)));
}

- (void)awakeFromNib {
    [super awakeFromNib];
    // Initialization code
}

- (void)setSelected:(BOOL)selected animated:(BOOL)animated {
    [super setSelected:selected animated:animated];

    // Configure the view for the selected state
}

+ (CGFloat)heightForMessageContent:(FootChatMessage *)message {
    FootChatImageMessageContent *content = (FootChatImageMessageContent *)message.content;
    return [self displaySizeForContent:content].height;
}

- (void)setMessage:(FootChatMessage *)message {
    [super setMessage:message];
    FootChatImageMessageContent *content = (FootChatImageMessageContent *)message.content;
    CGSize size = [self.class displaySizeForContent:content];
    CGRect frame = [self.class contentFrame];
    frame.size = size;
    self.contentImageView.frame = frame;

    // 占位图与聊天里图片消息一致（FootChatImageCell 使用的默认缩略图）。
    UIImage *placeholder = content.thumbnail ?: [FootChatIMService sharedWFCIMService].defaultThumbnailImage;
    NSURL *url = [self.class imageURLForContent:content];
    if (url) {
        // 按显示尺寸解码，避免原图很大时内存暴涨；结果写入磁盘缓存，再次打开直接命中。
        CGFloat scale = UIScreen.mainScreen.scale;
        [self.contentImageView sd_setImageWithURL:url
                                 placeholderImage:placeholder
                                          options:SDWebImageRetryFailed
                                          context:@{SDWebImageContextImageThumbnailPixelSize:
                                                        [NSValue valueWithCGSize:CGSizeMake(size.width * scale, size.height * scale)]}
                                         progress:nil
                                        completed:^(UIImage *image, NSError *error, SDImageCacheType cacheType, NSURL *imageURL) {
        }];
    } else {
        [self.contentImageView sd_cancelCurrentImageLoad];
        self.contentImageView.image = placeholder;
    }
    self.contentImageView.isAccessibilityElement = YES;
    self.contentImageView.accessibilityLabel = [FootChatIMService.main isChinese] ? @"图片" : @"Image";
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.contentImageView sd_cancelCurrentImageLoad];
    self.contentImageView.image = nil;
}

- (UIImageView *)contentImageView {
    if (!_contentImageView) {
        _contentImageView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _contentImageView.contentMode = UIViewContentModeScaleAspectFill;
        _contentImageView.clipsToBounds = YES;
        _contentImageView.layer.cornerRadius = 4;
        [self.contentView addSubview:_contentImageView];
    }
    return _contentImageView;
}
@end

@interface FootChatCompositeStickerCell ()
@property(nonatomic, strong)SDAnimatedImageView *stickerView;
@end

@implementation FootChatCompositeStickerCell

static const CGFloat kCompositeStickerMaxSide = 120.0;

+ (CGSize)displaySizeForContent:(FootChatStickerMessageContent *)content {
    CGSize source = content.size;
    if (source.width <= 0 || source.height <= 0) return CGSizeMake(kCompositeStickerMaxSide, kCompositeStickerMaxSide);
    CGFloat scale = MIN(1.0, kCompositeStickerMaxSide / MAX(source.width, source.height));
    return CGSizeMake(MAX(1, floor(source.width * scale)), MAX(1, floor(source.height * scale)));
}

+ (CGFloat)heightForMessageContent:(FootChatMessage *)message {
    return [self displaySizeForContent:(FootChatStickerMessageContent *)message.content].height;
}

- (void)setMessage:(FootChatMessage *)message {
    [super setMessage:message];
    FootChatStickerMessageContent *content = (FootChatStickerMessageContent *)message.content;
    CGRect frame = [self.class contentFrame];
    frame.size = [self.class displaySizeForContent:content];
    self.stickerView.frame = frame;

    // 本机发出的表情可能有本地文件（自己转发自己的），否则用远程地址（SDWebImage 会缓存）
    NSURL *url = nil;
    NSString *lp = content.localPath;
    if (lp.length) {
        url = [lp hasPrefix:@"file://"] ? [NSURL URLWithString:lp] : [NSURL fileURLWithPath:lp];
        if (!url.path.length || ![[NSFileManager defaultManager] fileExistsAtPath:url.path]) url = nil;
    }
    if (!url && content.remoteUrl.length) {
        url = [NSURL URLWithString:content.remoteUrl] ?:
              [NSURL URLWithString:[content.remoteUrl stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet]];
    }
    UIImage *placeholder = [FootChatIMService sharedWFCIMService].defaultThumbnailImage;
    if (url) {
        [self.stickerView sd_setImageWithURL:url placeholderImage:placeholder options:SDWebImageRetryFailed];
    } else {
        [self.stickerView sd_cancelCurrentImageLoad];
        self.stickerView.image = placeholder;
    }
    self.stickerView.isAccessibilityElement = YES;
    self.stickerView.accessibilityLabel = [FootChatIMService.main isChinese] ? @"动态表情" : @"Sticker";
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.stickerView sd_cancelCurrentImageLoad];
    self.stickerView.image = nil;
}

- (SDAnimatedImageView *)stickerView {
    if (!_stickerView) {
        _stickerView = [[SDAnimatedImageView alloc] initWithFrame:CGRectZero];
        _stickerView.contentMode = UIViewContentModeScaleAspectFit;
        _stickerView.clipsToBounds = YES;
        [self.contentView addSubview:_stickerView];
    }
    return _stickerView;
}
@end
