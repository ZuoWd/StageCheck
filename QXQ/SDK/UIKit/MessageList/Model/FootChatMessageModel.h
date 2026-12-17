//
//  MessageModel.h
//  WFChat UIKit
//
//  Created by WF Chat on 2017/9/1.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <WFChatClient/WFCChatClient.h>

@interface FootChatMessageModel : NSObject
+ (instancetype)modelOf:(FootChatMessage *)message showName:(BOOL)showName showTime:(BOOL)showTime;
@property (nonatomic, assign)BOOL showTimeLabel;
@property (nonatomic, assign)BOOL showtzboeuNameLabel;
@property (nonatomic, strong)FootChatMessage *message;
@property (nonatomic, assign)BOOL mediaDownloading;
@property (nonatomic, assign)int mediaDownloadProgress;
@property (nonatomic, assign)BOOL voicePlaying;
@property (nonatomic, assign)BOOL highlighted;

@property (nonatomic, assign)BOOL lastReadMessage;

@property (nonatomic, strong)NSMutableDictionary<NSString *, NSNumber *> *deliveryDict;
@property (nonatomic, strong)NSMutableDictionary<NSString *, NSNumber *> *readDict;

@property (nonatomic, assign)float deliveryRate;
@property (nonatomic, assign)float readRate;

@property (nonatomic, assign)float selecting;

@property (nonatomic, assign)float selected;

// 2026-11-06 阶段 2：高度缓存（只由聊天页 sizeForItemAtIndexPath: 读写）。
// qxq_cachedSizeKey 由宽度、字号、显示状态、消息/内容对象和关键字段拼成；任一变化 key 不同即重算。
// 内容原地修改（下载完成、合并转发文件解析等）key 不一定变化，刷新这一行前调用 qxq_invalidateCachedSize。
@property (nonatomic, assign)CGSize qxq_cachedSize;
@property (nonatomic, copy)NSString *qxq_cachedSizeKey;
- (void)qxq_invalidateCachedSize;
@end
