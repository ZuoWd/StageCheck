//
//  ImageCell.m
//  WFChat UIKit
//
//  Created by WF Chat on 2017/9/2.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatStickerCell.h"
#import <WFChatClient/WFCChatClient.h>
#import "FootChatMediaMessageDownloader.h"
#import <SDWebImage/SDWebImage.h>
#import <SDWebImage/SDAnimatedImageView.h>
#import "FootChatUIKitUtilities.h"

@interface FootChatStickerCell ()
@property (nonatomic, strong)SDAnimatedImageView *tzboeuThumbnailView;
@end

@implementation FootChatStickerCell

+ (CGSize)sizeForClientArea:(FootChatMessageModel *)msgModel withViewWidth:(CGFloat)width {
    FootChatStickerMessageContent *imgContent = (FootChatStickerMessageContent *)msgModel.message.content;
    CGSize size = imgContent.size;
    
    if (size.height > width || size.width > width) {
        float scale = MIN(width/size.height, width/size.width);
        size = CGSizeMake(size.width * scale, size.height * scale);
    }
    return size;
}

- (void)superUpdateModel:(FootChatMessageModel *)model {
    [super setModel:model];
}

- (void)setModel:(FootChatMessageModel *)model {
    [super setModel:model];
    [self setupStickerContent:model];
}

- (void)setupStickerContent:(FootChatMessageModel *)model {
    FootChatStickerMessageContent *stickerMsg = (FootChatStickerMessageContent *)model.message.content;
    
    if (model.message.conversation.type == SecretChat_Type && model.message.direction == MessageDirection_Receive && model.message.status != Message_Status_Played) {
        [[FootChatIMService sharedWFCIMService] setMediaMessagePlayed:model.message.messageId];
        model.message.status = Message_Status_Played;
    }
    
    __weak typeof(self) weakSelf = self;
    if (!stickerMsg.localPath.length || ![FootChatUIKitUtilities isFileExist:stickerMsg.localPath]) {
        BOOL downloading = [[FootChatMediaMessageDownloader sharedDownloader] tryDownload:model.message success:^(long long messageUid, NSString *localPath) {
            if (messageUid == weakSelf.model.message.messageUid) {
                weakSelf.model.mediaDownloading = NO;
                stickerMsg.localPath = localPath;
                [weakSelf setupStickerContent:weakSelf.model];
            }
        } error:^(long long messageUid, int error_code) {
            // 失败时只结束下载状态，不再调用 setupStickerContent：原来这里会立刻再触发一次下载，
            // 失败 → 重下 → 失败……形成循环。下次 cell 显示时再按下载器的冷却规则重试。
            if (messageUid == weakSelf.model.message.messageUid) {
                weakSelf.model.mediaDownloading = NO;
            }
        }];
        if (downloading) {
            model.mediaDownloading = YES;
        }
    } else {
        model.mediaDownloading = NO;
    }
    
    self.tzboeuThumbnailView.frame = self.tzboeuBubbleView.bounds;
    [self loadStickerImage:stickerMsg forModel:model];
}

- (void)loadStickerImage:(FootChatStickerMessageContent *)stickerMsg forModel:(FootChatMessageModel *)model {
    if (stickerMsg.localPath.length && [FootChatUIKitUtilities isFileExist:stickerMsg.localPath]) {
        if(model.message.conversation.type == SecretChat_Type && model.message.direction == MessageDirection_Receive) {
            NSData *data = [NSData dataWithContentsOfFile:stickerMsg.localPath];
            data = [[FootChatIMService sharedWFCIMService] decodeSecretChat:model.message.conversation.target mediaData:data];
            self.tzboeuThumbnailView.image = [UIImage imageWithData:data];
        } else {
            // localPath 可能是 "file:///..."（下载完成时写入）或普通路径
            NSString *lp = stickerMsg.localPath;
            NSURL *url = [lp hasPrefix:@"file://"] ? [NSURL URLWithString:lp] : [NSURL fileURLWithPath:lp];
            if (url) {
                [self.tzboeuThumbnailView sd_setImageWithURL:url
                                            placeholderImage:nil
                                                     options:SDWebImageAvoidAutoSetImage | SDWebImageScaleDownLargeImages
                                                   completed:^(UIImage * _Nullable image, NSError * _Nullable error, SDImageCacheType cacheType, NSURL * _Nullable imageURL) {
                    if (image) {
                        if (cacheType == SDImageCacheTypeNone) {
                            self.tzboeuThumbnailView.alpha = 0.0;
                            self.tzboeuThumbnailView.image = image;
                            [UIView animateWithDuration:0.2 animations:^{
                                self.tzboeuThumbnailView.alpha = 1.0;
                            }];
                        } else {
                            self.tzboeuThumbnailView.image = image;
                        }
                    }
                }];
            }
        }
    } else {
        self.tzboeuThumbnailView.image = nil;
    }
    self.tzboeuBubbleView.image = nil;
}

- (SDAnimatedImageView *)tzboeuThumbnailView {
    if (!_tzboeuThumbnailView) {
        _tzboeuThumbnailView = [[SDAnimatedImageView alloc] init];
        _tzboeuThumbnailView.contentMode = UIViewContentModeScaleAspectFit;
        _tzboeuThumbnailView.clipsToBounds = YES;
        [self.tzboeuBubbleView addSubview:_tzboeuThumbnailView];
    }
    return _tzboeuThumbnailView;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    
    [self.tzboeuThumbnailView sd_cancelCurrentImageLoad];
    self.tzboeuThumbnailView.image = nil;
    self.tzboeuThumbnailView.alpha = 1.0;
}

@end
