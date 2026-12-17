//
//  VideoCell.h
//  WFChat UIKit
//
//  Created by WF Chat on 2017/9/2.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMediaMessageCell.h"

@class FootChatVideoMessageContent;

@interface FootChatVideoCell : FootChatMediaMessageCell
@property (nonatomic, strong)UIImageView *tzboeuThumbnailView;
@property (nonatomic, strong)UIImageView *tzboeuVideoCoverView;

/// 聊天列表已加载过的视频封面（本地视频截帧优先，其次网络封面 thumbnailUrl），只查内存，没有返回 nil。
/// 大图/视频浏览器用它显示和聊天页一样的封面。
+ (UIImage *)qxq_cachedCoverForContent:(FootChatVideoMessageContent *)content;

/// 2026-11-22 本机有视频文件、但内存里还没有本地截帧封面时返回 YES（聊天页会显示这张截帧，浏览器也应该用它）。
+ (BOOL)qxq_needsLocalCoverForContent:(FootChatVideoMessageContent *)content;

/// 2026-11-22 同步生成本地截帧封面（与聊天页完全相同：第 0.5 秒、最长边 720），存进内存缓存并返回。
/// 耗时几十毫秒，可在后台线程调用；没有本地文件返回 nil。
+ (UIImage *)qxq_generateLocalCoverForContent:(FootChatVideoMessageContent *)content;

/// 按 thumbnailUrl 加载网络封面（先查 SDWebImage 磁盘缓存），缩小后放进上面的内存缓存，主线程回调；失败或没有地址回调 nil。
+ (void)qxq_loadCoverForContent:(FootChatVideoMessageContent *)content completion:(void (^)(UIImage *image))completion;
@end
