//
//  FileCell.m
//  WFChat UIKit
//
//  Created by WF Chat on 2017/9/9.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatFileCell.h"
#import <WFChatClient/WFCChatClient.h>
#import "FootChatUIKitUtilities.h"
#import <WFChatUIKit/UIFont+YH.h>

@implementation FootChatFileCell
+ (CGSize)sizeForClientArea:(FootChatMessageModel *)msgModel withViewWidth:(CGFloat)width {
    return CGSizeMake(width*4/5, 50);
}

- (void)setModel:(FootChatMessageModel *)model {
    [super setModel:model];
    // 父类在 [super setModel:] 里画进度环时文件图标还没定位，这里标记重新布局让环对准图标。
    [self setNeedsLayout];

    FootChatFileMessageContent *fileContent = (FootChatFileMessageContent *)model.message.content;
    
    NSString *ext = [[fileContent.name pathExtension] lowercaseString];
    
    
    CGRect bounds = self.tzboeuContentArea.bounds;
    if (model.message.direction == MessageDirection_Send) {
        self.tzboeuFileImageView.frame = CGRectMake(bounds.size.width - 40, 4, 36, 42);
        self.tzboeuFiletzboeuNameLabel.frame = CGRectMake(4, 4, bounds.size.width - 48, 22);
        self.tzboeuSizeLabel.frame = CGRectMake(4, 30, bounds.size.width - 48, 15);
        self.tzboeuSizeLabel.textAlignment = NSTextAlignmentLeft;
    } else {
        self.tzboeuFileImageView.frame = CGRectMake(4, 4, 36, 42);
        self.tzboeuFiletzboeuNameLabel.frame = CGRectMake(44, 4, bounds.size.width - 48, 22);
        self.tzboeuSizeLabel.frame = CGRectMake(44, 30, bounds.size.width - 48, 15);
        self.tzboeuSizeLabel.textAlignment = NSTextAlignmentRight;
    }
    
    self.tzboeuFileImageView.image = [FootChatUIKitUtilities imageForExt:ext];
    self.tzboeuFiletzboeuNameLabel.text = fileContent.name;
    self.tzboeuSizeLabel.text = [FootChatUIKitUtilities formatSizeLable:fileContent.size];
}

- (UIView *)getProgressParentView {
    return self.tzboeuFileImageView;
}

// 文件上传进度：在文件类型图标上画小号环形进度（与视频/图片同一样式）。
// 气泡只有 50pt 高，环半径固定 16pt（线宽自动 3pt），不会超出气泡；深色底圈同时让图标变暗，表示还在上传。
- (UIView *)progressRingAnchorView {
    return self.tzboeuFileImageView;
}

- (CGFloat)progressRingRadius {
    return 16.0;
}

- (UIImageView *)tzboeuFileImageView {
    if (!_tzboeuFileImageView) {
        _tzboeuFileImageView = [[UIImageView alloc] init];
        [self.tzboeuContentArea addSubview:_tzboeuFileImageView];
    }
    return _tzboeuFileImageView;
}

- (UILabel *)tzboeuFiletzboeuNameLabel {
    if (!_tzboeuFiletzboeuNameLabel) {
        _tzboeuFiletzboeuNameLabel = [[UILabel alloc] init];
        _tzboeuFiletzboeuNameLabel.font = [UIFont pingFangSCWithWeight:FontWeightStyleMedium size:16.0];
        [_tzboeuFiletzboeuNameLabel setTextColor:[UIColor blackColor]];
        [self.tzboeuContentArea addSubview:_tzboeuFiletzboeuNameLabel];
    }
    return _tzboeuFiletzboeuNameLabel;
}
- (UILabel *)tzboeuSizeLabel {
    if (!_tzboeuSizeLabel) {
        _tzboeuSizeLabel = [[UILabel alloc] init];
        _tzboeuSizeLabel.font =  [UIFont pingFangSCWithWeight:FontWeightStyleMedium size:13.0];
        [self.tzboeuContentArea addSubview:_tzboeuSizeLabel];
    }
    return _tzboeuSizeLabel;
}
@end
