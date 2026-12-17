//
//  MediaMessageCell.h
//  WFChat UIKit
//
//  Created by WF Chat on 2017/9/9.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMessageCell.h"

@interface FootChatMediaMessageCell : FootChatMessageCell
+ (NSString *)mediaCaptionForModel:(FootChatMessageModel *)model;
+ (CGSize)mediaCaptionSizeForModel:(FootChatMessageModel *)model
                  constrainedWidth:(CGFloat)width;
+ (CGSize)mediaDisplaySizeForSourceSize:(CGSize)sourceSize
                       constrainedWidth:(CGFloat)width;
/*
 当自定义媒体消息时，需要实现这个方法，返回进度条的父窗口来展示进度
 */
- (UIView *)getProgressParentView;

/*
 返回非 nil 时，上传进度改为在该视图（通常是播放图标）外圈画环形进度条（微信样式），不再显示百分比数字。
 默认返回 nil，仍显示百分比。
 */
- (UIView *)progressRingAnchorView;

/*
 环形进度的半径（pt）。返回 0（默认）时按锚点视图大小自动计算：较长边 / 2 + 9。
 半径小于 20 时线宽自动改为 3pt。
 */
- (CGFloat)progressRingRadius;
@end
