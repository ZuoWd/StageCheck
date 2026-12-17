//
//  FootChatSocketService.m
//  WFChatClient
//
//  Created by wtb on 2025/8/14.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import "FootChatSocketService.h"
#import "SRWebSocket.h"
#import "FootChatClientService.h"
#import "FootChatIMService.h"
#import "FootChatMessageStore.h"
#import "FootChatTextMessageContent.h"
#import "FootChatMessageContentFactory.h"
#import "FootChatNetworkService.h"
#import "FootChatConversationStore.h"
#import "FootChatGroupStore.h"
#import "FootChatImageMessageContent.h"
#import "FootChatVideoMessageContent.h"
#import "FootChatLocationMessageContent.h"
#import "FootChatFileMessageContent.h"
#import "FootChatCompositeMessageContent.h"
#import "FootChatUnknownMessageContent.h"
#import "FootChatStickerMessageContent.h"
#import "FootChatRecallMessageContent.h"
#import "FootChatCreateGroupNotificationContent.h"
#import "FootChatAddGroupeMemberNotificationContent.h"
#import "FootChatKickoffGroupMemberVisibleNotificationContent.h"
#import "FootChatQuitGroupVisibleNotificationContent.h"
#import "FootChatDismissGroupNotificationContent.h"
#import "FootChatTransferGroupOwnerNotificationContent.h"
#import "FootChatChangeGroupNameNotificationContent.h"
#import "FootChatModifyGroupAliasNotificationContent.h"
#import "FootChatChangeGroupPortraitNotificationContent.h"
#import "FootChatGroupMuteNotificationContent.h"
#import "FootChatGroupJoinTypeNotificationContent.h"
#import "FootChatGroupPrivateChatNotificationContent.h"
#import "FootChatGroupSetManagerNotificationContent.h"
#import "FootChatGroupMemberMuteNotificationContent.h"
#import "FootChatGroupMemberAllowNotificationContent.h"
#import "FootChatModifyGroupExtraNotificationContent.h"
#import "FootChatModifyGroupMemberExtraNotificationContent.h"
#import "FootChatGroupSettingsNotificationContent.h"
#import "FootChatAnnouncementMessageContent.h"
#import "FootChatCardMessageContent.h"
#import "FootChatSnowflakeGenerator.h"
#import "FootChatLinkMessageContent.h"
#import "FootChatSoundMessageContent.h"
#import "FootChatCompressionDictionary.h"

#import "FootChatJSONHelper.h"
#import "Common.h"
#import <zlib.h>
#import <UIKit/UIKit.h>
#import <SystemConfiguration/SystemConfiguration.h>
#import <netinet/in.h>
#import <Network/Network.h>

NSString *const kQXQPresenceResyncNotification = @"kQXQPresenceResyncNotification";
NSString *const kQXQGroupDismissedNotification = @"kQXQGroupDismissedNotification";

#if DEBUG
#define QXQWSLog(...) NSLog(__VA_ARGS__)
#define QXQWSDiagnostic(...) do { __VA_ARGS__; } while (0)
#else
// Do not evaluate log arguments (formatting, network snapshots, etc.) in Release.
#define QXQWSLog(...) do {} while (0)
#define QXQWSDiagnostic(...) do {} while (0)
#endif

static NSString * const kFootChatClientIdKey = @"srim.client.id";
static NSUInteger const kFootChatLogChunkLength = 800;
static NSUInteger const kFootChatZlibOutputChunkLength = 64 * 1024;

// 2026-11-11 收到的消息字段类型防护（Rustrak QXQ-IOS-1-15 同类）：一条消息里某个字段类型不对时不让整个 App 闪退。
// 只拦截原来一定会崩的类型，原来能正常处理的类型（字符串、数字等）原样返回，正常消息结果不变。
// 标量字段（ID、名字、文字等）：值是字典或数组时当作没有；字符串、数字等原样返回。
static id QXQScalar(id value) {
    if ([value isKindOfClass:[NSDictionary class]] || [value isKindOfClass:[NSArray class]]) return nil;
    return value;
}
// 列表字段（成员列表等）：不是数组时当作没有。
static NSArray *QXQArray(id value) {
    return [value isKindOfClass:[NSArray class]] ? value : nil;
}
// 数字字段（宽高、时长、type 等）：没有数字取值方法（字典、数组）时当作 0；数字、数字字符串照常取值。
static id QXQNumber(id value) {
    return [value respondsToSelector:@selector(doubleValue)] ? value : nil;
}
// 2026-12-03 服务端 seq：只接受整数（数字或纯数字字符串），其他（缺失、NSNull、小数、乱码）当作没有，与 PC 端 _parseServerInt 一致。
static NSNumber *QXQServerSeq(id value) {
    if ([value isKindOfClass:[NSNumber class]]) {
        NSNumber *n = value;
        if (CFNumberIsFloatType((__bridge CFNumberRef)n) && n.doubleValue != floor(n.doubleValue)) return nil;
        return @(n.longLongValue);
    }
    if ([value isKindOfClass:[NSString class]]) {
        NSString *s = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (s.length == 0) return nil;
        NSScanner *scanner = [NSScanner scannerWithString:s];
        long long v = 0;
        if ([scanner scanLongLong:&v] && scanner.isAtEnd) return @(v);
    }
    return nil;
}
// 成员 ID 列表：数组原样；逗号分隔的字符串拆成数组（设置管理员通知已有这种格式）；其他当作没有。
static NSArray *QXQIdList(id value) {
    if ([value isKindOfClass:[NSString class]] && [value length] > 0) return [value componentsSeparatedByString:@","];
    return QXQArray(value);
}

static BOOL FootChatCanBatchStoreMessage(int type) {
    switch (type) {
        case MESSAGE_CONTENT_TYPE_TEXT:
        case MESSAGE_CONTENT_TYPE_SOUND:
        case MESSAGE_CONTENT_TYPE_IMAGE:
        case MESSAGE_CONTENT_TYPE_LOCATION:
        case MESSAGE_CONTENT_TYPE_FILE:
        case MESSAGE_CONTENT_TYPE_VIDEO:
        case MESSAGE_CONTENT_TYPE_STICKER:
        case MESSAGE_CONTENT_TYPE_LINK:
        case MESSAGE_CONTENT_TYPE_CARD:
            return YES;
        default:
            return NO;
    }
}

static inline void removePendingNotifyMessageByUid(NSMutableArray<FootChatMessage *> *messages, long long messageUid) {
    if (messages.count == 0 || messageUid <= 0) {
        return;
    }
    NSIndexSet *indexes = [messages indexesOfObjectsPassingTest:^BOOL(FootChatMessage * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
        return obj.messageUid == messageUid;
    }];
    if (indexes.count > 0) {
        [messages removeObjectsAtIndexes:indexes];
    }
}


// 2026-12-03 撤回/删除通知的归属校验（与 PC dbUtils._isRefOperableBy 规则相同）。
// ref 是通知里的字段，群里任何人都能把它指向别人的 messageUid（uid 对群成员可见）。不校验的话，
// 伪造一条撤回就能把别人的消息从接收方本地删掉。规则：只能操作同一会话里通知发送者本人发出的消息；
// 群主、管理员可以操作本群任意消息。本地没有原消息时放行（删除本来就是空操作）。
static NSString *QXQIdString(id value) {
    if ([value isKindOfClass:[NSString class]]) return value;
    if ([value isKindOfClass:[NSNumber class]]) return [value stringValue];
    return nil;
}
static BOOL QXQCanOperateRefMessage(NSString *operatorId, long long refUid, FootChatConversation *conversation) {
    if (refUid <= 0) return YES;
    FootChatMessage *target = [[FootChatMessageStore sharedManager] getDBMessageByUid:refUid];
    if (!target) return YES;
    if (operatorId.length == 0) return NO;
    if ([QXQIdString(target.fromUser) isEqualToString:operatorId]) return YES;
    if (conversation.type == Group_Type && target.conversation.type == Group_Type &&
        [target.conversation.target isEqualToString:conversation.target]) {
        FootChatGroupInfo *group = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:conversation.target];
        if (group && [QXQIdString(group.owner) isEqualToString:operatorId]) return YES;
        FootChatGroupMember *member = [[FootChatGroupStore sharedManager] getGroupMember:conversation.target memberId:operatorId];
        if (member && (member.type == Member_Type_Manager || member.type == Member_Type_Owner)) return YES;
    }
    return NO;
}

// 握手超时（秒）。原来用 NSURLRequest 默认的 60 秒，断网期间发起的一次连接要卡 60 秒才失败、进入下一次重连。
static const NSTimeInterval kConnectTimeout = 20;
// 心跳间隔 20 秒；连续这么久没收到服务器任何数据（pong 或消息），认为连接已失效（半开），主动重连。
static const NSTimeInterval kHeartbeatDeadInterval = 65;
// 网络恢复 / 切换网卡时探测旧连接的等待时间（秒）。
static const NSTimeInterval kProbeTimeout = 8;

typedef NS_ENUM(NSInteger, FootChatConnectionStatus) {
    FootChatConnectionStatusTimeInconsistent   = -9,
    FootChatConnectionStatusNotLicensed        = -8,
    FootChatConnectionStatusKickedoff          = -7,
    FootChatConnectionStatusSecretKeyMismatch  = -6,
    FootChatConnectionStatusTokenIncorrect     = -5,
    FootChatConnectionStatusServerDown         = -4,
    FootChatConnectionStatusRejected           = -3,
    FootChatConnectionStatusLogout             = -2,
    FootChatConnectionStatusUnconnected        = -1,
    FootChatConnectionStatusConnecting         = 0,
    FootChatConnectionStatusConnected          = 1,
    FootChatConnectionStatusReceiving          = 2,
    FootChatConnectionStatusActiveDisconnect   = 3, //主动断开
};

@interface FootChatSocketService() <SRWebSocketDelegate>
@property(nonatomic, strong) SRWebSocket *socket;
@property(nonatomic, copy)   NSString *host;
@property(nonatomic, assign) NSInteger port;
@property(nonatomic, copy)   NSString *token;
@property(nonatomic, copy)   NSString *userId;
//@property(nonatomic, assign) FootChatConnectionStatus currentConnectionStatus;
@property(nonatomic, assign) BOOL logined;
@property(nonatomic, assign) BOOL automaticReconnectSuspended;
@property(nonatomic, assign) NSUInteger connectionGeneration;
@property(nonatomic, copy) dispatch_block_t retryBlock;
// 连续自动重连失败次数，连接成功（webSocketDidOpen）后清零，用于计算重连间隔。
@property(nonatomic, assign) NSUInteger reconnectAttempt;
// 网络状态监听（Network.framework）。SCNetworkReachability 在新系统和模拟器上回调不可靠。
@property(nonatomic, strong) nw_path_monitor_t reconnectPathMonitor;
@property(nonatomic, assign) BOOL lastNetworkReachable;
// 上一次网络路径用的网卡（Wi-Fi / 蜂窝 / 有线），用来判断网络切换。
@property(nonatomic, assign) nw_interface_type_t lastNetworkInterfaceType;
// 当前连接最近一次收到服务器数据（握手成功、消息、pong）的时间（systemUptime），用于判断连接是否已失效。
@property(nonatomic, assign) NSTimeInterval lastInboundActivity;
// 当前连接是否收到过至少一次 pong。收到过才启用心跳超时判断，服务器不回 pong 时不会误判断线。
@property(nonatomic, assign) BOOL receivedPongOnCurrentSocket;
@property(nonatomic, strong) NSTimer *heartbeatTimer;
@property(nonatomic, strong) NSMutableArray<id<FootChatSocketMessageFilter>> *filters;
@property(nonatomic, assign) int64_t bytesSend;
@property(nonatomic, assign) int64_t bytesRecv;
// Diagnostic timestamps use monotonic time and are only accessed on the delegate/main queue.
@property(nonatomic, copy) NSString *diagnosticConnectionId;
@property(nonatomic) NSTimeInterval diagnosticStarted;
@property(nonatomic) NSTimeInterval diagnosticOpened;
@property(nonatomic) NSTimeInterval diagnosticReceived;
@property(nonatomic) NSTimeInterval diagnosticPing;
@property(nonatomic) NSTimeInterval diagnosticPong;
@property(nonatomic) NSUInteger diagnosticFrames;
@property(nonatomic) NSUInteger diagnosticBytes;

@property (nonatomic, strong) dispatch_queue_t msgProcessQueue;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *pendingMessages;
@property (nonatomic, assign) NSUInteger pendingMessageHead;
@property (nonatomic, assign) BOOL batchScheduled;

@property (nonatomic, assign) long long loadLastId;
@property (nonatomic, assign) BOOL remoteHistoryProcessing;
@property (nonatomic, assign) BOOL historyCompletionNotified;
@property (nonatomic, assign) BOOL remoteMessageSyncInProgress;
@property (nonatomic, assign) long long remoteMessageSyncMaxServerTime;
@property (nonatomic, copy) NSString *historyProgressState;
@property (nonatomic) unsigned long long historyProgressTotal;
@property (nonatomic) unsigned long long historyProgressProcessed;
@property (nonatomic) NSTimeInterval historyProgressLastNotification;
// 2026-12-08 WS type=3：当前连接内每个用户已收到的最大 version，只在 msgProcessQueue 读写，每次连接打开时清空。
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *presenceVersions;
// 2026-12-08 待合并的在线事件（主线程读写）：userId -> 最新一条事件，0.3 秒合并成一次通知。
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *pendingPresenceEvents;
@property (nonatomic, assign) BOOL presenceFlushScheduled;
// 2026-12-08 全会话最近消息任务（/message/loadAllHistoryAsync）的 taskId；空 = 没有进行中的任务或冲突任务（接受任意本 scope 标记）
@property (nonatomic, copy) NSString *recentHistoryTaskId;
@property (nonatomic, assign) BOOL recentHistoryActive;
@end


// 合并转发：推送里如果已经带着聊天记录内容（安卓端可直接预览，说明内容可能随消息下发），
// 直接取出，不用等下载 remoteUrl。依次检查常见位置：content / extra / binaryContent / data。
// 返回 {"ms":[...]} 的 JSON 数据；source 输出命中的字段名（只用于日志）。
static NSData *QXQCompositeInlineData(NSDictionary *cleanDict, NSDictionary *extraDic, NSString **source) {
    NSData *(^fromValue)(id) = ^NSData *(id v) {
        if (!v || v == (id)kCFNull) return nil;
        id obj = v;
        if ([v isKindOfClass:NSString.class]) {
            NSString *str = (NSString *)v;
            if (str.length < 2) return nil;
            NSData *d = [str dataUsingEncoding:NSUTF8StringEncoding];
            obj = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
            if (!obj) {
                // 可能是 base64 编码的 JSON
                NSData *b = [[NSData alloc] initWithBase64EncodedString:str options:NSDataBase64DecodingIgnoreUnknownCharacters];
                obj = b ? [NSJSONSerialization JSONObjectWithData:b options:0 error:nil] : nil;
            }
        }
        if ([obj isKindOfClass:NSArray.class] && [obj count] && [[obj firstObject] isKindOfClass:NSDictionary.class]) {
            obj = @{@"ms": obj};
        }
        if (![obj isKindOfClass:NSDictionary.class]) return nil;
        id ms = ((NSDictionary *)obj)[@"ms"];
        if (![ms isKindOfClass:NSArray.class] || [ms count] == 0) return nil;
        return [NSJSONSerialization dataWithJSONObject:@{@"ms": ms} options:0 error:nil];
    };
    NSArray *candidates = @[@[@"content", cleanDict[@"content"] ?: NSNull.null],
                            @[@"extra", cleanDict[@"extra"] ?: NSNull.null],
                            @[@"extra.ms", [extraDic isKindOfClass:NSDictionary.class] ? (extraDic[@"ms"] ?: NSNull.null) : NSNull.null],
                            @[@"extra.content", [extraDic isKindOfClass:NSDictionary.class] ? (extraDic[@"content"] ?: NSNull.null) : NSNull.null],
                            @[@"binaryContent", cleanDict[@"binaryContent"] ?: NSNull.null],
                            @[@"data", cleanDict[@"data"] ?: NSNull.null]];
    for (NSArray *c in candidates) {
        NSData *d = fromValue(c[1]);
        if (d) { if (source) *source = c[0]; return d; }
    }
    return nil;
}

@implementation FootChatSocketService

- (void)logConnectionDiagnostic:(NSString *)event socket:(SRWebSocket *)socket detail:(NSString *)detail {
#if DEBUG
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    struct sockaddr_in address = {0};
    address.sin_len = sizeof(address);
    address.sin_family = AF_INET;
    SCNetworkReachabilityRef reachability = SCNetworkReachabilityCreateWithAddress(NULL, (const struct sockaddr *)&address);
    SCNetworkReachabilityFlags flags = 0;
    BOOL known = reachability && SCNetworkReachabilityGetFlags(reachability, &flags);
    if (reachability) CFRelease(reachability);
    QXQWSLog(@"[WS diag] event=%@ epochMs=%.0f id=%@ generation=%lu socket=%p endpoint=%@://%@:%@%@ uid=%@ cid=%@ state=%ld appState=%ld networkKnown=%d networkFlags=0x%x ageMs=%.0f openAgeMs=%.0f recvAgoMs=%.0f pingAgoMs=%.0f pongAgoMs=%.0f frames=%lu bytes=%lu %@",
          event, NSDate.date.timeIntervalSince1970 * 1000, self.diagnosticConnectionId ?: @"none",
          (unsigned long)self.connectionGeneration, socket, socket.url.scheme, socket.url.host,
          socket.url.port ?: @443, @"/[redacted]", self.userId ?: @"", [self getClientId],
          (long)socket.readyState, (long)UIApplication.sharedApplication.applicationState, known, (unsigned int)flags,
          self.diagnosticStarted ? (now - self.diagnosticStarted) * 1000 : -1,
          self.diagnosticOpened ? (now - self.diagnosticOpened) * 1000 : -1,
          self.diagnosticReceived ? (now - self.diagnosticReceived) * 1000 : -1,
          self.diagnosticPing ? (now - self.diagnosticPing) * 1000 : -1,
          self.diagnosticPong ? (now - self.diagnosticPong) * 1000 : -1,
          (unsigned long)self.diagnosticFrames, (unsigned long)self.diagnosticBytes, detail ?: @"");
#endif
}

- (void)logLargeMessage:(NSString *)logText prefix:(NSString *)prefix {
#if DEBUG
    if (logText.length == 0) {
        QXQWSLog(@"%@", prefix ?: @"");
        return;
    }

    NSUInteger length = logText.length;
    for (NSUInteger location = 0; location < length; location += kFootChatLogChunkLength) {
        NSUInteger chunkLength = MIN(kFootChatLogChunkLength, length - location);
        NSString *chunk = [logText substringWithRange:NSMakeRange(location, chunkLength)];
        QXQWSLog(@"%@[%lu]: %@", prefix ?: @"", (unsigned long)(location / kFootChatLogChunkLength), chunk);
    }
#endif
}

- (NSString *)webSocketURLStringWithZlibFlag:(NSString *)urlString {
    if (urlString.length == 0 || [urlString rangeOfString:@"isZlib="].location != NSNotFound) {
        return urlString;
    }
    NSString *separator = [urlString rangeOfString:@"?"].location == NSNotFound ? @"?" : @"&";
    return [urlString stringByAppendingFormat:@"%@isZlib=1", separator];
}

- (NSData *)zlibDictionaryData {
    return FootChatCompressionDictionaryData();
}

- (BOOL)isPlainJSONPayloadData:(NSData *)data {
    if (data.length == 0) {
        return NO;
    }
    const uint8_t *bytes = data.bytes;
    for (NSUInteger i = 0; i < data.length; i++) {
        uint8_t c = bytes[i];
        if (c == ' ' || c == '\n' || c == '\r' || c == '\t') {
            continue;
        }
        return c == '{' || c == '[';
    }
    return NO;
}

- (NSData *)inflateZlibPayloadData:(NSData *)data {
    if (data.length == 0) {
        return nil;
    }
    const uint8_t *bytes = data.bytes;
    if (bytes[0] != 0x78) {
        return nil;
    }

    QXQWSLog(@"FootChatWS received zlib payload, compressed bytes: %lu", (unsigned long)data.length);

    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    stream.next_in = (Bytef *)data.bytes;
    stream.avail_in = (uInt)data.length;

    int status = inflateInit(&stream);
    if (status != Z_OK) {
        return nil;
    }

    NSMutableData *output = [NSMutableData dataWithLength:MAX(data.length * 4, kFootChatZlibOutputChunkLength)];
    NSData *dictionary = [self zlibDictionaryData];

    do {
        if (stream.total_out >= output.length) {
            output.length += kFootChatZlibOutputChunkLength;
        }
        stream.next_out = (Bytef *)output.mutableBytes + stream.total_out;
        stream.avail_out = (uInt)(output.length - stream.total_out);

        status = inflate(&stream, Z_NO_FLUSH);
        if (status == Z_NEED_DICT && dictionary.length > 0) {
            status = inflateSetDictionary(&stream, dictionary.bytes, (uInt)dictionary.length);
            if (status == Z_OK) {
                status = inflate(&stream, Z_NO_FLUSH);
            }
        }
    } while (status == Z_OK);

    if (status != Z_STREAM_END) {
        QXQWSLog(@"FootChatWS inflate failed status: %d", status);
        inflateEnd(&stream);
        return nil;
    }

    output.length = stream.total_out;
    inflateEnd(&stream);
    QXQWSLog(@"FootChatWS inflate success, compressed bytes: %lu, decompressed bytes: %lu",
          (unsigned long)data.length,
          (unsigned long)output.length);
    return output;
}

- (NSData *)payloadDataFromWebSocketMessage:(id)message {
    if ([message isKindOfClass:NSData.class]) {
        return message;
    } else if ([message isKindOfClass:NSString.class]) {
        return [(NSString *)message dataUsingEncoding:NSUTF8StringEncoding];
    } else {
        return [[message description] dataUsingEncoding:NSUTF8StringEncoding];
    }
}

- (NSData *)decodedPayloadDataFromPayloadData:(NSData *)data {
    if ([self isPlainJSONPayloadData:data]) {
        return data;
    }
    NSData *inflated = [self inflateZlibPayloadData:data];
    return inflated ?: data;
}

- (void)refreshGroupInfoViaGroupService:(NSString *)groupId {
    Class groupServiceClass = NSClassFromString(@"FootChatGroupService");
    SEL sharedSelector = NSSelectorFromString(@"shared");
    SEL getGroupInfoSelector = NSSelectorFromString(@"getGroupInfo:refresh:success:error:");
    if (!groupServiceClass || ![groupServiceClass respondsToSelector:sharedSelector]) {
        return;
    }

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    id groupService = [groupServiceClass performSelector:sharedSelector];
#pragma clang diagnostic pop
    if (!groupService || ![groupService respondsToSelector:getGroupInfoSelector]) {
        return;
    }

    void (^successBlock)(id) = ^(id groupInfo) {
    };
    void (^errorBlock)(int, NSString *) = ^(int code, NSString *msg) {
    };

    NSMethodSignature *signature = [groupService methodSignatureForSelector:getGroupInfoSelector];
    if (!signature) {
        return;
    }

    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
    invocation.target = groupService;
    invocation.selector = getGroupInfoSelector;
    BOOL refresh = YES;
    [invocation setArgument:&groupId atIndex:2];
    [invocation setArgument:&refresh atIndex:3];
    [invocation setArgument:&successBlock atIndex:4];
    [invocation setArgument:&errorBlock atIndex:5];
    [invocation invoke];
}

+ (instancetype)sharedInstance {
    static FootChatSocketService *ins;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ ins=[self new];});
    return ins;
}

- (instancetype)init {
    if (self=[super init]) {
        _filters=[NSMutableArray array];
//        _currentConnectionStatus=FootChatConnectionStatusUnconnected;
        
        _msgProcessQueue = dispatch_queue_create("com.wildfirechat.msgProcessQueue", DISPATCH_QUEUE_SERIAL);
        _pendingMessages = [NSMutableArray array];
        _presenceVersions = [NSMutableDictionary dictionary];
        _batchScheduled = NO;
        [self startReconnectReachability];
    }
    return self;
}

// 网络从不可用变为可用时，如果正在等待下一次自动重连，就取消等待、立即重连。
// 重连间隔会逐步拉长到 30 秒，没有这一步的话网络恢复后最多要等 30 多秒才连上。
// 2026-11-28 原来只在"有等待中的自动重连（retryBlock）"时才重连。网络恢复那一刻如果正好有一次断网期间发起、
// 还卡在连接中的尝试，或者旧连接没收到断开事件仍是 OPEN（半开），就什么都不做，只能等超时甚至重启 App。
// 现在：网络恢复或切换网卡（Wi-Fi ↔ 蜂窝）时，没有可用连接就丢掉旧尝试立即重连；仍是 OPEN 的连接先发 ping 探测，
// 探测超时没回应再重连。
- (void)startReconnectReachability {
    self.lastNetworkReachable = YES;
    self.lastNetworkInterfaceType = nw_interface_type_other;
    nw_path_monitor_t monitor = nw_path_monitor_create();
    __weak typeof(self) weakSelf = self;
    __block BOOL firstUpdate = YES;
    nw_path_monitor_set_update_handler(monitor, ^(nw_path_t path) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        BOOL reachable = nw_path_get_status(path) == nw_path_status_satisfied;
        nw_interface_type_t interfaceType = [self primaryInterfaceTypeOfPath:path];
        BOOL becameReachable = reachable && !self.lastNetworkReachable;
        BOOL interfaceChanged = !firstUpdate && reachable && self.lastNetworkReachable && interfaceType != self.lastNetworkInterfaceType;
        firstUpdate = NO;
        self.lastNetworkReachable = reachable;
        self.lastNetworkInterfaceType = interfaceType;
        if (!becameReachable && !interfaceChanged) return;
        if (!self.logined || self.automaticReconnectSuspended) return;
        QXQWSLog(@"[WS] network %@, socketState=%ld pending=%d", becameReachable ? @"restored" : @"interface changed",
                 (long)(self.socket ? self.socket.readyState : -1), self.retryBlock != nil);
        if (self.socket && self.socket.readyState == SR_OPEN) {
            [self probeConnectionAlive];
        } else {
            [self reconnectNow];
        }
    });
    // 回调直接在主队列执行，与 retryConnect / connect 所在线程一致。
    nw_path_monitor_set_queue(monitor, dispatch_get_main_queue());
    nw_path_monitor_start(monitor);
    self.reconnectPathMonitor = monitor;
}

- (nw_interface_type_t)primaryInterfaceTypeOfPath:(nw_path_t)path {
    if (nw_path_uses_interface_type(path, nw_interface_type_wifi)) return nw_interface_type_wifi;
    if (nw_path_uses_interface_type(path, nw_interface_type_cellular)) return nw_interface_type_cellular;
    if (nw_path_uses_interface_type(path, nw_interface_type_wired)) return nw_interface_type_wired;
    return nw_interface_type_other;
}

// 立即重连：丢掉当前 socket（不管处于连接中、OPEN 还是关闭中），重连间隔清零后马上 connect。
- (void)reconnectNow {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self reconnectNow]; });
        return;
    }
    // 退出登录 / 被踢（1008）后 logined 为 NO，不能拿失效凭证重连。
    if (!self.logined || self.userId.length == 0 || self.token.length == 0) return;
    QXQWSLog(@"[WS] reconnect now, socketState=%ld status=%d", (long)(self.socket ? self.socket.readyState : -1), self.currentConnectionStatus);
    [self cancelPendingReconnect];
    self.reconnectAttempt = 0;
    [self dropCurrentSocket];
    [self connect:self.userId token:self.token];
}

// 连接仍是 OPEN 时发一个 ping，kProbeTimeout 秒内没有收到任何数据（pong 或消息）就认为连接已失效并重连。
- (void)probeConnectionAlive {
    if (self.socket.readyState != SR_OPEN) return;
    NSTimeInterval probeAt = NSProcessInfo.processInfo.systemUptime;
    NSUInteger generation = self.connectionGeneration;
    [self.socket sendPing:nil error:NULL];
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kProbeTimeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || generation != self.connectionGeneration) return;
        if (!self.socket || self.socket.readyState != SR_OPEN) return;
        if (self.lastInboundActivity >= probeAt) return;
        QXQWSLog(@"[WS] probe timeout, connection dead");
        [self reconnectNow];
    });
}

// 关掉当前 socket，不再接收它的回调。
- (void)dropCurrentSocket {
    [self stopHeartbeat];
    if (!self.socket) return;
    QXQWSDiagnostic([self logConnectionDiagnostic:@"local-close" socket:self.socket detail:@"source=reconnect-now"]);
    self.socket.delegate = nil;
    [self.socket close];
    self.socket = nil;
}

#pragma mark - Remote message offset

- (NSString *)remoteMessageOffsetKey {
    NSString *userId = self.userId;
    if (userId.length == 0) {
        userId = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"];
    }
    if (userId.length == 0) {
        return nil;
    }
    return [NSString stringWithFormat:@"lastLoadRemoteMessageTs_%@", userId];
}

- (void)persistRemoteMessageOffset:(long long)serverTime {
    if (serverTime <= 0) {
        return;
    }

    @synchronized (self) {
        NSString *key = [self remoteMessageOffsetKey];
        if (key.length == 0) {
            return;
        }
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        long long currentOffset = [[defaults objectForKey:key] longLongValue];
        if (serverTime > currentOffset) {
            [defaults setObject:@(serverTime) forKey:key];
        }
    }
}

- (void)beginRemoteMessageSync {
    @synchronized (self) {
        if (self.remoteMessageSyncInProgress) {
            return;
        }
        self.remoteMessageSyncInProgress = YES;
        self.remoteMessageSyncMaxServerTime = 0;
    }
}

- (BOOL)processingRemoteHistory {
    @synchronized (self) { return self.remoteHistoryProcessing; }
}

- (NSDictionary<NSString *, id> *)remoteHistoryProgress {
    @synchronized (self) {
        return @{@"state": self.historyProgressState ?: @"idle",
                 @"processed": @(self.historyProgressProcessed), @"total": @(self.historyProgressTotal)};
    }
}

- (void)publishHistoryProgress:(BOOL)force {
    @synchronized (self) {
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        if (!force && now - self.historyProgressLastNotification < 0.5) return;
        self.historyProgressLastNotification = now;
    }
    // No per-message dispatches or timers. Observers read the current snapshot to avoid stale queued UI updates.
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:FootChatRemoteHistoryProgressNotification object:self];
    });
}

- (void)beginHistoryProgressWithCount:(id)count {
    long long total = [count respondsToSelector:@selector(longLongValue)] ? [count longLongValue] : 0;
    @synchronized (self) {
        self.historyProgressState = @"running";
        self.historyProgressTotal = total > 0 ? (unsigned long long)total : 0;
        self.historyProgressProcessed = 0;
    }
    [self publishHistoryProgress:YES];
}

- (void)advanceHistoryProgress:(NSUInteger)count {
    if (count == 0) return;
    @synchronized (self) {
        if (![self.historyProgressState isEqualToString:@"running"]) return;
        self.historyProgressProcessed += count;
    }
    [self publishHistoryProgress:NO];
}

- (void)resetRemoteHistoryProcessing {
    BOOL interrupted = NO;
    @synchronized (self) {
        interrupted = [self.historyProgressState isEqualToString:@"running"];
        if (interrupted) self.historyProgressState = @"interrupted";
        self.remoteHistoryProcessing = NO;
        self.historyCompletionNotified = NO;
        self.loadLastId = 0;
    }
    if (interrupted) [self publishHistoryProgress:YES];
}

// 必须在前序及最后一条消息提交后调用。兼容 lastId 结束方式，但不改变 offset 提交规则。
- (void)finishProcessingRemoteHistory {
    @synchronized (self) {
        if (self.historyCompletionNotified) return;
        self.historyCompletionNotified = YES;
        self.historyProgressState = @"finished";
        self.remoteHistoryProcessing = NO;
        self.loadLastId = 0;
    }
    [self publishHistoryProgress:YES];
    NSUInteger generation = self.connectionGeneration;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (generation != self.connectionGeneration || !self.logined) return;
        [[NSNotificationCenter defaultCenter] postNotificationName:@"LoadWsEnd" object:nil];
    });
}

- (void)cancelRemoteMessageSync {
    @synchronized (self) {
        self.remoteMessageSyncInProgress = NO;
        self.remoteMessageSyncMaxServerTime = 0;
    }
}

- (void)recordRemoteMessageServerTime:(long long)serverTime {
    if (serverTime <= 0) {
        return;
    }

    @synchronized (self) {
        if (self.remoteMessageSyncInProgress) {
            self.remoteMessageSyncMaxServerTime = MAX(self.remoteMessageSyncMaxServerTime, serverTime);
            return;
        }
    }
    [self persistRemoteMessageOffset:serverTime];
}

- (void)completeRemoteMessageSync {
    long long maxServerTime = 0;
    @synchronized (self) {
        if (!self.remoteMessageSyncInProgress) {
            return;
        }
        maxServerTime = self.remoteMessageSyncMaxServerTime;
        self.remoteMessageSyncInProgress = NO;
        self.remoteMessageSyncMaxServerTime = 0;
    }
    [self persistRemoteMessageOffset:maxServerTime];
}

- (void)setServerAddress:(NSString *)host port:(NSInteger)port {
    self.host=host;
    self.port=port;
}

- (NSString *)getClientId {
    NSString *cid = [[NSUserDefaults standardUserDefaults] stringForKey:kFootChatClientIdKey];
    if (!cid) {
        cid = [[NSUUID UUID] UUIDString];
        [[NSUserDefaults standardUserDefaults] setObject:cid forKey:kFootChatClientIdKey];
    }
    return cid;
}

- (int64_t)connect:(NSString *)userId token:(NSString *)token {
    if (![NSThread isMainThread]) {
        __block int64_t result;
        dispatch_sync(dispatch_get_main_queue(), ^{ result = [self connect:userId token:token]; });
        return result;
    }
    if (userId.length == 0 || token.length == 0) return -1;
    if ([self.userId isEqualToString:userId] && [self.token isEqualToString:token] &&
        self.socket && (self.socket.readyState == SR_CONNECTING || self.socket.readyState == SR_OPEN)) {
        return 0;
    }
    [self cancelPendingReconnect];
    self.connectionGeneration += 1;
    [self stopHeartbeat];
    [self cancelRemoteMessageSync];
    [self resetRemoteHistoryProcessing];
    if (self.socket) {
        QXQWSDiagnostic([self logConnectionDiagnostic:@"local-close" socket:self.socket detail:@"source=connect-replace"]);
        self.socket.delegate = nil;
        [self.socket close];
        self.socket = nil;
    }
    
    self.userId = userId;
    self.token = token;
    self.logined = YES;
    self.automaticReconnectSuspended = NO;
    [self changeStatus:FootChatConnectionStatusConnecting];
//    NSURL *url=[NSURL URLWithString:[NSString stringWithFormat:@"wss://%@@%ld/ws?uid=%@&token=%@&cid=%@", self.host,(long)self.port,userId,token,[self getClientId]]];
    NSString *urlString = self.webSocketURLRewriter ? self.webSocketURLRewriter(token) : token;
    if (urlString.length == 0) urlString = token;
    urlString = [self webSocketURLStringWithZlibFlag:urlString];
    NSURL *url=[NSURL URLWithString:urlString];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.timeoutInterval = kConnectTimeout;
    self.lastInboundActivity = 0;
    self.receivedPongOnCurrentSocket = NO;
    self.socket = [[SRWebSocket alloc] initWithURLRequest:request];
    self.socket.delegate = self;
    self.socket.delegateDispatchQueue = dispatch_get_main_queue();
#if DEBUG
    self.diagnosticConnectionId = NSUUID.UUID.UUIDString;
    self.diagnosticStarted = NSProcessInfo.processInfo.systemUptime;
    self.diagnosticOpened = self.diagnosticReceived = self.diagnosticPing = self.diagnosticPong = 0;
    self.diagnosticFrames = self.diagnosticBytes = 0;
#endif
    QXQWSDiagnostic([self logConnectionDiagnostic:@"connect" socket:self.socket detail:nil]);
    [self.socket open];
    
    QXQWSLog(@"[WS] connect generation=%lu socket=%p", (unsigned long)self.connectionGeneration, self.socket);
    return 0;
}

- (void)disconnect:(BOOL)disablePush clearSession:(BOOL)clearSession {
    if (![NSThread isMainThread]) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [self disconnect:disablePush clearSession:clearSession]; });
        return;
    }
    QXQWSDiagnostic([self logConnectionDiagnostic:@"local-close" socket:self.socket detail:[NSString stringWithFormat:@"source=disconnect disablePush=%d clearSession=%d", disablePush, clearSession]]);
    self.automaticReconnectSuspended = YES;
    [self cancelPendingReconnect];
    self.connectionGeneration += 1;
    [self cancelRemoteMessageSync];
    [self resetRemoteHistoryProcessing];
    [self stopHeartbeat];
    self.socket.delegate = nil;
    [self.socket close];
    self.socket = nil;
    if (clearSession) {
        [self changeStatus:FootChatConnectionStatusActiveDisconnect];
    } else {
        self.logined = NO;
        [self changeStatus:FootChatConnectionStatusLogout];
    }
}

- (void)resumeConnectionIfNeeded {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self resumeConnectionIfNeeded]; });
        return;
    }
    // 1008/退出登录已将 logined 置 NO，回前台不能重新使用失效凭证。
    if (!self.logined) return;
    if (self.socket && (self.socket.readyState == SR_CONNECTING || self.socket.readyState == SR_OPEN)) return;
    [self connect:self.userId token:self.token];
}

- (void)forceConnect:(NSUInteger)second { // 简化：立即心跳并在 N 秒后断开
    if (self.socket.readyState != SR_OPEN) return;
    [self sendJSON:@{ @"type":@"ping" }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(second * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self cancelForceConnect];
    });
}

- (void)cancelForceConnect { /* no-op demo */ }

- (void)addReceiveMessageFilter:(id<FootChatSocketMessageFilter>)filter {
    if (filter) [self.filters addObject:filter];
}

- (void)removeReceiveMessageFilter:(id<FootChatSocketMessageFilter>)filter {
    if (!filter) return;
    [self.filters removeObject:filter];
}

- (void)sendJSON:(NSDictionary *)json {
    if (!json) return;
    if (self.socket.readyState != SR_OPEN) return;
    NSError *e=nil;
    NSData *data=[NSJSONSerialization dataWithJSONObject:json options:0 error:&e];
    if (!e) {
        self.bytesSend += data.length;
        [self.socket send:data];
        if ([self.trafficDataDelegate respondsToSelector:@selector(onTrafficData:recv:)]) {
            [self.trafficDataDelegate onTrafficData:self.bytesSend recv:self.bytesRecv];
        }
    }
}

#pragma mark - SRWebSocketDelegate
- (void)webSocketDidOpen:(SRWebSocket *)webSocket {
    if (webSocket != self.socket) return;
    QXQWSDiagnostic(self.diagnosticOpened = NSProcessInfo.processInfo.systemUptime);
    QXQWSDiagnostic([self logConnectionDiagnostic:@"open" socket:webSocket detail:nil]);
    [self cancelPendingReconnect];
    self.reconnectAttempt = 0;
    self.lastInboundActivity = NSProcessInfo.processInfo.systemUptime;
    QXQWSLog(@"<<<<<<<<<<<<<<<<<<-------- webSocketDidOpen");
    // 先冻结游标，再发布“已连接”状态，避免补拉请求发出前的实时消息越过历史消息。
    [self beginRemoteMessageSync];
    // 新连接重置在线事件版本记录（与收包同一串行队列，排在本连接的第一帧之前）。
    dispatch_async(self.msgProcessQueue, ^{
        [self.presenceVersions removeAllObjects];
    });
    // 断线期间的在线事件服务端不补发：连上后通知可见页面各查一次当前状态（不做定时轮询）。
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:kQXQPresenceResyncNotification object:nil];
    });
    [self changeStatus:FootChatConnectionStatusConnected];
    if ([self.connectToServerDelegate respondsToSelector:@selector(onConnectToServer:ip:port:)]) {
        [self.connectToServerDelegate onConnectToServer:self.host ip:@"" port:(int)self.port];
    }
    [self startHeartbeat];
}

- (void)webSocket:(SRWebSocket *)webSocket didFailWithError:(NSError *)error {
    if (webSocket != self.socket) return;
#if DEBUG
    NSError *underlying = error.userInfo[NSUnderlyingErrorKey];
    [self logConnectionDiagnostic:@"failure" socket:webSocket detail:[NSString stringWithFormat:@"domain=%@ code=%ld httpStatus=%@ underlyingDomain=%@ underlyingCode=%ld", error.domain, (long)error.code, error.userInfo[SRHTTPResponseErrorKey] ?: @"none", underlying.domain, (long)underlying.code]];
#endif

    [self stopHeartbeat];

    if (webSocket == self.socket) {
        [self cancelRemoteMessageSync];
        [self resetRemoteHistoryProcessing];
        self.socket.delegate = nil;
        self.socket = nil;
        [self changeStatus:FootChatConnectionStatusUnconnected];
        [self retryConnect];
    }
}

- (void)webSocket:(SRWebSocket *)webSocket didCloseWithCode:(NSInteger)code reason:(NSString *)reason wasClean:(BOOL)wasClean {
    if (webSocket != self.socket) return;
    QXQWSLog(@"[WS] closed generation=%lu socket=%p code=%ld clean=%d", (unsigned long)self.connectionGeneration, webSocket, (long)code, wasClean);
#if DEBUG
    NSString *safeReason = [[reason ?: @"" componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet] componentsJoinedByString:@" "];
    if (safeReason.length > 160) safeReason = [safeReason substringToIndex:160];
    [self logConnectionDiagnostic:@"closed" socket:webSocket detail:[NSString stringWithFormat:@"code=%ld clean=%d reason=%@", (long)code, wasClean, safeReason]];
#endif
    [self stopHeartbeat];

    //重新登录
    if (code == 1008) {
        [self disconnect:YES clearSession:NO];
        return;
    }
    if (webSocket == self.socket) {
        [self cancelRemoteMessageSync];
        [self resetRemoteHistoryProcessing];
        self.socket.delegate = nil;
        self.socket = nil;
        [self changeStatus:FootChatConnectionStatusUnconnected];
        [self retryConnect];
    }
}

- (void)webSocket:(SRWebSocket *)webSocket didReceivePong:(NSData *)pongPayload {
    if (webSocket != self.socket) return;
    self.lastInboundActivity = NSProcessInfo.processInfo.systemUptime;
    self.receivedPongOnCurrentSocket = YES;
    QXQWSDiagnostic(self.diagnosticPong = NSProcessInfo.processInfo.systemUptime);
    QXQWSDiagnostic([self logConnectionDiagnostic:@"pong" socket:webSocket detail:nil]);
}

#pragma mark - Heartbeat & Reconnect
- (void)startHeartbeat {
    [self stopHeartbeat];
    self.heartbeatTimer = [NSTimer scheduledTimerWithTimeInterval:20 target:self selector:@selector(ping) userInfo:nil repeats:YES];
}

- (void)stopHeartbeat {
    [self.heartbeatTimer invalidate];
    self.heartbeatTimer=nil;
}

- (void)ping {
    // 2026-11-28 原来只发 ping 不看回应。断网 / 切网后旧 TCP 常常收不到断开事件，socket 一直是 OPEN，
    // 不会触发重连。现在超过 kHeartbeatDeadInterval 秒没收到任何数据就当作失效，立即重连。
    // 只在这条连接收到过 pong 后才判断：服务器不回 pong 时退回原来的行为（不判断），不会每分钟误重连。
    if (self.socket.readyState == SR_OPEN && self.receivedPongOnCurrentSocket && self.lastInboundActivity > 0 &&
        NSProcessInfo.processInfo.systemUptime - self.lastInboundActivity > kHeartbeatDeadInterval) {
        QXQWSLog(@"[WS] heartbeat timeout, idle=%.0fs, reconnect", NSProcessInfo.processInfo.systemUptime - self.lastInboundActivity);
        [self reconnectNow];
        return;
    }
#if DEBUG
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    NSTimeInterval lateMs = self.diagnosticPing ? MAX(0, (now - self.diagnosticPing - 20) * 1000) : 0;
    NSError *error = nil;
    BOOL sent = [self.socket sendPing:nil error:&error];
    if (sent) self.diagnosticPing = now;
    [self logConnectionDiagnostic:@"ping" socket:self.socket detail:[NSString stringWithFormat:@"sent=%d timerLateMs=%.0f errorDomain=%@ errorCode=%ld", sent, lateMs, error.domain, (long)error.code]];
#else
    [self.socket sendPing:nil error:NULL];
#endif
//    [self sendJSON:@{ @"type":@"ping" }];
}

- (void)retryConnect {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self retryConnect]; });
        return;
    }
    if (!self.logined || self.automaticReconnectSuspended || self.retryBlock) return;
    if (self.socket && (self.socket.readyState == SR_CONNECTING || self.socket.readyState == SR_OPEN)) return;
    NSUInteger generation = self.connectionGeneration;
    __weak typeof(self) weakSelf = self;
    self.retryBlock = dispatch_block_create(0, ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || generation != self.connectionGeneration) return;
        self.retryBlock = nil;
        if (!self.logined || self.automaticReconnectSuspended) return;
        if (self.socket && (self.socket.readyState == SR_CONNECTING || self.socket.readyState == SR_OPEN)) return;
        // 2026-12-03 同一条线路已连续重试 3 次以上：通知上层切备用线路（和 HTTP 一起切）。
        if (self.reconnectFailureHandler && self.reconnectAttempt >= 3) self.reconnectFailureHandler(self.reconnectAttempt);
        [self connect:self.userId token:self.token];
    });
    // 原来固定每 5 秒重连一次，服务器故障或网络长时间不可用时会一直以 5 秒频率请求。
    // 现在逐步拉长：5、10、20、30 秒，之后保持 30 秒；加 0~20% 随机抖动，避免大量客户端同时重连。
    // 回到前台、重新登录等显式调用 connect: 会取消等待中的重连并立即连接，不受此间隔影响。
    static const NSTimeInterval kReconnectDelays[] = {5, 10, 20, 30};
    NSUInteger maxIndex = sizeof(kReconnectDelays) / sizeof(kReconnectDelays[0]) - 1;
    NSTimeInterval delay = kReconnectDelays[MIN(self.reconnectAttempt, maxIndex)];
    delay += delay * 0.2 * arc4random_uniform(1001) / 1000.0;
    self.reconnectAttempt += 1;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), self.retryBlock);
}

- (void)cancelPendingReconnect {
    if (self.retryBlock) {
        dispatch_block_cancel(self.retryBlock);
        self.retryBlock = nil;
    }
}

#pragma mark - helper
- (void)changeStatus:(FootChatConnectionStatus)status {
    _currentConnectionStatus = status;
    
    [[NSNotificationCenter defaultCenter] postNotificationName:kConnectionStatusChanged object:@(self.currentConnectionStatus)];
    if ([self.connectionStatusDelegate respondsToSelector:@selector(onConnectionStatusChanged:)]) {
        [self.connectionStatusDelegate onConnectionStatusChanged:status];
    }
}


/*
 {
   "type": 0, // 消息类型 0 消息(保证一定收到且有记录)  2 加好友/群请求(不保证一定收到)
   "to": //接收人的Code 登陆时会返回
   "messages": [] //消息体 只有 type = 0 时才有
   "request": {} //请求消息，只有 type = 2
 }
 //消息体结构
 {
 "from": "user123",             // 发送人 ID（字符串）
 "to": "user456",               // 接收人 ID（字符串）
 "uid": "msg-001",              // 消息的唯一 ID（字符串）
 "type": 0,                     // 消息类型（int）：0=文本，1=图片，2=音频，3=文件
 "message": "Hello, world!",    // 消息文本内容（type 为 0 时使用）
 "mimeType": "text/plain",      // 文件的 MIME 类型（仅在发送文件时使用）
 "remoteUrl": "https://example.com/file.png", // 文件或媒体的远程地址
 "sendTime": 1716972000000,     // 客户端发送时间（时间戳，单位：毫秒）
 "extra": "{\"font\":\"bold\"}",// 扩展字段，通常为 JSON 字符串格式（可自定义扩展信息）
 "dropTime": 0,                 // 消息丢弃时间（默认为 0，如未设置）
 "direction": 0                 // 消息方向：0=私聊 1=群聊
 }
 //请求消息
 {
 "from": "user123", // 发送人 ID（字符串）
 "to": "user456", // 接收人 ID（字符串）
 "type": 0,  // 0 好友 1 群组
 "reason": "加个好友，一起玩游戏" //备注
 }
 
 */
- (void)webSocket:(SRWebSocket *)webSocket didReceiveMessage:(id)message {
    if (webSocket != self.socket) return;
    self.lastInboundActivity = NSProcessInfo.processInfo.systemUptime;
#if DEBUG
    self.diagnosticReceived = NSProcessInfo.processInfo.systemUptime;
    self.diagnosticFrames += 1;
    self.diagnosticBytes += [message isKindOfClass:NSData.class] ? [message length] : ([message isKindOfClass:NSString.class] ? [message lengthOfBytesUsingEncoding:NSUTF8StringEncoding] : 0);
#endif
    // 解压、JSON 和空值清理统一进入串行处理队列，避免千条历史包阻塞主线程。
    NSString *receivedUserId = [self.userId copy];
    dispatch_async(self.msgProcessQueue, ^{
        @autoreleasepool {
            // 已切换账号的旧帧不能进入新账号的待存储队列。
            if (![receivedUserId isEqualToString:self.userId]) return;
            [self processWebSocketPayload:message];
        }
    });
}

// 2026-12-08 WS type=3 在线状态事件，在 msgProcessQueue 上调用。
// 帧格式：{"code":"0","type":"3","to":"接收者","presence":{"userId","online"(bool),"changedAt","version"}}
// 不需要 ACK，不创建消息/会话，不改未读。按 userId 的 version 去重（整数比较），旧版本、重复事件丢弃。
static NSString *QXQPresenceString(id v) {
    if ([v isKindOfClass:NSString.class]) return v;
    if ([v isKindOfClass:NSNumber.class]) return [v stringValue];
    return nil;
}

+ (BOOL)isPresenceOnlineNotification:(NSNotification *)notification forUser:(NSString *)userId {
    if (userId.length == 0) return NO;
    NSArray *events = [notification.object isKindOfClass:NSArray.class] ? notification.object : nil;
    for (id e in events) {
        if (![e isKindOfClass:NSDictionary.class]) continue;
        if ([[e[@"userId"] description] isEqualToString:userId] && [e[@"online"] boolValue]) return YES;
    }
    return NO;
}

- (void)handlePresenceFrame:(NSDictionary *)json {
    NSDictionary *presence = json[@"presence"];
    NSString *to = QXQPresenceString(json[@"to"]);
    if (to.length && self.userId.length && ![to isEqualToString:self.userId]) return;

    NSString *userId = QXQPresenceString(presence[@"userId"]);
    if (userId.length == 0 || [userId isEqualToString:self.userId]) return;

    id onlineValue = presence[@"online"];
    BOOL online;
    if ([onlineValue isKindOfClass:NSNumber.class]) {
        online = [onlineValue boolValue];
    } else if ([onlineValue isKindOfClass:NSString.class]) {
        NSString *l = [onlineValue lowercaseString];
        if ([l isEqualToString:@"true"] || [l isEqualToString:@"1"]) online = YES;
        else if ([l isEqualToString:@"false"] || [l isEqualToString:@"0"]) online = NO;
        else return;
    } else {
        return;
    }

    // version 为十进制整数字符串，可能超过 JS 安全整数，按无符号 64 位整数比较，不按字符串比较。
    NSString *versionString = QXQPresenceString(presence[@"version"]);
    unsigned long long version = 0;
    if (versionString.length) {
        NSScanner *scanner = [NSScanner scannerWithString:versionString];
        if (![scanner scanUnsignedLongLong:&version] || !scanner.isAtEnd) return;
        NSNumber *last = self.presenceVersions[userId];
        if (last && version <= last.unsignedLongLongValue) return;
        self.presenceVersions[userId] = @(version);
    }
    long long changedAt = [QXQPresenceString(presence[@"changedAt"]) longLongValue];

    NSString *receivedUserId = [self.userId copy] ?: @"";
    NSDictionary *event = @{@"userId": userId, @"online": @(online), @"changedAt": @(changedAt), @"version": @(version), @"owner": receivedUserId};
    dispatch_async(dispatch_get_main_queue(), ^{
        // 好友上万时高峰期每秒可能几十个事件：同一用户只保留最新一条，0.3 秒合并成一次通知，
        // 避免每个事件都让所有存活的 cell 刷新一遍。
        if (!self.pendingPresenceEvents) self.pendingPresenceEvents = [NSMutableDictionary dictionary];
        self.pendingPresenceEvents[userId] = event;
        if (self.presenceFlushScheduled) return;
        self.presenceFlushScheduled = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self flushPendingPresenceEvents];
        });
    });
}

// 主线程。把 0.3 秒内攒下的在线事件一次写入缓存，并只发一次 kUserOnlineStateUpdated（object 为多条事件）。
- (void)flushPendingPresenceEvents {
    self.presenceFlushScheduled = NO;
    NSDictionary<NSString *, NSDictionary *> *batch = self.pendingPresenceEvents;
    self.pendingPresenceEvents = nil;
    if (batch.count == 0) return;
    NSString *currentUserId = self.userId ?: @"";
    NSMutableArray<NSDictionary *> *applied = [NSMutableArray arrayWithCapacity:batch.count];
    FootChatIMService *im = [FootChatIMService sharedWFCIMService];
    for (NSDictionary *e in batch.allValues) {
        if (![e[@"owner"] isEqualToString:currentUserId]) continue; // 已切换账号的旧事件
        NSString *uid = e[@"userId"];
        BOOL online = [e[@"online"] boolValue];
        // 缓存里没有的用户不更新：不在显示范围（如普通非好友群成员）或还没查过，等页面查询。
        if ([im applyPresenceEventForUser:uid online:online changedAt:[e[@"changedAt"] longLongValue] version:[e[@"version"] unsignedLongLongValue]]) {
            [applied addObject:@{@"userId": uid, @"online": @(online)}];
        }
    }
    QXQWSLog(@"[Presence] batch received=%lu applied=%lu", (unsigned long)batch.count, (unsigned long)applied.count);
    if (applied.count == 0) return;
    if ([self.onlineEventDelegate respondsToSelector:@selector(onOnlineEvent:)]) {
        [self.onlineEventDelegate onOnlineEvent:applied];
    }
}

- (void)processWebSocketPayload:(id)message {
    NSData *rawData = [self payloadDataFromWebSocketMessage:message];
    NSData *data = [self decodedPayloadDataFromPayloadData:rawData];
    self.bytesRecv += rawData.length;
    if ([self.trafficDataDelegate respondsToSelector:@selector(onTrafficData:recv:)]) {
        int64_t sent = self.bytesSend, received = self.bytesRecv;
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.trafficDataDelegate onTrafficData:sent recv:received];
        });
    }
    
    // 2) 解析 JSON 并将原始消息 dict 入队（尽量快，阻塞越短越好）
    NSDictionary *json = nil;
    @try {
        json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    } @catch (NSException *ex) {
        json = nil;
    }
    if (![json isKindOfClass:[NSDictionary class]]) {
        return;
    }

    // 只把原始消息对象入队，真正的解析/存库在后台串行队列完成
    NSArray *jsonmessages = json[@"messages"];
    QXQWSLog(@"[WS receive] bytes=%lu messages=%lu", (unsigned long)rawData.length,
          (unsigned long)([jsonmessages isKindOfClass:NSArray.class] ? jsonmessages.count : 0));

    if (![jsonmessages isKindOfClass:[NSArray class]] || jsonmessages.count == 0) {
        // 处理 type==2 之类的控制消息也可以在这里单独处理（下面还有分支）
        NSString *type = [NSString stringWithFormat:@"%@", json[@"type"] ?: @""];
        if ([type isEqualToString:@"3"] && [json[@"presence"] isKindOfClass:NSDictionary.class]) {
            // 2026-12-08 用户在线状态事件（后端 user-presence-ws.md），与消息内容的图片 type=3 无关。
            [self handlePresenceFrame:json];
            return;
        }
        if ([type intValue] == 2) {
            // 如果是 type==2 控制类消息（加好友/群通知），仍然在这里做快速处理并回到主线程发送通知
            NSDictionary *request = json[@"request"];
            if ([request isKindOfClass:[NSDictionary class]]) {
                int contentType = [request[@"type"] intValue];
                if (contentType == 0) {
                    // 好友申请：服务器也会推给发起方自己（多端同步）。带上发起人，前台横幅只给被申请的一方显示；
                    // 通讯录角标照常刷新（它按服务器列表重新统计，发起方不会多出数字）。
                    NSString *from = [request[@"from"] isKindOfClass:NSString.class] ? request[@"from"] :
                                     ([request[@"from"] respondsToSelector:@selector(stringValue)] ? [request[@"from"] stringValue] : @"");
#if DEBUG
                    NSString *me = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
                    NSLog(@"[FriendRequest WS] keys=%@ fromIsMe=%d hasFrom=%d",
                          [[request.allKeys sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","],
                          (int)(from.length && [from isEqualToString:me]), (int)(from.length > 0));
#endif
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [[NSNotificationCenter defaultCenter] postNotificationName:@"kTabBarClearBadgeNotification" object:@"1"
                                                                          userInfo:@{@"from": from ?: @""}];
                    });
                } else if (contentType == 1) {
                    // 群邀请之类（按你的原逻辑）
                    dispatch_async(self.msgProcessQueue, ^{
                        FootChatMessage *ret = [[FootChatMessage alloc] init];
                        ret.fromUser = @"group_message";
                        ret.serverTime = [[NSDate date] timeIntervalSince1970]*1000;
                        if (request[@"uid"]) {
                            id uidValue = request[@"uid"];
                            ret.messageUid = [uidValue longLongValue];
                        } else {
                            ret.messageUid = [[FootChatSnowflakeGenerator sharedGenerator] nextId];
                        }
                        ret.status = Message_Status_Sent;
                        ret.direction = MessageDirection_Receive;
                        FootChatConversation *conversation = [[FootChatConversation alloc] init];
                        conversation.type = Single_Type;
                        conversation.line = 0;
                        conversation.target = @"group_message";
                        ret.conversation = conversation;
                        FootChatTextMessageContent *content = [[FootChatTextMessageContent alloc] init];
                        FootChatUserInfo *inviter = [[FootChatUserStore sharedManager] getUserInfo:request[@"from"]];
                        // 有备注优先显示备注。
                        NSString *inviterName = inviter.alias.length > 0 ? inviter.alias : inviter.displayName;
                        content.text = [NSString stringWithFormat:@"%@ 邀请 您加入群聊", inviterName ?: @""];
                        ret.content = content;
                        [[FootChatMessageStore sharedManager] storeMessageAndUpdateConversation:ret];
                        NSString *inviteText = content.text ?: @"";
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [[NSNotificationCenter defaultCenter] postNotificationName:@"WSRefrshGroup" object:nil];
                            // 新的群邀请：App 在前台时显示顶部横幅（AppDelegate onIncomingGroupInvitation:）。
                            // WSRefrshGroup 也会在其他情况发出，不能用它判断"有新邀请"。
                            [[NSNotificationCenter defaultCenter] postNotificationName:@"kQXQIncomingGroupInvitation" object:nil userInfo:@{@"text": inviteText}];
                        });
                    });
                }
            }
        }
        return;
    }
    
    // 把 messages 批量入队（仅把原始 dict 入队，快速返回）
    @synchronized (self.pendingMessages) {
        for (id obj in jsonmessages) {
            if ([obj isKindOfClass:[NSDictionary class]]) {
                NSDictionary *cleanDict = [self cleanNullValue:obj]; // 复用你的 cleanNullValue
                [self.pendingMessages addObject:cleanDict];
            }
        }
    }
    
    // 调度批处理（防抖 / 分片）
    [self triggerBatchProcessingIfNeeded];
}

// ---------- 调度方法（节流/防抖） ----------
- (void)triggerBatchProcessingIfNeeded {
    @synchronized (self) {
        if (self.batchScheduled) return;
        self.batchScheduled = YES;
    }

    NSUInteger pendingCount;
    @synchronized (self.pendingMessages) {
        pendingCount = self.pendingMessages.count - self.pendingMessageHead;
    }
    // 少量实时消息仍合并 250ms；已有整批积压时只短暂让出队列，不再每 120 条空等 250ms。
    NSTimeInterval delay = pendingCount >= 120 ? 0.01 : 0.25;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), self.msgProcessQueue, ^{
        [self processPendingMessages];
    });
}

// ---------- 批处理入口（在后台串行队列里执行真正的解析 + 存库） ----------
- (void)processPendingMessages {
    NSArray<NSDictionary *> *batch = nil;
    static const NSUInteger kMaxBatchCount = 120;

    @synchronized (self.pendingMessages) {
        NSUInteger pendingCount = self.pendingMessages.count - self.pendingMessageHead;
        if (pendingCount == 0) {
            @synchronized (self) { self.batchScheduled = NO; }
            return;
        }

        NSUInteger drainCount = MIN(pendingCount, kMaxBatchCount);
        batch = [self.pendingMessages subarrayWithRange:NSMakeRange(self.pendingMessageHead, drainCount)];
        self.pendingMessageHead += drainCount;
        // 大量历史消息时，避免每批都搬移整个积压数组。定期释放已处理的前缀。
        if (self.pendingMessageHead >= 4096 || self.pendingMessageHead == self.pendingMessages.count) {
            [self.pendingMessages removeObjectsInRange:NSMakeRange(0, self.pendingMessageHead)];
            self.pendingMessageHead = 0;
        }
    }
    if (!batch || batch.count == 0) return;

    dispatch_async(self.msgProcessQueue, ^{
        [self qxq_processBatch:batch historyFetch:NO];
    });
}

// 2026-12-08 原 processPendingMessages 里的逐条处理，必须在 msgProcessQueue 上调用。
// historyFetch=YES：聊天页翻页补缺口用 /message/loadHistoryMessage 拉到的历史，只落库，不发收消息通知/提示音、不上报已读、
// 不套用未读数，也不调度下一批（下一批由 WS 自己调度）。
- (void)qxq_processBatch:(NSArray<NSDictionary *> *)batch historyFetch:(BOOL)historyFetch {
    {
        NSMutableArray<FootChatMessage *> *toNotify = [NSMutableArray arrayWithCapacity:batch.count];
        // 2026-12-08 SEQ：每个会话取 seq 最大且带 unreadCount 的一条，本批落库后套用服务端未读（参照 Mac applyMessageUnread）
        NSMutableDictionary<NSString *, NSDictionary *> *unreadByConv = [NSMutableDictionary dictionary];
        NSMutableDictionary<NSString *, FootChatConversation *> *degradedConv = [NSMutableDictionary dictionary];
        // 补拉历史期间新插入、时间落在已有消息中间的消息（对方多端逐条转发、时间相同或乱序）。
        // 不走 kReceiveMessages（不响提示音、不算新消息），单独通知已打开的聊天页插入，否则要退出重进才看到。
        NSMutableArray<FootChatMessage *> *historyInserted = [NSMutableArray array];
        NSMutableSet<NSString *> *readTimeTargets = [NSMutableSet set];
        CFAbsoluteTime batchStart = CFAbsoluteTimeGetCurrent();
        __block BOOL reachedLastRemoteMessage = NO;
        __block NSUInteger processedHistoryInBatch = 0;
        void (^flushHistoryProgress)(void) = ^{
            [self advanceHistoryProgress:processedHistoryInBatch];
            processedHistoryInBatch = 0;
        };

        NSString *myuserId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
        // 2026-12-05 同步阶段名字查不到就会显示 UID。这里把消息里出现的用户收集起来，
        // 由上层（App 侧）在同步过程中批量拉资料，避免界面上出现 @UID。
        NSMutableSet<NSString *> *nameRefUids = [NSMutableSet set];
        void (^reportNameRefUids)(void) = ^{
            if (nameRefUids.count == 0) return;
            NSArray<NSString *> *uids = nameRefUids.allObjects;
            [nameRefUids removeAllObjects];
            [[NSNotificationCenter defaultCenter] postNotificationName:kFootChatMessagesNeedUserInfo
                                                                object:nil
                                                              userInfo:@{@"userIds": uids}];
        };
        NSMutableArray<FootChatMessage *> *pendingWrites = [NSMutableArray arrayWithCapacity:50];
        void (^flushPendingWrites)(void) = ^{
            if (pendingWrites.count == 0) return;
            // 2026-12-03 已删除/撤回（有墓碑）的消息不写库、不通知。
            NSArray<FootChatMessage *> *writes = [[FootChatMessageStore sharedManager] filterTombstonedMessages:[pendingWrites copy]];
            [pendingWrites removeAllObjects];
            if (writes.count == 0) return;
            // 2026-12-05 收集这批消息涉及的用户（发送者 + @ 的目标），给上层补资料用
            for (FootChatMessage *m in writes) {
                if (m.fromUser.length && ![m.fromUser isEqualToString:myuserId]) [nameRefUids addObject:m.fromUser];
                if ([m.content isKindOfClass:[FootChatTextMessageContent class]]) {
                    NSString *text = ((FootChatTextMessageContent *)m.content).text;
                    if ([text rangeOfString:@"@{"].location != NSNotFound && text.length) {
                        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"@\\{([^\\}]+)\\}" options:0 error:nil];
                        for (NSTextCheckingResult *r in [re matchesInString:text options:0 range:NSMakeRange(0, text.length)]) {
                            if (r.numberOfRanges > 1) {
                                NSString *uid = [text substringWithRange:[r rangeAtIndex:1]];
                                if (uid.length && ![uid isEqualToString:myuserId]) [nameRefUids addObject:uid];
                            }
                        }
                    }
                }
            }
            reportNameRefUids();
            NSArray<NSNumber *> *positions = [[FootChatMessageStore sharedManager] storeReceivedMessages:writes];
            BOOL liveDelivery;
            @synchronized (self) { liveDelivery = !self.remoteHistoryProcessing; }
            for (NSUInteger i = 0; i < writes.count; i++) {
                if (historyFetch) {
                    // 翻页补拉：只落库（批事务失败时补写），聊天页随后从本地重读。
                    if (i >= positions.count) [[FootChatMessageStore sharedManager] storeMessageAndUpdateConversation:writes[i]];
                    continue;
                }
                FootChatMessage *message = writes[i];
                FootChatMessagePosition position;
                if (i < positions.count) {
                    position = positions[i].integerValue;
                } else {
                    // 批事务失败时仅重试尚未提交的后缀，不重复处理已提交部分。
                    position = [[FootChatMessageStore sharedManager] judgeMessagePosition:message];
                    [[FootChatMessageStore sharedManager] storeMessageAndUpdateConversation:message];
                }
                // 实时消息即使 serverTime 不大于本地最大值（对方多端快速逐条转发、本机自己发的消息时间偏后等），
                // 也是新收到的，必须通知聊天页，否则只存进库、要退出重进才看到。补拉历史期间仍只通知 New/First。
                if (position == FootChatMessagePositionNew || position == FootChatMessagePositionFirst ||
                    (liveDelivery && position == FootChatMessagePositionMiddle)) {
                    [toNotify addObject:message];
                } else if (!liveDelivery && position == FootChatMessagePositionMiddle) {
                    // storeReceivedMessages 保证 Middle 一定是新插入的（已存在的按 History 返回）
                    [historyInserted addObject:message];
                }
                if (![message.fromUser isEqualToString:myuserId] && message.conversation.target.length) {
                    [readTimeTargets addObject:message.conversation.target];
                }
            }
            // 提交后才通知；控制消息前会先 flush，保持更新/撤回/删除的通知顺序。
            // 2026-11-21 加 qxqReceivedBatch 标记：聊天页据此把这批更新合并到后台读库（见 FootChatMessageVC onMessageUpdated:），
            // 其他发 kMessageUpdated 的地方不带标记，处理方式不变。
            dispatch_async(dispatch_get_main_queue(), ^{
                for (FootChatMessage *message in writes) {
                    [[NSNotificationCenter defaultCenter] postNotificationName:kMessageUpdated object:@(message.messageId)
                                                                    userInfo:@{@"conversation":message.conversation, @"qxqReceivedBatch":@YES}];
                }
            });
        };
        for (NSDictionary *cleanDict in batch) {
            @autoreleasepool {
                int incomingType = [QXQNumber(cleanDict[@"type"]) intValue]; // 2026-11-11 字典/数组时 intValue 会崩
                if (!FootChatCanBatchStoreMessage(incomingType)) flushPendingWrites();
                BOOL shouldSave = YES;
                FootChatMessage *ret = [[FootChatMessage alloc] init];
                ret.fromUser = QXQScalar(cleanDict[@"from"]);
            
            // 消息方向：0=私聊 1=群聊
            FootChatConversationType conversationType = (FootChatConversationType)[QXQNumber(cleanDict[@"direction"]) intValue];
            ret.conversation = [[FootChatConversation alloc] init];
            ret.conversation.type = conversationType;
            ret.conversation.line = 0;
            
            id uidValue = cleanDict[@"uid"];
            ret.messageUid = safeParseUint64(uidValue);
            if (ret.messageUid > 0 && incomingType != MESSAGE_LOAD_TIP && incomingType != MESSAGE_LOAD_END_TIP) {
                @synchronized (self) {
                    if ([self.historyProgressState isEqualToString:@"running"]) processedHistoryInBatch++;
                }
            }
            id refValue = cleanDict[@"ref"];
            uint64_t parsedRef = safeParseUint64(refValue);
            long long operatedMessageUid = parsedRef > 0 ? (long long)parsedRef : 0;
            
            // uid=0 的控制项不代表历史结束。先记下有效 lastId，批次落库后再通知。
            if (self.loadLastId > 0 && self.loadLastId == ret.messageUid) reachedLastRemoteMessage = YES;

            id pushTimeValue = cleanDict[@"pushTime"];
            ret.serverTime = [QXQNumber(pushTimeValue) longLongValue];
            ret.seq = QXQServerSeq(cleanDict[@"seq"]); // 2026-12-03 会话内序号，入库 t_message.seq

            // 2026-11-11 字段类型不对时跳过，避免后台收消息崩溃。
            id deviceIdsValue = cleanDict[@"deviceIds"];
            NSArray *deviceIds = [deviceIdsValue isKindOfClass:[NSArray class]] ? deviceIdsValue : nil;
            NSMutableArray *toUsers = [[NSMutableArray alloc] init];
            for (NSDictionary *deviceDic in deviceIds) {
                if (![deviceDic isKindOfClass:[NSDictionary class]]) continue;
                id user = deviceDic[@"uid"];
                if (user) [toUsers addObject:user];
            }
            if (conversationType == Single_Type || conversationType == SecretChat_Type) {
                id toUser = QXQScalar(cleanDict[@"to"]);
                ret.toUsers = toUser ? @[toUser] : @[];
            } else {
                ret.toUsers = toUsers;
            }

            if ([ret.fromUser isEqualToString:[FootChatNetworkService sharedInstance].userId]) {
                ret.direction = MessageDirection_Send;
                ret.conversation.target = QXQScalar(cleanDict[@"to"]);
                // 顶层 ref 仅用于本地待发送消息回执匹配，未命中时让 DB 生成新的本地主键。
                ret.messageId = parsedRef > 0 ? parsedRef : 0;
            } else {
                ret.direction = MessageDirection_Receive;
                //单聊自来from，群聊自来to
                if (conversationType == Single_Type || conversationType == SecretChat_Type) {
                    ret.conversation.target = QXQScalar(cleanDict[@"from"]);
                } else if (conversationType == Group_Type || conversationType == Chatroom_Type || conversationType == Channel_Type)  {
                    ret.conversation.target = QXQScalar(cleanDict[@"to"]);
                }
                ret.messageId = 0;
            }
            ret.status = Message_Status_Sent;

            NSDictionary *extraDic;
            NSString *extra = cleanDict[@"extra"];
            if ([extra isKindOfClass:[NSString class]] && extra.length > 0) {
                // 2026-11-11 jsonObjectFromString 遇到非 JSON / 解析失败的 extra 会原样返回字符串，后面当字典取值会崩；
                // 消息没处理完就崩，重启重连又收到同一条再崩 → 无限闪退（Rustrak QXQ-IOS-1-15）。只接受字典。
                id extraObject = [FootChatJSONHelper jsonObjectFromString:extra];
                extraDic = [extraObject isKindOfClass:[NSDictionary class]] ? extraObject : nil;
            }

            int contentType = [QXQNumber(cleanDict[@"type"]) intValue];
            // 补拉起止标记的时间不能成为业务消息游标；其余消息在补拉结束前只记录在内存中。
            if (contentType != MESSAGE_LOAD_TIP && contentType != MESSAGE_LOAD_END_TIP) {
                [self recordRemoteMessageServerTime:ret.serverTime];
            }
            // 2026-12-08 群已解散：普通成员不再写入该群任何消息（补拉、重推都不会让会话和聊天记录回来）。
            // 群主保留会话可查看，照常写入（群主已不能发消息）。
            if (ret.conversation.type == Group_Type && contentType != MESSAGE_CONTENT_TYPE_DISMISS_GROUP &&
                [[FootChatGroupStore sharedManager] isGroupDismissed:ret.conversation.target] &&
                ![self isDismissedGroupOwner:ret.conversation.target ownerUid:nil myUserId:myuserId]) {
                continue;
            }
            FootChatMessageContent *content = nil;
            // 构建 FootChatMessagePayload
            FootChatMessagePayload *payload;
            
            // 根据 type 创建对应子类
            if (contentType == MESSAGE_CONTENT_TYPE_TEXT) {
                //文本消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatTextMessageContent alloc] init];
                
                //加好友通知
                id textMessage = cleanDict[@"message"];
                if ([textMessage isKindOfClass:[NSString class]] && [(NSString *)textMessage containsString:@"欢迎加我好友"]) {
                    flushPendingWrites();
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [[NSNotificationCenter defaultCenter] postNotificationName:kFriendListUpdated object:nil];
                    });
                }
                
                //引用
                if ([extraDic[@"ref"] isKindOfClass:[NSDictionary class]]) {
                    NSDictionary *quoteInfoDict = extraDic[@"ref"];
                    FootChatQuoteInfo *quoteInfo = [[FootChatQuoteInfo alloc] init];
                    quoteInfo.messageUid = [QXQNumber(quoteInfoDict[@"messageUid"]) longLongValue];
                    quoteInfo.userId = QXQScalar(quoteInfoDict[@"userId"]);
                    quoteInfo.userDisplayName = QXQScalar(quoteInfoDict[@"userDisplayName"]);
                    quoteInfo.messageDigest = QXQScalar(quoteInfoDict[@"messageDigest"]);
                    ((FootChatTextMessageContent *)content).quoteInfo = quoteInfo;
                }
            } else if (contentType == MESSAGE_CONTENT_TYPE_SOUND) {
                //语音消息
                content = [[FootChatSoundMessageContent alloc]init];
                payload = [[FootChatMediaMessagePayload alloc] init];
                
                ((FootChatMediaMessagePayload *)payload).remoteMediaUrl = QXQScalar(cleanDict[@"remoteUrl"]);
                ((FootChatMediaMessagePayload *)payload).localMediaPath = QXQScalar(cleanDict[@"localMediaPath"]);
                ((FootChatMediaMessagePayload *)payload).mediaType = Media_Type_VOICE;
                if (extraDic[@"duration"]) {
                    NSString *duration = [NSString stringWithFormat:@"%@",QXQScalar(extraDic[@"duration"])];
                    ((FootChatSoundMessageContent *)content).duration = [duration longLongValue];
                }
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_IMAGE) {
                //图片消息
                content = [[FootChatImageMessageContent alloc] init];
                payload = [[FootChatMediaMessagePayload alloc] init];
                ((FootChatMediaMessagePayload *)payload).remoteMediaUrl = QXQScalar(cleanDict[@"remoteUrl"]);
                ((FootChatMediaMessagePayload *)payload).localMediaPath = QXQScalar(cleanDict[@"localMediaPath"]);
                ((FootChatMediaMessagePayload *)payload).mediaType = Media_Type_IMAGE;
                if (extraDic[@"width"] && extraDic[@"height"]) {
                    CGSize imgSize = CGSizeMake([QXQNumber(extraDic[@"width"]) floatValue], [QXQNumber(extraDic[@"height"]) floatValue]);
                    ((FootChatImageMessageContent *)content).size = imgSize;
                }
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_LOCATION) {
                //位置消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatLocationMessageContent alloc] init];
            }
            
            else if (contentType == MESSAGE_CONTENT_TYPE_FILE) {
                //文件消息
                content = [[FootChatFileMessageContent alloc] init];
                payload = [[FootChatMediaMessagePayload alloc] init];
                ((FootChatMediaMessagePayload *)payload).remoteMediaUrl = QXQScalar(cleanDict[@"remoteUrl"]);
                ((FootChatMediaMessagePayload *)payload).localMediaPath = QXQScalar(cleanDict[@"localMediaPath"]);
                ((FootChatMediaMessagePayload *)payload).mediaType = Media_Type_FILE;
                
                if (extraDic[@"file_name"]) {
                    ((FootChatFileMessageContent *)content).name = QXQScalar(extraDic[@"file_name"]);
                    //                        payload.searchableContent = extraDic[@"file_name"];
                }
                if (extraDic[@"file_size"]) {
                    NSString *size = [NSString stringWithFormat:@"%@",QXQScalar(extraDic[@"file_size"])];
                    ((FootChatFileMessageContent *)content).size = [size integerValue];
                    //                        payload.content = size;
                }
                
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_VIDEO) {
                //视频消息
                content = [[FootChatVideoMessageContent alloc] init];
                payload = [[FootChatMediaMessagePayload alloc] init];
                ((FootChatMediaMessagePayload *)payload).remoteMediaUrl = QXQScalar(cleanDict[@"remoteUrl"]);
                ((FootChatMediaMessagePayload *)payload).localMediaPath = QXQScalar(cleanDict[@"localMediaPath"]);
                ((FootChatMediaMessagePayload *)payload).mediaType = Media_Type_VIDEO;
                if (extraDic[@"thumbnail"]) {
                    ((FootChatVideoMessageContent *)content).thumbnailUrl = QXQScalar(extraDic[@"thumbnail"]);
                }
                if (extraDic[@"duration"]) {
                    NSString *duration = [NSString stringWithFormat:@"%@",QXQScalar(extraDic[@"duration"])];
                    ((FootChatVideoMessageContent *)content).duration = [duration longLongValue];
                }
                if (extraDic[@"width"] && extraDic[@"height"]) {
                    CGSize imgSize = CGSizeMake([QXQNumber(extraDic[@"width"]) floatValue], [QXQNumber(extraDic[@"height"]) floatValue]);
                    ((FootChatVideoMessageContent *)content).size = imgSize;
                }
            }
  
            else if (contentType == MESSAGE_CONTENT_TYPE_STICKER) {
                //动态表情消息
                content = [[FootChatStickerMessageContent alloc] init];
                payload = [[FootChatMediaMessagePayload alloc] init];
                ((FootChatMediaMessagePayload *)payload).remoteMediaUrl = QXQScalar(cleanDict[@"remoteUrl"]);
                ((FootChatMediaMessagePayload *)payload).localMediaPath = QXQScalar(cleanDict[@"localMediaPath"]);
                ((FootChatMediaMessagePayload *)payload).mediaType = Media_Type_STICKER;
                if (extraDic[@"width"] && extraDic[@"height"]) {
                    CGSize imgSize = CGSizeMake([QXQNumber(extraDic[@"width"]) floatValue], [QXQNumber(extraDic[@"height"]) floatValue]);
                    ((FootChatStickerMessageContent *)content).size = imgSize;
                }
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_LINK) {
                //链接消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatLinkMessageContent alloc] init];
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_P_TEXT) {
                // 存储不计数文本消息，当前未实现展示，直接跳过避免影响消息流
                shouldSave = NO;
                continue;
            }

            else if (contentType == MESSAGE_CONTENT_TYPE_CARD) {
                //名片消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatCardMessageContent alloc] init];
                if (extraDic[@"targetId"]) {
                    ((FootChatCardMessageContent *)content).targetId = QXQScalar(extraDic[@"targetId"]);
                    payload.content = QXQScalar(extraDic[@"targetId"]);
                }
                if (extraDic[@"type"]) {
                    ((FootChatCardMessageContent *)content).type = [QXQNumber(extraDic[@"type"]) intValue];
                }
                if (extraDic[@"name"]) {
                    ((FootChatCardMessageContent *)content).name = QXQScalar(extraDic[@"name"]);
                }
                if (extraDic[@"displayName"]) {
                    ((FootChatCardMessageContent *)content).displayName = QXQScalar(extraDic[@"displayName"]);
                }
                if (extraDic[@"portrait"]) {
                    ((FootChatCardMessageContent *)content).portrait = QXQScalar(extraDic[@"portrait"]);
                }
                if (extraDic[@"fromUser"]) {
                    ((FootChatCardMessageContent *)content).fromUser = QXQScalar(extraDic[@"fromUser"]);
                }
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_COMPOSITE_MESSAGE) {
                // 合并转发（聊天记录）。原来这里直接跳过不入库，iPhone 收不到 Mac / PC / 其他端发来的合并转发。
                // 聊天记录内容是服务器上的 JSON 文件（remoteUrl），和文件消息一样按媒体消息解析；
                // 打开时 FootChatCompositeMessageVC 按 remoteUrl 下载并解析（content.loaded == NO）。
                content = [[FootChatCompositeMessageContent alloc] init];
                payload = [[FootChatMediaMessagePayload alloc] init];
                ((FootChatMediaMessagePayload *)payload).remoteMediaUrl = QXQScalar(cleanDict[@"remoteUrl"]);
#if DEBUG
                // 排查"合并转发打开是空的"：只打印字段名和长度，不打印内容
                {
                    NSMutableArray *desc = [NSMutableArray array];
                    for (NSString *k in [cleanDict.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
                        id v = cleanDict[k];
                        NSUInteger len = [v isKindOfClass:NSString.class] ? [(NSString *)v length] : ([v isKindOfClass:NSDictionary.class] ? [(NSDictionary *)v count] : 0);
                        [desc addObject:[NSString stringWithFormat:@"%@(%@,%lu)", k, NSStringFromClass([v class]), (unsigned long)len]];
                    }
                    NSLog(@"[Composite recv] fields=%@ extraKeys=%@", [desc componentsJoinedByString:@" "],
                          [[extraDic isKindOfClass:NSDictionary.class] ? extraDic.allKeys : @[] componentsJoinedByString:@","]);
                }
#endif
                ((FootChatMediaMessagePayload *)payload).mediaType = Media_Type_FILE;
                // 推送里带着聊天记录内容时直接用（decode 会立即解析出消息，loaded = YES，卡片马上有预览、详情不用下载）
                NSString *inlineSource = nil;
                NSData *inlineData = QXQCompositeInlineData(cleanDict, extraDic, &inlineSource);
                if (inlineData) payload.binaryContent = inlineData;
#if DEBUG
                NSLog(@"[Composite recv] inline=%@ hasRemoteUrl=%d", inlineSource ?: @"none", [cleanDict[@"remoteUrl"] length] > 0);
#endif
                // 标题：优先 content 字段（下面通用逻辑会覆盖），没有时从摘要 "[聊天记录]:标题" 里取
                NSString *summary = [cleanDict[@"message"] isKindOfClass:NSString.class] ? cleanDict[@"message"] : @"";
                NSRange sep = [summary rangeOfString:@"]:"];
                payload.content = sep.location != NSNotFound ? [summary substringFromIndex:NSMaxRange(sep)] : summary;
            }
                
            else if (contentType == MESSAGE_CONTENT_TYPE_RICH_NOTIFICATION) {
                // 富通知消息，当前未实现展示，直接跳过避免影响消息流
                shouldSave = NO;
                continue;
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_ARTICLES) {
                // 文章消息，当前未实现展示，直接跳过避免影响消息流
                shouldSave = NO;
                continue;
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_RECALL) {
                //撤回消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatRecallMessageContent alloc] init];
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_DELETE) {
                //删除消息，请勿直接发送此消息，此消息是服务器端删除时的同步消息
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_TIP) {
                //提醒消息
            }
                    
            else if (contentType == MESSAGE_Delete_Friend) {
                //删除好友
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatCardMessageContent alloc] init];
                
                if ([myuserId isEqualToString:QXQScalar(cleanDict[@"from"])]) {
                    [[FootChatMessageStore sharedManager] deleteFriendAndRelatedData:QXQScalar(cleanDict[@"to"])];
                }
                shouldSave = NO;
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kFriendListUpdated object:nil];
                });
            }
                    
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_CREATE_GROUP) {
                //创建群的通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatCreateGroupNotificationContent alloc] init];
                NSString *groupId = QXQScalar(extraDic[@"gid"]);
                ((FootChatCreateGroupNotificationContent *)content).groupId = groupId;
                ((FootChatCreateGroupNotificationContent *)content).creator = QXQScalar(extraDic[@"ownerUid"]);
                ((FootChatCreateGroupNotificationContent *)content).groupName = QXQScalar(extraDic[@"name"]);
                if (groupId.length > 0) {
                    [self refreshGroupInfoViaGroupService:groupId];
                }
                
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_ADD_GROUP_MEMBER) {
                //加群的通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatAddGroupeMemberNotificationContent alloc] init];
                NSString *groupId = QXQScalar(extraDic[@"gid"]);
                ((FootChatAddGroupeMemberNotificationContent *)content).groupId = groupId;
                ((FootChatAddGroupeMemberNotificationContent *)content).invitor = QXQScalar(extraDic[@"invitor"]);
                NSArray *invitees = nil;
                if (extraDic[@"invitees"]) {
                    invitees = QXQArray(extraDic[@"invitees"]);
                    ((FootChatAddGroupeMemberNotificationContent *)content).invitees = invitees;
                }
                BOOL includesCurrentUser = [invitees isKindOfClass:[NSArray class]] && [invitees containsObject:myuserId];
                if (![invitees isKindOfClass:[NSArray class]] || invitees.count == 0) {
                    shouldSave = NO;
                }
                if (includesCurrentUser && groupId.length > 0) {
                    [self refreshGroupInfoViaGroupService:groupId];
                }
                //只有群主和管理员能看到
                if (shouldSave && ![self isGroupOwnerOrManager:ret.conversation]) {
                    FootChatConversationInfo *conversationInfo = [[FootChatConversationStore sharedManager] getConversationInfo:ret.conversation];
                    BOOL shouldCreateConversation = (includesCurrentUser && conversationInfo == nil);
                    shouldSave = shouldCreateConversation;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupMemberUpdated object:QXQScalar(extraDic[@"gid"])];
                });
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_KICKOF_GROUP_MEMBER) {
                //踢出群成员的通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatKickoffGroupMemberVisibleNotificationContent alloc] init];
                if (extraDic[@"groupId"]) {
                    ((FootChatKickoffGroupMemberVisibleNotificationContent *)content).groupId = QXQScalar(extraDic[@"groupId"]);
                }
                if (extraDic[@"operateUser"]) {
                    ((FootChatKickoffGroupMemberVisibleNotificationContent *)content).operateUser = QXQScalar(extraDic[@"operateUser"]);
                }
                // 2026-11-11 kickedMembers 不是数组时调用 containsObject: 会崩。
                if ([extraDic[@"kickedMembers"] isKindOfClass:[NSArray class]]) {
                    NSArray *kickedMembers = QXQArray(extraDic[@"kickedMembers"]);
                    ((FootChatKickoffGroupMemberVisibleNotificationContent *)content).kickedMembers = kickedMembers;
                    //被踢的成员里包括自己
                    if ([kickedMembers containsObject:myuserId]) {
                        [[FootChatGroupStore sharedManager] deleteGroupFromDB:ret.conversation.target];
                        [[FootChatConversationStore sharedManager] removeConversation:ret.conversation clearMessage:YES];
                        shouldSave = NO;
                    }
                }
                //只有群主和管理员能看到
                if (![self isGroupOwnerOrManager:ret.conversation]) {
                    shouldSave = NO;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupMemberUpdated object:QXQScalar(extraDic[@"groupId"])];
                });
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_QUIT_GROUP) {
                //退群的通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatQuitGroupVisibleNotificationContent alloc] init];
                if (extraDic[@"groupId"]) {
                    ((FootChatQuitGroupVisibleNotificationContent *)content).groupId = QXQScalar(extraDic[@"groupId"]);
                }
                if (extraDic[@"quitMember"]) {
                    ((FootChatQuitGroupVisibleNotificationContent *)content).quitMember = QXQScalar(extraDic[@"quitMember"]);
                }
                if (![self isGroupOwnerOrManager:ret.conversation]) {
                    shouldSave = NO;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupMemberUpdated object:QXQScalar(extraDic[@"groupId"])];
                });
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_DISMISS_GROUP) {
                //解散群的通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatDismissGroupNotificationContent alloc] init];
                ((FootChatDismissGroupNotificationContent *)content).groupId = QXQScalar(extraDic[@"gid"]);
                ((FootChatDismissGroupNotificationContent *)content).operateUser = QXQScalar(extraDic[@"ownerUid"]);
            }

            else if (contentType == MESSAGE_CONTENT_TYPE_TRANSFER_GROUP_OWNER) {
                //转让群主的通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatTransferGroupOwnerNotificationContent alloc] init];
                if (extraDic[@"groupId"]) {
                    ((FootChatTransferGroupOwnerNotificationContent *)content).groupId = QXQScalar(extraDic[@"groupId"]);
                }
                if (extraDic[@"operateUser"]) {
                    ((FootChatTransferGroupOwnerNotificationContent *)content).operateUser = QXQScalar(extraDic[@"operateUser"]);
                }
                if (extraDic[@"owner"]) {
                    ((FootChatTransferGroupOwnerNotificationContent *)content).owner = QXQScalar(extraDic[@"owner"]);
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupMemberUpdated object:QXQScalar(extraDic[@"groupId"])];
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupInfoUpdatedByWs object:QXQScalar(extraDic[@"groupId"])];
                });
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_CHANGE_GROUP_NAME) {
                //修改群名称的通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatChangeGroupNameNotificationContent alloc] init];
                if (extraDic[@"groupId"]) {
                    ((FootChatChangeGroupNameNotificationContent *)content).groupId = QXQScalar(extraDic[@"groupId"]);
                }
                if (extraDic[@"operateUser"]) {
                    ((FootChatChangeGroupNameNotificationContent *)content).operateUser = QXQScalar(extraDic[@"operateUser"]);
                }
                if (extraDic[@"name"]) {
                    ((FootChatChangeGroupNameNotificationContent *)content).name = QXQScalar(extraDic[@"name"]);
                }
                //只有群主和管理员能看到
                if (![self isGroupOwnerOrManager:ret.conversation]) {
                    shouldSave = NO;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupInfoUpdatedByWs object:QXQScalar(extraDic[@"groupId"])];
                });
            }

            else if (contentType == MESSAGE_CONTENT_TYPE_MODIFY_GROUP_ALIAS) {
                //修改群昵称的通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatModifyGroupAliasNotificationContent alloc] init];
                if (extraDic[@"groupId"]) {
                    ((FootChatModifyGroupAliasNotificationContent *)content).groupId = QXQScalar(extraDic[@"groupId"]);
                }
                if (extraDic[@"operateUser"]) {
                    ((FootChatModifyGroupAliasNotificationContent *)content).operateUser = QXQScalar(extraDic[@"operateUser"]);
                }
                if (extraDic[@"alias"]) {
                    ((FootChatModifyGroupAliasNotificationContent *)content).alias = QXQScalar(extraDic[@"alias"]);
                }
                if (extraDic[@"memberId"]) {
                    ((FootChatModifyGroupAliasNotificationContent *)content).memberId = QXQScalar(extraDic[@"memberId"]);
                }
                
                if (![self isGroupOwnerOrManager:ret.conversation]) {
                    shouldSave = NO;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupMemberUpdated object:QXQScalar(extraDic[@"groupId"])];
                });
            }

            else if (contentType == MESSAGE_CONTENT_TYPE_CHANGE_GROUP_PORTRAIT) {
                //修改群头像的通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatChangeGroupPortraitNotificationContent alloc] init];
                if (extraDic[@"groupId"]) {
                    ((FootChatChangeGroupPortraitNotificationContent *)content).groupId = QXQScalar(extraDic[@"groupId"]);
                }
                if (extraDic[@"operateUser"]) {
                    ((FootChatChangeGroupPortraitNotificationContent *)content).operateUser = QXQScalar(extraDic[@"operateUser"]);
                }
                // 群主/管理员主动改了群头像：下次拉群信息时立即采用新头像（其他情况群头像保留，见 FootChatGroupStore）
                if ([extraDic[@"groupId"] isKindOfClass:NSString.class]) {
                    [[FootChatGroupStore sharedManager] allowGroupPortraitUpdate:QXQScalar(extraDic[@"groupId"])];
                }
                //只有群主和管理员能看到
                if (![self isGroupOwnerOrManager:ret.conversation]) {
                    shouldSave = NO;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupInfoUpdatedByWs object:QXQScalar(extraDic[@"groupId"])];
                });
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_CHANGE_MUTE) {
                //修改群全局禁言的通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatGroupMuteNotificationContent alloc] init];
                if (extraDic[@"creator"]) {
                    ((FootChatGroupMuteNotificationContent *)content).creator = QXQScalar(extraDic[@"creator"]);
                }
                if (extraDic[@"groupId"]) {
                    ((FootChatGroupMuteNotificationContent *)content).groupId = QXQScalar(extraDic[@"groupId"]);
                }
                if (extraDic[@"type"]) {
                    ((FootChatGroupMuteNotificationContent *)content).type = [NSString stringWithFormat:@"%@",QXQScalar(extraDic[@"type"])];
                }
                if (![self isGroupOwnerOrManager:ret.conversation]) {
                    shouldSave = NO;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupInfoUpdatedByWs object:QXQScalar(extraDic[@"groupId"])];
                });
            }

            else if (contentType == MESSAGE_CONTENT_TYPE_CHANGE_JOINTYPE) {
                //修改群加入权限的通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatGroupJoinTypeNotificationContent alloc] init];
                if (extraDic[@"type"]) {
                    ((FootChatGroupJoinTypeNotificationContent *)content).type = [NSString stringWithFormat:@"%@",QXQScalar(extraDic[@"type"])];
                }
                if (extraDic[@"groupId"]) {
                    ((FootChatGroupJoinTypeNotificationContent *)content).groupId = QXQScalar(extraDic[@"groupId"]);
                }
                if (extraDic[@"operatorId"]) {
                    ((FootChatGroupJoinTypeNotificationContent *)content).operatorId = QXQScalar(extraDic[@"operatorId"]);
                }
                if (![self isGroupOwnerOrManager:ret.conversation]) {
                    shouldSave = NO;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupInfoUpdatedByWs object:QXQScalar(extraDic[@"groupId"])];
                });
                
            }

            else if (contentType == MESSAGE_CONTENT_TYPE_CHANGE_PRIVATECHAT) {
                //修改群群成员私聊的通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatGroupPrivateChatNotificationContent alloc] init];
                if (extraDic[@"type"]) {
                    ((FootChatGroupPrivateChatNotificationContent *)content).type = [NSString stringWithFormat:@"%@",QXQScalar(extraDic[@"type"])];
                }
                if (extraDic[@"groupId"]) {
                    ((FootChatGroupPrivateChatNotificationContent *)content).groupId = QXQScalar(extraDic[@"groupId"]);
                }
                if (extraDic[@"operatorId"]) {
                    ((FootChatGroupPrivateChatNotificationContent *)content).operatorId = QXQScalar(extraDic[@"operatorId"]);
                }
                shouldSave = NO;
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupInfoUpdatedByWs object:QXQScalar(extraDic[@"groupId"])];
                });
            }

            else if (contentType == MESSAGE_CONTENT_TYPE_CHANGE_SEARCHABLE) {
                // 修改群是否可搜索的通知消息，不展示也不入库，避免影响消息时间分组
                shouldSave = NO;
                continue;
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_SET_MANAGER) {
                //修改群管理的通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatGroupSetManagerNotificationContent alloc] init];
                
                if (extraDic[@"groupId"]) {
                    ((FootChatGroupSetManagerNotificationContent *)content).groupId = QXQScalar(extraDic[@"groupId"]);
                }
                // 操作人、被设置的成员：服务端字段名与其他群通知不完全一致，兼容几种常见写法；
                // 原来只认 operatorId / memberIds，取不到时界面显示"用户<(null)>"。
                id operatorValue = extraDic[@"operatorId"] ?: extraDic[@"operator"] ?: extraDic[@"creator"] ?: extraDic[@"operateUser"];
                if ([operatorValue isKindOfClass:NSString.class] && [operatorValue length] > 0) {
                    ((FootChatGroupSetManagerNotificationContent *)content).operatorId = operatorValue;
                } else if ([operatorValue respondsToSelector:@selector(stringValue)]) {
                    ((FootChatGroupSetManagerNotificationContent *)content).operatorId = [operatorValue stringValue];
                }
                if (extraDic[@"type"]) {
                    ((FootChatGroupSetManagerNotificationContent *)content).type = [NSString stringWithFormat:@"%@",QXQScalar(extraDic[@"type"])];
                }
                id membersValue = extraDic[@"memberIds"] ?: extraDic[@"targetIds"] ?: extraDic[@"members"] ?: extraDic[@"userIds"];
                if ([membersValue isKindOfClass:NSString.class] && [membersValue length] > 0) {
                    membersValue = [membersValue componentsSeparatedByString:@","];
                }
                if ([membersValue isKindOfClass:NSArray.class]) {
                    ((FootChatGroupSetManagerNotificationContent *)content).memberIds = membersValue;
                }
                // 设置/取消管理员只给群主看（管理员和普通成员都不显示）；其他针对群员的通知仍是群主和管理员可见。
                FootChatGroupInfo *setManagerGroup = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:ret.conversation.target];
                if (![setManagerGroup.owner isEqualToString:[[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"]]) {
                    shouldSave = NO;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupMemberUpdated object:QXQScalar(extraDic[@"groupId"])];
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupInfoUpdatedByWs object:QXQScalar(extraDic[@"groupId"])];
                });
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_MUTE_MEMBER) {
                //禁言/取消禁言群成员的通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatGroupMemberMuteNotificationContent alloc] init];
                if (extraDic[@"groupId"]) {
                    ((FootChatGroupMemberMuteNotificationContent *)content).groupId = QXQScalar(extraDic[@"groupId"]);
                }
                if (extraDic[@"creator"]) {
                    ((FootChatGroupMemberMuteNotificationContent *)content).creator = QXQScalar(extraDic[@"creator"]);
                }
                if (extraDic[@"type"]) {
                    ((FootChatGroupMemberMuteNotificationContent *)content).type = [NSString stringWithFormat:@"%@",QXQScalar(extraDic[@"type"])];
                }
                if (extraDic[@"targetIds"]) {
                    ((FootChatGroupMemberMuteNotificationContent *)content).targetIds = QXQIdList(extraDic[@"targetIds"]);
                }
                if (![self isGroupOwnerOrManager:ret.conversation]) {
                    shouldSave = NO;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupMuteMemberWs object:QXQIdList(extraDic[@"targetIds"])];
                });
            }
                    
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_ALLOW_MEMBER) {
                //允许/取消允许群成员发言的通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatGroupMemberAllowNotificationContent alloc] init];
                if (extraDic[@"groupId"]) {
                    ((FootChatGroupMemberAllowNotificationContent *)content).groupId = QXQScalar(extraDic[@"groupId"]);
                }
                if (extraDic[@"creator"]) {
                    ((FootChatGroupMemberAllowNotificationContent *)content).creator = QXQScalar(extraDic[@"creator"]);
                }
                if (extraDic[@"type"]) {
                    ((FootChatGroupMemberAllowNotificationContent *)content).type = [NSString stringWithFormat:@"%@",QXQScalar(extraDic[@"type"])];
                }
                if (extraDic[@"targetIds"]) {
                    ((FootChatGroupMemberAllowNotificationContent *)content).targetIds = QXQIdList(extraDic[@"targetIds"]);
                }
                if (![self isGroupOwnerOrManager:ret.conversation]) {
                    shouldSave = NO;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupInfoUpdatedByWs object:QXQScalar(extraDic[@"groupId"])];
                });
            }

            else if (contentType == MESSAGE_CONTENT_TYPE_KICKOF_GROUP_MEMBER_VISIBLE_NOTIFICATION) {
                //踢出群成员的可见通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatKickoffGroupMemberVisibleNotificationContent alloc] init];
                if (extraDic[@"groupId"]) {
                    ((FootChatKickoffGroupMemberVisibleNotificationContent *)content).groupId = QXQScalar(extraDic[@"groupId"]);
                }
                if (extraDic[@"operateUser"]) {
                    ((FootChatKickoffGroupMemberVisibleNotificationContent *)content).operateUser = QXQScalar(extraDic[@"operateUser"]);
                }
                if (extraDic[@"kickedMembers"]) {
                    ((FootChatKickoffGroupMemberVisibleNotificationContent *)content).kickedMembers = QXQIdList(extraDic[@"kickedMembers"]);
                }
                
                //只有群主和管理员能看到
                if (![self isGroupOwnerOrManager:ret.conversation]) {
                    shouldSave = NO;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupMemberUpdated object:QXQScalar(extraDic[@"groupId"])];
                });
            }

            else if (contentType == MESSAGE_CONTENT_TYPE_QUIT_GROUP_VISIBLE_NOTIFICATION) {
                //退群的可见通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatQuitGroupVisibleNotificationContent alloc] init];
                if (extraDic[@"groupId"]) {
                    ((FootChatQuitGroupVisibleNotificationContent *)content).groupId = QXQScalar(extraDic[@"groupId"]);
                }
                if (extraDic[@"quitMember"]) {
                    ((FootChatQuitGroupVisibleNotificationContent *)content).quitMember = QXQScalar(extraDic[@"quitMember"]);
                }
                //只有群主和管理员能看到
                if (![self isGroupOwnerOrManager:ret.conversation]) {
                    shouldSave = NO;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupMemberUpdated object:QXQScalar(extraDic[@"groupId"])];
                });
            }

            else if (contentType == MESSAGE_CONTENT_TYPE_MODIFY_GROUP_EXTRA) {
                //修改群组Extra通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatModifyGroupExtraNotificationContent alloc] init];
                if (extraDic[@"groupId"]) {
                    ((FootChatModifyGroupExtraNotificationContent *)content).groupId = QXQScalar(extraDic[@"groupId"]);
                }
                if (extraDic[@"operateUser"]) {
                    ((FootChatModifyGroupExtraNotificationContent *)content).operateUser = QXQScalar(extraDic[@"operateUser"]);
                }
                if (extraDic[@"groupExtra"]) {
                    ((FootChatModifyGroupExtraNotificationContent *)content).groupExtra = extraDic[@"groupExtra"]; // 可能是对象，存库/显示都能处理，保持原样
                }
                shouldSave = NO;
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupInfoUpdatedByWs object:QXQScalar(extraDic[@"groupId"])];
                });
            }

            else if (contentType == MESSAGE_CONTENT_TYPE_MODIFY_GROUP_MEMBER_EXTRA) {
                //修改群组成员Extra通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatModifyGroupMemberExtraNotificationContent alloc] init];
                if (extraDic[@"groupId"]) {
                    ((FootChatModifyGroupMemberExtraNotificationContent *)content).groupId = QXQScalar(extraDic[@"groupId"]);
                }
                if (extraDic[@"operateUser"]) {
                    ((FootChatModifyGroupMemberExtraNotificationContent *)content).operateUser = QXQScalar(extraDic[@"operateUser"]);
                }
                if (extraDic[@"groupMemberExtra"]) {
                    ((FootChatModifyGroupMemberExtraNotificationContent *)content).groupMemberExtra = extraDic[@"groupMemberExtra"]; // 可能是对象，存库/显示都能处理，保持原样
                }
                if (extraDic[@"memberId"]) {
                    ((FootChatModifyGroupMemberExtraNotificationContent *)content).memberId = QXQScalar(extraDic[@"memberId"]);
                }
                shouldSave = NO;
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupMemberUpdated object:QXQScalar(extraDic[@"groupId"])];
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupInfoUpdatedByWs object:QXQScalar(extraDic[@"groupId"])];
                });
                
            }

            else if (contentType == MESSAGE_CONTENT_TYPE_MODIFY_GROUP_SETTINGS) {
                //修改群组设置通知消息
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatGroupSettingsNotificationContent alloc] init];
                if (extraDic[@"groupId"]) {
                    ((FootChatGroupSettingsNotificationContent *)content).groupId = QXQScalar(extraDic[@"groupId"]);
                }
                if (extraDic[@"operatorId"]) {
                    ((FootChatGroupSettingsNotificationContent *)content).operatorId = QXQScalar(extraDic[@"operatorId"]);
                }
                if (extraDic[@"type"]) {
                    ((FootChatGroupSettingsNotificationContent *)content).type = [QXQNumber(extraDic[@"type"]) intValue];
                }
                if (extraDic[@"value"]) {
                    ((FootChatGroupSettingsNotificationContent *)content).value = [QXQNumber(extraDic[@"value"]) intValue];
                }
                
                shouldSave = NO;
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupInfoUpdatedByWs object:QXQScalar(extraDic[@"groupId"])];
                });
            }
                    
            else if (contentType == GROUP_ANNOUNCEMENT_MESSAGE) {
                //群公告
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatAnnouncementMessageContent alloc] init];
                ((FootChatAnnouncementMessageContent *)content).text = QXQScalar(cleanDict[@"message"]);
                if (cleanDict[@"mentionedType"]) {
                    ((FootChatAnnouncementMessageContent *)content).mentionedType = [QXQNumber(cleanDict[@"mentionedType"]) intValue];
                }
                
                //新的群公告
                dispatch_async(dispatch_get_main_queue(), ^{
                    // 带上群 ID：原来传 nil，任何一个群发新公告都会让当前打开的群重新请求公告。
                    [[NSNotificationCenter defaultCenter] postNotificationName:@"New_Group_Announcement_Top" object:ret.conversation.target];
                });
            }
                    
            else if (contentType == GROUP_ANNOUNCEMENT_DELETE_MESSAGE) {
                //删除群公告
                shouldSave = NO;
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:@"Cancel_Group_Announcement_Top" object:nil];
                });
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_GROUP_MESSAGE_TOP) {
                //置顶
                shouldSave = NO;
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:@"Cancel_Group_Announcement_Top" object:nil];
                });
            }
                    
            else if (contentType == MESSAGE_CONTENT_TYPE_GROUP_MESSAGE_DELETE_TOP) {
                //取消置顶
                shouldSave = NO;
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:@"Cancel_Group_Announcement_Top" object:nil];
                });
            } else if (contentType == MESSAGE_LOAD_TIP) {
                flushHistoryProgress();
                // Replayed start markers for the same active range must not reset the visible progress.
                long long markerLastId = [QXQNumber(extraDic[@"lastId"]) longLongValue];
                BOOL repeatedStart;
                @synchronized (self) {
                    repeatedStart = markerLastId > 0 && markerLastId == self.loadLastId &&
                        [self.historyProgressState isEqualToString:@"running"];
                }
                if (!repeatedStart) [self beginHistoryProgressWithCount:QXQScalar(extraDic[@"count"])];
                //是load后，ws来的消息,通知会话页面显示接收中
                shouldSave = NO;
                reachedLastRemoteMessage = NO; // 同一批内出现新历史段时，不沿用上一段的 lastId 命中。
                @synchronized (self) {
                    self.remoteHistoryProcessing = YES;
                    self.historyCompletionNotified = NO;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:@"LoadWsStart" object:nil];
                });
                if (extraDic[@"lastId"]) {
                    //最后一条消息id
                    self.loadLastId = [QXQNumber(extraDic[@"lastId"]) longLongValue];
                    QXQWSLog(@"+++++++++++++++++++++++获取到最后一条消息标识begin %lld",self.loadLastId);
                }
            } else if (contentType == MESSAGE_LOAD_END_TIP) {
                shouldSave = NO;
                flushHistoryProgress();
                // 2026-12-08 全会话最近消息任务（scope=ALL_HISTORY_RECENT）：只包围最近批次，不能推进离线游标。
                // taskId 不是本次任务的旧标记忽略（没有进行中的任务时照原逻辑结束，兼容旧接口的标记）。
                if ([extraDic[@"scope"] isEqual:@"ALL_HISTORY_RECENT"]) {
                    NSString *markerTask = QXQIdString(extraDic[@"taskId"]);
                    BOOL matches;
                    @synchronized (self) {
                        matches = self.recentHistoryActive &&
                            (self.recentHistoryTaskId.length == 0 || [self.recentHistoryTaskId isEqualToString:markerTask ?: @""]);
                    }
                    if (!matches) {
                        QXQWSLog(@"[RecentHistory] 忽略不属于本次任务的结束标记");
                        continue;
                    }
                    QXQWSLog(@"[RecentHistory] 收到结束标记 status=%@", QXQScalar(extraDic[@"status"]));
                    [self cancelRemoteMessageSync];
                    [self finishProcessingRemoteHistory];
                    [self qxq_finishRecentHistoryTask:@"end_marker"];
                    continue;
                }
                // 当前处理队列是串行的，到这里说明此前补拉消息均已完成解析和落库。
                [self completeRemoteMessageSync];
                QXQWSLog(@"+++++++++++++++++++++++获取到最后一条消息标识end3 %lld",self.loadLastId);
                [self finishProcessingRemoteHistory];
            } else if (contentType == MESSAGE_Unkwon) {
                continue;
            } else if (contentType == MESSAGE_FRIENDINFO_CHANGE) {
                [[NSNotificationCenter defaultCenter] postNotificationName:kFriendListUpdated object:nil];
                continue;
            } else if (contentType == MESSAGE_READED) {
                shouldSave = NO;
                // 2026-12-08 SEQ：已读同步帧可带服务端未读快照（extra.unreadCount）。缺失或 unreadAvailable=false 时保留本地值。
                NSString *readChannel = QXQIdString(extraDic[@"channelId"]);
                NSNumber *readUnread = QXQServerSeq(extraDic[@"unreadCount"]);
                id readAvailable = extraDic[@"unreadAvailable"];
                BOOL unavailable = [readAvailable respondsToSelector:@selector(boolValue)] && ![readAvailable boolValue];
                if (!historyFetch && readChannel.length && readUnread && readUnread.longLongValue >= 0 && !unavailable) {
                    FootChatConversation *readConv = [[FootChatConversation alloc] init];
                    readConv.type = [QXQNumber(extraDic[@"category"]) intValue] == 1 ? Group_Type : Single_Type;
                    readConv.target = readChannel;
                    readConv.line = 0;
                    flushPendingWrites();
                    if ([[FootChatConversationStore sharedManager] applyServerUnread:readUnread.integerValue lastSendTime:0 forConversation:readConv]) {
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [[NSNotificationCenter defaultCenter] postNotificationName:@"kUnreadCountRefresh" object:nil];
                        });
                    }
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:@"RemoteMessageReadStatusChanged" object:nil];
                });
            } else if (contentType == MESSAGE_FRIEND_TAG_CHANGE) {
                
                continue;
            } else if (contentType == MESSAGE_FRIEND_CONVERSATION_SETTING_CHANGE) {
                NSString *friendUserId = [extraDic[@"friendUserId"] isKindOfClass:NSString.class] ? extraDic[@"friendUserId"] : nil;
                NSDictionary *friendExtra = [extraDic[@"friendExtra"] isKindOfClass:NSDictionary.class] ? extraDic[@"friendExtra"] : nil;
                if (friendUserId.length > 0 && friendExtra) {
                    [[FootChatConversationStore sharedManager] applyConversationSettingForType:Single_Type
                                                                                        target:friendUserId
                                                                                       setting:friendExtra
                                                                                     fullState:YES];
                }
                continue;
            } else if (contentType == MESSAGE_GROUP_CONVERSATION_SETTING_CHANGE) {
                NSString *groupId = [extraDic[@"gid"] isKindOfClass:NSString.class] ? extraDic[@"gid"] : nil;
                NSString *settingUserId = [extraDic[@"uid"] isKindOfClass:NSString.class] ? extraDic[@"uid"] : nil;
                NSDictionary *groupExtra = [extraDic[@"extra"] isKindOfClass:NSDictionary.class] ? extraDic[@"extra"] : nil;
                if (groupId.length > 0 && groupExtra &&
                    (settingUserId.length == 0 || [settingUserId isEqualToString:myuserId])) {
                    [[FootChatConversationStore sharedManager] applyConversationSettingForType:Group_Type
                                                                                        target:groupId
                                                                                       setting:groupExtra
                                                                                     fullState:YES];
                }
                continue;
            }
            
            else {
                payload = [[FootChatMessagePayload alloc] init];
                content = [[FootChatUnknownMessageContent alloc] init];
            }
            
            // 2026-12-03 归属校验不通过：既不删原消息，也不存"xx 撤回了一条消息"提示。
            if ((contentType == MESSAGE_CONTENT_TYPE_RECALL || contentType == MESSAGE_CONTENT_TYPE_DELETE) &&
                !QXQCanOperateRefMessage(QXQIdString(cleanDict[@"from"]), operatedMessageUid, ret.conversation)) {
                NSLog(@"[WS] 拒绝撤回/删除：ref 不属于操作者 type=%d ref=%lld", contentType, operatedMessageUid);
                continue;
            }

            payload.contentType = contentType;
            if (cleanDict[@"message"]) {
                payload.searchableContent = QXQScalar(cleanDict[@"message"]);
            }
            if (cleanDict[@"content"] && !(contentType == MESSAGE_CONTENT_TYPE_COMPOSITE_MESSAGE &&
                  ([[cleanDict[@"content"] description] length] == 0 || QXQCompositeInlineData(@{@"content": cleanDict[@"content"]}, nil, NULL)))) {
                // 2026-11-11 存库时会调用 content.length，字典/数组会崩；类型不对时不覆盖前面已设置的 content（名片 targetId、合并转发标题）。
                id incomingContent = QXQScalar(cleanDict[@"content"]);
                if (incomingContent) payload.content = incomingContent;
            }
            if (contentType == MESSAGE_CONTENT_TYPE_RECALL) {
                payload.content = QXQScalar(cleanDict[@"from"]);
                
                //此时的ref是撤回的message的messageuid，需要收到消息的时候，自行删除数据库
                // 2026-12-03 留墓碑：原消息还没到或之后被补拉，都不会再显示出来。
                [[FootChatMessageStore sharedManager] deleteMessageByUid:operatedMessageUid tombstone:FootChatTombstoneRecall];
                removePendingNotifyMessageByUid(toNotify, operatedMessageUid);
                
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kDeleteMessages object:@(operatedMessageUid)];
                });
            } else if (contentType == MESSAGE_CONTENT_TYPE_DISMISS_GROUP) {
                // 2026-12-08 群解散：
                // 普通成员：删除群、会话和全部聊天记录，之后也不再写入（t_group_dismissed），不能再查看。
                // 群主：保留会话和聊天记录可以查看，写入「你 解散了群聊」提示，但不能再发消息。
                // 原来所有人（包括群主自己的其他设备）都删除会话。
                NSString *ownerUid = [extraDic[@"ownerUid"] description];
                QXQWSLog(@"[GroupDismiss] ws gid=%@ hasOwnerUid=%d", ret.conversation.target, (int)(ownerUid.length > 0));
                BOOL isOwner = [self applyGroupDismissed:ret.conversation.target ownerUid:ownerUid];
                if (!isOwner) shouldSave = NO;
            }
            payload.extra = [cleanDict[@"extra"] isKindOfClass:[NSString class]] ? cleanDict[@"extra"] : nil; // 2026-11-11 存库时会调用 extra.length，不是字符串会崩
            payload.pushContent = QXQScalar(cleanDict[@"pushContent"]);
            
            // 调用 decode 方法让子类解析自己的字段
            if ([content respondsToSelector:@selector(decode:)]) {
                [content decode:payload];
            }
            // 合并转发：本机已有同一条消息且已带完整聊天记录（自己发出的那份是本地写入的完整内容），
            // 推送回来的只有标题和文件地址。原来直接写库会按 messageUid 覆盖掉本机内容，预览变成只有标题。
            // 这里保留本机内容，只补上文件地址。（main 4 里 type 11 推送直接跳过，所以不会覆盖。）
            if (contentType == MESSAGE_CONTENT_TYPE_COMPOSITE_MESSAGE && ret.messageUid > 0) {
                FootChatMessage *existing = [[FootChatMessageStore sharedManager] getDBMessageByUid:ret.messageUid];
                if ([existing.content isKindOfClass:FootChatCompositeMessageContent.class]) {
                    FootChatCompositeMessageContent *old = (FootChatCompositeMessageContent *)existing.content;
                    FootChatCompositeMessageContent *incoming = (FootChatCompositeMessageContent *)content;
                    if (old.messages.count > 0 && incoming.messages.count == 0) {
                        if (old.remoteUrl.length == 0 && incoming.remoteUrl.length) old.remoteUrl = incoming.remoteUrl;
                        if (old.title.length == 0 && incoming.title.length) old.title = incoming.title;
                        content = old;
                    }
                }
            }
            ret.content = content;

            //删除消息不处理,typing消息不处理
            if (contentType == MESSAGE_CONTENT_TYPE_TYPING) {
                continue;
            }
            if (contentType == MESSAGE_CONTENT_TYPE_DELETE) {
                [[FootChatMessageStore sharedManager] deleteMessageByUid:operatedMessageUid tombstone:FootChatTombstoneServerDelete];
                removePendingNotifyMessageByUid(toNotify, operatedMessageUid);
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:kDeleteMessages object:@(operatedMessageUid)];
                });
                continue;
            }
            
            // 群主撤回 -> 直接删除，不生成提示
            if (contentType == MESSAGE_CONTENT_TYPE_RECALL) {
                if (ret.conversation.type == Group_Type) {
                    FootChatGroupInfo *groupInfo = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:ret.conversation.target];
                    NSString *operatorId = payload.content;
                    if (groupInfo && [groupInfo.owner isEqualToString:operatorId]) {
                        continue;
                    }
                }
            }
            
            if (!ret) continue;
            if (!shouldSave) continue;

            // 2026-12-08 SEQ：实时 WS 消息带顶层 seq + unreadCount（接收方未读）。补拉/翻页历史不带，不参与。
            if (!historyFetch && ret.messageUid > 0 && ret.conversation.target.length) {
                BOOL inHistory;
                @synchronized (self) { inHistory = self.remoteHistoryProcessing; }
                NSNumber *msgUnread = QXQServerSeq(cleanDict[@"unreadCount"]);
                NSString *convKey = [NSString stringWithFormat:@"%d_%@", (int)ret.conversation.type, ret.conversation.target];
                if (ret.seq && msgUnread && msgUnread.longLongValue >= 0) {
                    NSDictionary *prev = unreadByConv[convKey];
                    if (!prev || [prev[@"seq"] longLongValue] < ret.seq.longLongValue) {
                        unreadByConv[convKey] = @{@"seq": ret.seq, @"unread": msgUnread, @"conv": ret.conversation};
                    }
                } else if (!inHistory && contentType >= 0 && contentType < 1000 && contentType != MESSAGE_CONTENT_TYPE_RECALL &&
                           contentType != MESSAGE_CONTENT_TYPE_DELETE) {
                    // 可见的普通消息缺字段（契约被破坏）：回落本地计算，避免红点停在旧值。系统/控制类消息本来就不带，跳过。
                    degradedConv[convKey] = ret.conversation;
                }
            }

            [pendingWrites addObject:ret];
            if (pendingWrites.count >= 50 || !FootChatCanBatchStoreMessage(contentType)) flushPendingWrites();
            }
        }
        flushPendingWrites();
        reportNameRefUids();
        // Count processed entries (including replayed messages) only after this slice's writes have finished.
        flushHistoryProgress();
        if (historyFetch) return;

        // 2026-12-08 SEQ：落库后套用服务端未读（新会话行已由落库建好）；同批有带字段的消息时以其为准。
        BOOL unreadChanged = NO;
        for (NSDictionary *item in unreadByConv.allValues) {
            if ([[FootChatConversationStore sharedManager] applyServerUnread:[item[@"unread"] integerValue]
                                                                         seq:[item[@"seq"] longLongValue]
                                                             forConversation:item[@"conv"]]) unreadChanged = YES;
        }
        for (NSString *convKey in degradedConv) {
            if (unreadByConv[convKey]) continue;
            if ([[FootChatConversationStore sharedManager] resetServerUnreadForConversation:degradedConv[convKey]]) unreadChanged = YES;
        }
        if (unreadChanged) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [[NSNotificationCenter defaultCenter] postNotificationName:@"kUnreadCountRefresh" object:nil];
            });
        }

        if (reachedLastRemoteMessage) [self finishProcessingRemoteHistory];

        if (historyInserted.count > 0) {
            NSArray<FootChatMessage *> *inserted = [historyInserted copy];
            dispatch_async(dispatch_get_main_queue(), ^{
                [[NSNotificationCenter defaultCenter] postNotificationName:@"kQXQHistoryMessagesInserted" object:inserted];
            });
        }

        // 同一会话的已读防抖任务每分片只调度一次，消息通知接口保持兼容。
        if (readTimeTargets.count > 0 || toNotify.count > 0) {
            NSArray<FootChatMessage *> *receivedMessages = [toNotify copy];
            dispatch_async(dispatch_get_main_queue(), ^{
                for (NSString *target in readTimeTargets) [self debounceUpdateReadTime:target];
                if (receivedMessages.count == 0) return;
                [[NSNotificationCenter defaultCenter] postNotificationName:kReceiveMessages object:receivedMessages userInfo:@{@"hasMore":@(NO)}];
                if ([self.receiveMessageDelegate respondsToSelector:@selector(onReceiveMessage:hasMore:)]) {
                    [self.receiveMessageDelegate onReceiveMessage:receivedMessages hasMore:NO];
                }
            });
        }

        // 仍有积压消息则继续调度下一批，避免单次长时间占用 CPU
        NSUInteger pendingCount;
        @synchronized (self.pendingMessages) { pendingCount = self.pendingMessages.count - self.pendingMessageHead; }
        BOOL hasMorePending = pendingCount > 0;
        @synchronized (self) { self.batchScheduled = NO; }
        QXQWSLog(@"[WS batch] count=%lu elapsedMs=%.1f more=%d pending=%lu", (unsigned long)batch.count,
              (CFAbsoluteTimeGetCurrent() - batchStart) * 1000, hasMorePending, (unsigned long)pendingCount);
        if (hasMorePending) {
            [self triggerBatchProcessingIfNeeded];
        }
    }
}


/*
「节流 + 防抖」混合机制（Throttle + Debounce）

消息频繁时，每隔一段时间（比如 10 秒）至少触发一次；

消息停止后，再延迟一点（3 秒）触发一次；

确保既不会太频繁上报，又不会因为消息太多而“永远不发”。
*/
- (void)debounceUpdateReadTime:(NSString *)groupId {
    if (groupId.length == 0) return;
    
    static NSMutableDictionary<NSString *, NSTimer *> *debounceTimers;
    static NSMutableDictionary<NSString *, NSDate *> *lastFireTimes;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        debounceTimers = [NSMutableDictionary dictionary];
        lastFireTimes = [NSMutableDictionary dictionary];
    });
    
    // 获取上次触发时间
    NSDate *lastFireTime = lastFireTimes[groupId];
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    NSTimeInterval last = [lastFireTime timeIntervalSince1970];
    
    // 2026-11-16 原来 5 秒内才走防抖，稀疏消息（间隔 5~10 秒）每条立即触发一次通知，/updateMessageReadTime 次数居高不下。
    // 改为 10 秒：10 秒内都走防抖合并，和聊天页的 5 秒窗口叠加，稀疏到达也能至少 2 条合并成一次。
    if (!lastFireTime || now - last > 10.0) {
        [self triggerUpdateReadTimeImmediately:groupId];
        lastFireTimes[groupId] = [NSDate date];
        return;
    }
    
    // 防抖逻辑（消息停下来后再触发）
    NSTimer *oldTimer = debounceTimers[groupId];
    if (oldTimer) {
        [oldTimer invalidate];
        [debounceTimers removeObjectForKey:groupId];
    }
    
    NSTimer *newTimer = [NSTimer scheduledTimerWithTimeInterval:3.0
                                                         target:self
                                                       selector:@selector(triggerUpdateReadTimeNotification:)
                                                       userInfo:@{@"groupId": groupId}
                                                        repeats:NO];
    debounceTimers[groupId] = newTimer;
}

- (void)triggerUpdateReadTimeImmediately:(NSString *)groupId {
    if (groupId.length == 0) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:@"kGroupShouldUpdateReadTime"
                                                            object:nil
                                                          userInfo:@{@"groupId": groupId}];
    });
}

- (void)triggerUpdateReadTimeNotification:(NSTimer *)timer {
    NSString *groupId = timer.userInfo[@"groupId"];
    if (groupId.length == 0) return;
    
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:@"kGroupShouldUpdateReadTime"
                                                            object:nil
                                                          userInfo:@{@"groupId": groupId}];
    });
}

#pragma mark - 2026-12-08 SEQ 阶段：全会话最近消息、未读刷新、翻页补缺口（参照 Mac）

// 业务接口 JSON 请求。completion 在主线程：code 为服务端业务码（网络/解析失败为 -1），result 为 result 字段。
- (void)qxq_requestJSON:(NSString *)method path:(NSString *)path body:(NSDictionary *)body
             completion:(void(^)(long long code, id result, NSString *message))completion {
    // 与 FootChatClientService appServerURLForPath:（私有）相同的校验
    NSString *address = [FootChatClientService sharedFootChatService].appServerAddress;
    NSURL *baseURL = address.length ? [NSURL URLWithString:address] : nil;
    NSURL *url = (baseURL.host.length && ([baseURL.scheme isEqualToString:@"https"] || [baseURL.scheme isEqualToString:@"http"]))
        ? [NSURL URLWithString:[address stringByAppendingString:path]] : nil;
    if (!url) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(-1, nil, @"no server"); });
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = method;
    request.timeoutInterval = 20;
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [request setValue:[self getClientId] forHTTPHeaderField:@"x-device-id"];
    NSString *token = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedToken"];
    if (token.length) [request setValue:token forHTTPHeaderField:@"x-auth-token"];
    if (body && [method isEqualToString:@"POST"]) request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    [[[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSDictionary *dict = [json isKindOfClass:[NSDictionary class]] ? json : nil;
        long long code = (error || !dict) ? -1 : [QXQServerSeq(dict[@"code"]) longLongValue];
        if (!error && dict && !QXQServerSeq(dict[@"code"])) code = -1;
        id result = dict[@"result"];
        NSString *message = [dict[@"message"] isKindOfClass:[NSString class]] ? dict[@"message"] : error.localizedDescription;
        dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(code, result, message); });
    }] resume];
}

static NSUInteger QXQRecentHistoryGeneration = 0;
static NSTimeInterval QXQRecentHistoryStartedAt = 0;

- (void)startRecentHistorySync:(void(^)(void))completion unavailable:(void(^)(void))unavailable {
    // 主线程。新连接会重新发起，旧任务作废（旧任务的结束标记按 taskId 忽略）。
    NSUInteger generation = ++QXQRecentHistoryGeneration;
    @synchronized (self) {
        self.recentHistoryActive = YES;
        self.recentHistoryTaskId = nil;
    }
    QXQRecentHistoryStartedAt = NSProcessInfo.processInfo.systemUptime;
    NSString *userId = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"] ?: @"";
    [self qxq_requestJSON:@"POST" path:@"/message/loadAllHistoryAsync" body:@{@"recentPerConversation": @20}
               completion:^(long long code, id result, NSString *message) {
        if (generation != QXQRecentHistoryGeneration) return;
        if (![userId isEqualToString:[[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"] ?: @""]) return;
        if (code == 404) {
            // 接口未部署（正式服）：走原来的 /loadRemoteMessage
            QXQWSLog(@"[RecentHistory] 接口未部署，改走 /loadRemoteMessage");
            @synchronized (self) { self.recentHistoryActive = NO; }
            if (unavailable) unavailable();
            return;
        }
        // 与原来 /loadRemoteMessage 一样：请求返回后就回调（同步置顶/免打扰），不等消息收完
        if (completion) completion();
        if (code == 500 && [message containsString:@"already in progress"]) {
            // 已有任务进行中：接受任意本 scope 的结束标记，30 秒内没收到就结束
            QXQWSLog(@"[RecentHistory] 已有任务进行中");
            [self qxq_armRecentHistoryTimer:generation delay:30];
            return;
        }
        NSString *taskId = [result isKindOfClass:[NSDictionary class]] ? QXQIdString(result[@"taskId"]) : nil;
        if (code != 0 || taskId.length == 0) {
            // 与 Mac 一致：发起失败只记日志，不回退旧接口（避免两套补拉同时跑），下次连接再试
            QXQWSLog(@"[RecentHistory] 发起失败 code=%lld", code);
            @synchronized (self) { self.recentHistoryActive = NO; }
            [self cancelRemoteMessageSync];
            return;
        }
        BOOL stillActive;
        @synchronized (self) {
            stillActive = self.recentHistoryActive;
            if (stillActive) self.recentHistoryTaskId = taskId;
        }
        if (!stillActive) return; // 响应前已收到结束标记
        QXQWSLog(@"[RecentHistory] 任务已发起 taskId=%@", taskId);
        [self qxq_armRecentHistoryTimer:generation delay:30];
    }];
}

// 等结束标记：先等 delay 秒，再每 10 秒查一次任务状态，最长 180 秒（与 Mac 相同）。
- (void)qxq_armRecentHistoryTimer:(NSUInteger)generation delay:(NSTimeInterval)delay {
    NSTimeInterval remaining = QXQRecentHistoryStartedAt + 180 - NSProcessInfo.processInfo.systemUptime;
    NSTimeInterval wait = MAX(0, MIN(delay, remaining));
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self qxq_onRecentHistoryTimer:generation];
    });
}

- (void)qxq_onRecentHistoryTimer:(NSUInteger)generation {
    if (generation != QXQRecentHistoryGeneration) return;
    NSString *taskId;
    BOOL active;
    @synchronized (self) { active = self.recentHistoryActive; taskId = self.recentHistoryTaskId; }
    if (!active) return;
    if (NSProcessInfo.processInfo.systemUptime - QXQRecentHistoryStartedAt >= 180) {
        [self qxq_forceFinishRecentHistory:@"max_wait"];
        return;
    }
    if (taskId.length == 0) {
        [self qxq_forceFinishRecentHistory:@"timeout_no_task"];
        return;
    }
    NSString *path = [NSString stringWithFormat:@"/message/loadAllHistoryAsync/%@",
                      [taskId stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet]];
    [self qxq_requestJSON:@"GET" path:path body:nil completion:^(long long code, id result, NSString *message) {
        if (generation != QXQRecentHistoryGeneration) return;
        NSString *status = [result isKindOfClass:[NSDictionary class]] && [result[@"status"] isKindOfClass:[NSString class]] ? result[@"status"] : nil;
        if (code == 0 && [@[@"COMPLETE", @"FAILED", @"EXPIRED", @"NOT_FOUND"] containsObject:status ?: @""]) {
            [self qxq_forceFinishRecentHistory:[@"status_" stringByAppendingString:status]];
            return;
        }
        [self qxq_armRecentHistoryTimer:generation delay:10];
    }];
}

// 超时或任务已结束但没收到结束标记：在收消息队列里结束「收取中」（排在已收到的消息之后），再刷新未读。
- (void)qxq_forceFinishRecentHistory:(NSString *)reason {
    @synchronized (self) { if (!self.recentHistoryActive) return; }
    QXQWSLog(@"[RecentHistory] 未收到结束标记，结束 reason=%@", reason);
    dispatch_async(self.msgProcessQueue, ^{
        [self cancelRemoteMessageSync];
        [self finishProcessingRemoteHistory];
        [self qxq_finishRecentHistoryTask:reason];
    });
}

// 任务结束（任意线程）：只执行一次。刷新服务端未读后回调。
- (void)qxq_finishRecentHistoryTask:(NSString *)reason {
    @synchronized (self) {
        if (!self.recentHistoryActive) return;
        self.recentHistoryActive = NO;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        NSUInteger generation = QXQRecentHistoryGeneration;
        QXQWSLog(@"[RecentHistory] 结束 reason=%@ elapsed=%.1fs", reason, NSProcessInfo.processInfo.systemUptime - QXQRecentHistoryStartedAt);
        [self qxq_refreshServerUnreadPage:nil page:0 generation:generation];
    });
}

// /conversation/list 分页刷新服务端未读（只更新本地已有会话）。失败保留本地未读。最多 100 页。
- (void)qxq_refreshServerUnreadPage:(NSString *)cursor page:(NSInteger)page generation:(NSUInteger)generation {
    void (^finish)(void) = ^{
        if (generation != QXQRecentHistoryGeneration) return;
        [[NSNotificationCenter defaultCenter] postNotificationName:@"kUnreadCountRefresh" object:nil];
    };
    if (page >= 100) { finish(); return; }
    NSMutableDictionary *body = [@{@"includeEmpty": @NO, @"withLatest": @NO, @"limit": @500} mutableCopy];
    if (cursor) body[@"cursor"] = cursor;
    NSString *userId = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"] ?: @"";
    [self qxq_requestJSON:@"POST" path:@"/conversation/list" body:body completion:^(long long code, id result, NSString *message) {
        if (generation != QXQRecentHistoryGeneration) return;
        NSArray *list = [result isKindOfClass:[NSDictionary class]] ? QXQArray(result[@"conversations"]) : nil;
        if (code != 0 || !list || ![userId isEqualToString:[[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"] ?: @""]) {
            if (code != 404) QXQWSLog(@"[RecentHistory] 刷新服务端未读失败 code=%lld", code);
            finish();
            return;
        }
        NSUInteger changed = 0;
        for (NSDictionary *item in list) {
            if (![item isKindOfClass:[NSDictionary class]]) continue;
            id available = item[@"unreadAvailable"];
            if ([available respondsToSelector:@selector(boolValue)] && ![available boolValue]) continue;
            NSNumber *unread = QXQServerSeq(item[@"unreadCount"]);
            NSString *to = QXQIdString(item[@"to"]);
            if (!unread || unread.longLongValue < 0 || to.length == 0) continue;
            id lastSendRaw = item[@"lastSendTime"];
            NSNumber *lastSend = QXQServerSeq(lastSendRaw);
            if (lastSendRaw && lastSendRaw != [NSNull null] && !lastSend) continue;
            FootChatConversation *conv = [[FootChatConversation alloc] init];
            conv.type = [QXQServerSeq(item[@"category"]) intValue] == 1 ? Group_Type : Single_Type;
            conv.target = to;
            conv.line = 0;
            if ([[FootChatConversationStore sharedManager] applyServerUnread:unread.integerValue lastSendTime:lastSend.longLongValue forConversation:conv]) changed++;
        }
        NSString *next = [result[@"nextCursor"] isKindOfClass:[NSString class]] ? result[@"nextCursor"] : nil;
        if ([result[@"hasMore"] respondsToSelector:@selector(boolValue)] && [result[@"hasMore"] boolValue] && next.length && ![next isEqualToString:cursor ?: @""]) {
            [self qxq_refreshServerUnreadPage:next page:page + 1 generation:generation];
            return;
        }
        QXQWSLog(@"[RecentHistory] 服务端未读已刷新 会话=%lu 变化=%lu", (unsigned long)list.count, (unsigned long)changed);
        finish();
    }];
}

- (void)loadHistoryMessages:(FootChatConversation *)conversation msgId:(long long)msgId offset:(NSInteger)offset
                 completion:(void(^)(NSInteger fetched, BOOL hasMore))completion {
    if (!conversation.target.length || offset == 0 || labs((long)offset) > 20 || msgId < 0) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(-1, NO); });
        return;
    }
    NSDictionary *body = @{@"to": conversation.target,
                           @"category": @(conversation.type == Group_Type ? 1 : 0),
                           @"msgId": [NSString stringWithFormat:@"%lld", msgId],
                           @"offset": @(offset)};
    NSString *userId = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"] ?: @"";
    [self qxq_requestJSON:@"POST" path:@"/message/loadHistoryMessage" body:body completion:^(long long code, id result, NSString *message) {
        NSArray *messages = [result isKindOfClass:[NSDictionary class]] ? QXQArray(result[@"messages"]) : nil;
        // 接口未部署（404）、失败、或期间换了账号：不写库
        if (code != 0 || !messages || ![userId isEqualToString:[[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"] ?: @""]) {
            if (completion) completion(-1, NO);
            return;
        }
        BOOL hasMore = [result[@"hasMore"] respondsToSelector:@selector(boolValue)] && [result[@"hasMore"] boolValue];
        NSMutableArray<NSDictionary *> *dicts = [NSMutableArray arrayWithCapacity:messages.count];
        for (id obj in messages) {
            if (![obj isKindOfClass:[NSDictionary class]]) continue;
            id clean = [self cleanNullValue:obj];
            if ([clean isKindOfClass:[NSDictionary class]]) [dicts addObject:clean];
        }
        NSInteger fetched = (NSInteger)dicts.count;
        if (fetched == 0) {
            if (completion) completion(0, hasMore);
            return;
        }
        // 与 WS 消息同一解析、落库流程，在收消息串行队列里执行，保证和实时消息不交错。
        dispatch_async(self.msgProcessQueue, ^{
            [self qxq_processBatch:dicts historyFetch:YES];
            dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(fetched, hasMore); });
        });
    }];
}

- (id)cleanNullValue:(id)obj {
    if (!obj || obj == [NSNull null] || [obj isKindOfClass:[NSNull class]]) {
        return nil;
    }

    // Dictionary
    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *dict = [NSMutableDictionary dictionary];
        [(NSDictionary *)obj enumerateKeysAndObjectsUsingBlock:^(id key, id value, BOOL *stop) {
            id cleanValue = [self cleanNullValue:value];
            if (cleanValue) {
                dict[key] = cleanValue;
            }
        }];
        return dict;
    }

    // Array
    if ([obj isKindOfClass:[NSArray class]]) {
        NSMutableArray *array = [NSMutableArray array];
        for (id value in (NSArray *)obj) {
            id cleanValue = [self cleanNullValue:value];
            if (cleanValue) {
                [array addObject:cleanValue];
            }
        }
        return array;
    }

    // String
    if ([obj isKindOfClass:[NSString class]]) {
        NSString *s = [(NSString *)obj stringByTrimmingCharactersInSet:
                       [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (s.length == 0) return nil;

        NSString *lower = s.lowercaseString;
        static NSSet *nullStrings;
        static dispatch_once_t onceToken;
        dispatch_once(&onceToken, ^{
            nullStrings = [NSSet setWithObjects:
                           @"<null>", @"(null)", @"null", @"nil", @"undefined", nil];
        });

        if ([nullStrings containsObject:lower]) {
            return nil;
        }

        return s;
    }

    // 其他类型（NSNumber 等）原样返回
    return obj;
}

//群主或者管理员
// 2026-12-08 群已解散的统一处理（WS 收到解散通知、进群时服务端返回「群组不存在」都走这里）。
// 普通成员：删除群信息、群成员、会话和全部聊天记录，之后该群消息不再写入；群主：保留会话，只读。
// 返回自己是否群主。可在任意线程调用，通知在主线程发出。
- (BOOL)applyGroupDismissed:(NSString *)groupId ownerUid:(NSString *)ownerUid {
    if (groupId.length == 0) return NO;
    NSString *myUserId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    BOOL isOwner = [self isDismissedGroupOwner:groupId ownerUid:ownerUid myUserId:myUserId];
    [[FootChatGroupStore sharedManager] markGroupDismissed:groupId];
    FootChatConversation *conversation = [[FootChatConversation alloc] init];
    conversation.type = Group_Type;
    conversation.line = 0;
    conversation.target = groupId;
    if (!isOwner) {
        [[FootChatGroupStore sharedManager] deleteGroupFromDB:groupId];
        [[FootChatGroupStore sharedManager] deleteGroupMembers:groupId];
        [[FootChatConversationStore sharedManager] removeConversation:conversation clearMessage:YES];
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:kQXQGroupDismissedNotification object:groupId
                                                          userInfo:@{@"isOwner": @(isOwner)}];
        if (!isOwner) {
            // 会话列表重新读库，去掉这个群。
            [[NSNotificationCenter defaultCenter] postNotificationName:kSettingUpdated object:conversation];
        }
    });
    return isOwner;
}

// 2026-12-08 群解散时判断自己是不是群主：优先用通知里的 ownerUid，没有时用本地群信息。
- (BOOL)isDismissedGroupOwner:(NSString *)groupId ownerUid:(NSString *)ownerUid myUserId:(NSString *)myUserId {
    if (myUserId.length == 0) return NO;
    if (ownerUid.length) return [ownerUid isEqualToString:myUserId];
    FootChatGroupInfo *groupInfo = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:groupId];
    return [groupInfo.owner isEqualToString:myUserId];
}

- (BOOL)isGroupOwnerOrManager:(FootChatConversation *)conversation {
    if (conversation.type != Group_Type) {
        return false;
    }
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    FootChatGroupInfo *groupInfo = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:conversation.target];
    if ([groupInfo.owner isEqualToString:userId]) {
        return YES;
    }
    __block BOOL isManager = false;
    NSArray<FootChatGroupMember *> *groupMembers = [[FootChatGroupStore sharedManager] getGroupMembers:conversation.target];
    [groupMembers enumerateObjectsUsingBlock:^(FootChatGroupMember * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
        // 原来比较的是群 ID（conversation.target），成员 ID 永远不会等于群 ID，管理员身份一直识别不出来。
        if ([obj.memberId isEqualToString:userId]) {
            if (obj.type == Member_Type_Manager) {
                isManager = YES;
            }
            *stop = YES;
        }
    }];
    return isManager;
}

// Base64 转 UIImage
- (UIImage *)imageFromBase64:(NSString *)base64String {
    if (base64String.length == 0) {
        return nil;
    }
    
    // 如果带了 data:image/png;base64, 这样的前缀，先去掉
    NSRange commaRange = [base64String rangeOfString:@","];
    if (commaRange.location != NSNotFound) {
        base64String = [base64String substringFromIndex:commaRange.location + 1];
    }
    
    // 解码 Base64
    NSData *imageData = [[NSData alloc] initWithBase64EncodedString:base64String
                                                            options:NSDataBase64DecodingIgnoreUnknownCharacters];
    if (!imageData) {
        return nil;
    }
    
    // 转成 UIImage
    UIImage *image = [UIImage imageWithData:imageData];
    return image;
}


/// 安全转换任意对象到 uint64_t（IM / WS 场景专用）
static inline uint64_t safeParseUint64(id obj) {
    if (!obj || obj == [NSNull null]) {
        return 0;
    }

    // NSNumber（最可靠）
    if ([obj isKindOfClass:[NSNumber class]]) {
        return [(NSNumber *)obj unsignedLongLongValue];
    }

    // NSString
    if ([obj isKindOfClass:[NSString class]]) {
        NSString *s = [(NSString *)obj stringByTrimmingCharactersInSet:
                       [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (s.length == 0) return 0;

        NSString *lower = s.lowercaseString;

        // 所有“语义 null”
        static NSSet *nullStrings;
        static dispatch_once_t onceToken;
        dispatch_once(&onceToken, ^{
            nullStrings = [NSSet setWithObjects:
                           @"<null>", @"(null)", @"null", @"nil", @"undefined", nil];
        });

        if ([nullStrings containsObject:lower]) {
            return 0;
        }

        // 必须是纯数字
        NSCharacterSet *nonDigits = [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
        if ([s rangeOfCharacterFromSet:nonDigits].location != NSNotFound) {
            return 0;
        }

        // 这里再用 strtoull，100% 安全
        return strtoull(s.UTF8String, NULL, 10);
    }

    // 其他任何类型，一律不信
    return 0;
}


@end
