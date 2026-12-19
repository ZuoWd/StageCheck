//
//  Config.m
//  Wildfire Chat
//
//  Created by WF Chat on 2017/10/21.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "WFCConfig.h"
#import <WFChatClient/FootChatClientService.h>
#import <WFChatClient/FootChatSocketService.h>
#import <WFChatClient/FootChatIMService.h>
#import <UIKit/UIKit.h>

//IM服务HOST，域名或者IP，注意不能带http头，也不能带端口。
//NSString *IM_SERVER_HOST = @"wildfirechat.net";
//NSString *IM_SERVER_HOST = @"52.220.54.25";
NSString *IM_SERVER_HOST = @"api.866chat.com";

// App Server默认使用的是8888端口，替换为自己部署的服务时需要注意端口别填错了，使用http访问appserver时，需要确保appserver的配置文件中的wfc.all_client_support_ssl参数为false
// 正式商用时，建议用https，确保token安全，可以使用nginx反向代理添加对ssl的支持。需要确保appserver的配置文件中的wfc.all_client_support_ssl参数为true
// 如果您使用web-chat，由于最新chrome浏览器的策略，只有使用https才能带上cookie访问appserver的接口，所以就必须使
// wfc.all_client_support_ssl为tue，所以客户端也必须使用https的应用服务地址

//NSString *APP_SERVER_ADDRESS = @"http://wildfirechat.net:8888";
//NSString *APP_SERVER_ADDRESS = @"https://app.wildfirechat.net"; // 官方
//NSString *APP_SERVER_ADDRESS = @"http://54.254.43.61:8888";

//NSString *APP_SERVER_ADDRESS = @"https://api-qxq.im2026test.shop"; // 测试服务器
// 测试服务器备用线路：API https://api1-qxq.im2026test.shop
// 测试服务器备用线路：WebSocket wss://ws1-qxq.im2026test.shop/

//NSString *APP_SERVER_ADDRESS = @"http://54.254.43.61:8988";
//NSString *APP_SERVER_ADDRESS = @"http://api.866chat.com:8888"; // 正式服务器
NSString *APP_SERVER_ADDRESS = @"https://api.qqim1.app"; // 正式服务器

static NSString * const QXQTestEnvironmentKey = @"QXQUsesTestEnvironment";

BOOL QXQUsesTestEnvironment(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:QXQTestEnvironmentKey];
}

#pragma mark - 备用线路（2026-12-03，规则同 PC BackupLineService / BackupLineState）
// 线路是「API + WS」一对。优先级：内置入口（主线路）> 上次连接成功的线路 > 运行时拉到的 backupDomains（存 UserDefaults）。按 API 去重。
// 2026-12-20 改为内置主线路排第一（原来运行时线路/上次成功线路排在主线路前面，测试服 backupDomains 第一条是坏域名时会先用它）。
// HTTP（网络不可达）或 WS（同一线路连续重连 3 次）失败时两侧一起切到下一条；
// 已经是最后一条时不循环，2 分钟后回到第一条。拉到新线路表时也回到第一条。
// global_config 的 result.version[0].backupDomains 是 JSON 字符串：{"routes":[{"api":"https://...","ws":"wss://.../"}]}

static NSString *const QXQLineRoutesKeyFormat = @"QXQBackupRoutes_%@";     // 运行时线路，按环境分开存
static NSString *const QXQLineLastLoginKeyFormat = @"QXQBackupLastLine_%@"; // 上次连接成功的线路
static const NSUInteger QXQLineHTTPFailureThreshold = 3;
static const NSTimeInterval QXQLineExhaustedRecovery = 120;
static const NSTimeInterval QXQLineMinRefreshInterval = 600;

static NSString *QXQBuiltinAPI(void) {
    return QXQUsesTestEnvironment() ? @"https://api-qxq.im2026test.shop" : @"https://api.qqim1.app";
}
static NSString *QXQEnvKey(void) {
    return QXQUsesTestEnvironment() ? @"test" : @"prod";
}
static NSString *QXQNormalizeAPI(id raw) {
    if (![raw isKindOfClass:[NSString class]]) return nil;
    NSString *s = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    while ([s hasSuffix:@"/"]) s = [s substringToIndex:s.length - 1];
    NSURL *u = [NSURL URLWithString:s];
    if (!u.host.length || !([u.scheme isEqualToString:@"https"] || [u.scheme isEqualToString:@"http"])) return nil;
    return s;
}
static NSString *QXQNormalizeWS(id raw) {
    if (![raw isKindOfClass:[NSString class]]) return nil;
    NSString *s = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSURL *u = [NSURL URLWithString:s];
    if (!u.host.length || !([u.scheme isEqualToString:@"wss"] || [u.scheme isEqualToString:@"ws"])) return nil;
    return [s hasSuffix:@"/"] ? s : [s stringByAppendingString:@"/"];
}

// 返回 nil 表示服务端没给这份配置（字段缺失/空串），调用方保留已有线路；格式错误同样返回 nil 并打日志。
static NSArray<NSDictionary *> *QXQParseBackupDomains(id raw) {
    if (![raw isKindOfClass:[NSString class]] || [raw length] == 0) return nil;
    id parsed = [NSJSONSerialization JSONObjectWithData:[raw dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    NSArray *routes = [parsed isKindOfClass:[NSDictionary class]] ? parsed[@"routes"] : nil;
    if (![routes isKindOfClass:[NSArray class]]) { NSLog(@"[Line] backupDomains 格式错误，忽略"); return nil; }
    NSMutableArray *out = [NSMutableArray array];
    for (id item in routes) {
        NSString *api = [item isKindOfClass:[NSDictionary class]] ? QXQNormalizeAPI(item[@"api"]) : nil;
        NSString *ws = [item isKindOfClass:[NSDictionary class]] ? QXQNormalizeWS(item[@"ws"]) : nil;
        if (!api || !ws) { NSLog(@"[Line] backupDomains 有一条线路格式错误，整份忽略"); return nil; }
        [out addObject:@{@"api": api, @"ws": ws}];
    }
    return out;
}

// 按线路的 WS 根地址改写连接地址（同 PC applyLineWebSocketUrl）：
// 线路只有主机（wss://host/）时只换协议和主机，路径沿用；线路带路径时 = 根地址 + 原地址最后一段（JWT）。
static NSString *QXQApplyLineWS(NSString *lineWS, NSString *current) {
    NSURL *base = lineWS.length ? [NSURL URLWithString:lineWS] : nil;
    NSURLComponents *cur = current.length ? [NSURLComponents componentsWithString:current] : nil;
    if (!base.host.length || !cur.host.length) return current;
    if (base.path.length == 0 || [base.path isEqualToString:@"/"]) {
        cur.scheme = base.scheme;
        cur.host = base.host;
        cur.port = base.port;
        return cur.string ?: current;
    }
    NSString *token = cur.path.lastPathComponent;
    if (token.length == 0 || [token isEqualToString:@"/"]) return current;
    NSString *joined = [lineWS stringByAppendingString:token];
    return cur.percentEncodedQuery.length ? [joined stringByAppendingFormat:@"?%@", cur.percentEncodedQuery] : joined;
}

@interface QXQLineManager : NSObject
+ (instancetype)shared;
- (void)start;                                  // 首次应用环境后调用：装好 WS 改写与失败回调，按当前环境生效
- (NSString *)activeAPI;
- (void)markConnected;                          // WS 连上：当前线路记为上次成功线路
- (BOOL)reportAPIFailure:(NSError *)error;      // HTTP 失败（调用方已确认为不可达）；达到阈值时切线路并返回 YES
- (void)reportAPISuccess;                       // 收到任意 HTTP 响应：失败计数清零
- (void)updateBackupDomains:(id)raw;            // /global_config 的 version[0].backupDomains
- (void)refreshIfNeeded;                        // 前台时按最小间隔刷新 /global_config
@end

@implementation QXQLineManager {
    NSString *_activeKey;   // 当前生效线路的 api，空 = 用第一条
    NSUInteger _httpFailures;
    BOOL _exhausted;
    NSString *_lastWSServer; // 最近一次实际连接用的 WS 根地址（scheme://host/）
}
+ (instancetype)shared {
    static QXQLineManager *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [QXQLineManager new]; });
    return s;
}

- (instancetype)init {
    if (self = [super init]) {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onConnectionStatus:) name:kConnectionStatusChanged object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onForeground) name:UIApplicationDidBecomeActiveNotification object:nil];
    }
    return self;
}

- (void)start {
    _activeKey = nil; // 启动或换环境：从最高优先级算起
    _httpFailures = 0;
    __weak typeof(self) weakSelf = self;
    FootChatSocketService *socket = [FootChatSocketService sharedInstance];
    socket.webSocketURLRewriter = ^NSString *(NSString *url) { return [weakSelf rewriteWebSocketURL:url]; };
    socket.reconnectFailureHandler = ^(NSUInteger attempts) { [weakSelf onWebSocketRepeatedFailure]; };
    [self applyActive];
    [self refreshIfNeeded];
}

#pragma mark 线路表
- (NSArray<NSDictionary *> *)lines {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSString *env = QXQEnvKey();
    NSMutableArray *all = [NSMutableArray array];
    NSDictionary *last = [defaults dictionaryForKey:[QXQLineLastLoginKeyFormat stringByAppendingString:env]];
    if ([last isKindOfClass:[NSDictionary class]]) [all addObject:last];
    NSArray *runtime = [defaults arrayForKey:[QXQLineRoutesKeyFormat stringByAppendingString:env]];
    if ([runtime isKindOfClass:[NSArray class]]) [all addObjectsFromArray:runtime];
    NSString *builtin = QXQBuiltinAPI();
    NSString *builtinWS = nil;
    NSMutableArray *out = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *line in all) {
        NSString *api = QXQNormalizeAPI(line[@"api"]);
        if (!api) continue;
        if ([api isEqualToString:builtin]) {
            // 同一主线路的条目只用来补配对的 WS 地址，取最靠前（最近连上 / 服务端配置）的。
            if (!builtinWS) builtinWS = QXQNormalizeWS(line[@"ws"]);
            continue;
        }
        if ([seen containsObject:api]) continue;
        [seen addObject:api];
        [out addObject:@{@"api": api, @"ws": QXQNormalizeWS(line[@"ws"]) ?: @""}];
    }
    // 内置入口的 WS 未知：用当前登录 token 的主机。只有登录过才有，没有就只切 API。
    if (!builtinWS.length) builtinWS = self.currentWSServer;
    [out insertObject:@{@"api": builtin, @"ws": builtinWS ?: @""} atIndex:0];
    return out;
}

- (NSString *)currentWSServer {
    NSString *token = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedwebsocketToken"];
    NSURLComponents *c = token.length ? [NSURLComponents componentsWithString:token] : nil;
    if (!c.host.length) return nil;
    NSString *port = c.port ? [NSString stringWithFormat:@":%@", c.port] : @"";
    return [NSString stringWithFormat:@"%@://%@%@/", c.scheme ?: @"wss", c.host, port];
}

- (NSString *)activeAPI {
    return [self activeLine][@"api"] ?: QXQBuiltinAPI();
}

- (NSDictionary *)activeLine {
    NSArray *lines = [self lines];
    if (lines.count == 0) return nil;
    for (NSDictionary *line in lines) {
        if ([line[@"api"] isEqualToString:_activeKey ?: @""]) return line;
    }
    _activeKey = lines.firstObject[@"api"];
    return lines.firstObject;
}

// 让 APP_SERVER_ADDRESS、ClientService 和之后的 WS 连接都走当前线路。
- (void)applyActive {
    NSString *api = [self activeLine][@"api"];
    if (!api.length) api = QXQBuiltinAPI();
    APP_SERVER_ADDRESS = api;
    FootChatClientService.sharedFootChatService.appServerAddress = api;
}

- (void)switchToNextLine:(NSString *)reason {
    NSArray *lines = [self lines];
    NSUInteger index = 0;
    for (NSUInteger i = 0; i < lines.count; i++) {
        if ([lines[i][@"api"] isEqualToString:_activeKey ?: @""]) { index = i; break; }
    }
    if (index + 1 >= lines.count) {
        // 不循环，避免在死线路上来回跳；2 分钟后从第一条再试。
        if (!_exhausted) {
            NSLog(@"[Line] %@：全部线路不可用，%d 秒后回到第一条", reason, (int)QXQLineExhaustedRecovery);
            _exhausted = YES;
            __weak typeof(self) weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(QXQLineExhaustedRecovery * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [weakSelf resetToPrimary];
            });
        }
        return;
    }
    _exhausted = NO;
    _httpFailures = 0;
    _activeKey = lines[index + 1][@"api"];
    NSLog(@"[Line] %@，切换线路 -> %@", reason, _activeKey);
    [self applyActive];
    // HTTP 地址已换，WS 用新的地址立即重连（同样的登录状态）。
    [[FootChatSocketService sharedInstance] retryConnect];
}

- (void)resetToPrimary {
    NSArray *lines = [self lines];
    if (lines.count == 0) return;
    _exhausted = NO;
    _httpFailures = 0;
    if (![lines.firstObject[@"api"] isEqualToString:_activeKey ?: @""]) {
        _activeKey = lines.firstObject[@"api"];
        NSLog(@"[Line] 回到第一条线路 %@", _activeKey);
        [self applyActive];
        [[FootChatSocketService sharedInstance] retryConnect];
    }
}

#pragma mark 失败与成功
// AFNetworking 失败回调里能拿到的 NSError：域名解析失败、连不上、连接被重置等。超时、断网不算线路问题。
- (BOOL)reportAPIFailure:(NSError *)error {
    NSInteger code = error.code;
    BOOL unreachable = [error.domain isEqualToString:NSURLErrorDomain] &&
        (code == NSURLErrorCannotFindHost || code == NSURLErrorCannotConnectToHost ||
         code == NSURLErrorDNSLookupFailed || code == NSURLErrorNetworkConnectionLost ||
         code == NSURLErrorSecureConnectionFailed || code == NSURLErrorResourceUnavailable);
    if (!unreachable) return NO;
    _httpFailures += 1;
    if (_httpFailures < QXQLineHTTPFailureThreshold) return NO;
    _httpFailures = 0;
    [self switchToNextLine:@"HTTP 连续不可达"];
    return YES;
}

- (void)reportAPISuccess {
    _httpFailures = 0;
}

- (void)onWebSocketRepeatedFailure {
    _httpFailures = 0;
    [self switchToNextLine:@"WS 连续重连失败"];
}

- (void)onConnectionStatus:(NSNotification *)note {
    NSInteger status = [note.object isKindOfClass:[NSNumber class]] ? [note.object integerValue] : -99;
    if (status == 1 || status == 2) [self markConnected]; // 已连接 / 接收中
}

- (void)markConnected {
    NSString *api = [self activeLine][@"api"];
    if (!api.length) return;
    NSString *ws = _lastWSServer ?: [self currentWSServer] ?: @"";
    [[NSUserDefaults standardUserDefaults] setObject:@{@"api": api, @"ws": ws}
                                              forKey:[QXQLineLastLoginKeyFormat stringByAppendingString:QXQEnvKey()]];
}

- (NSString *)rewriteWebSocketURL:(NSString *)url {
    NSString *ws = [self activeLine][@"ws"];
    NSString *result = ws.length ? QXQApplyLineWS(ws, url) : url;
    NSURLComponents *c = result.length ? [NSURLComponents componentsWithString:result] : nil;
    if (c.host.length) {
        _lastWSServer = [NSString stringWithFormat:@"%@://%@%@/", c.scheme ?: @"wss", c.host, c.port ? [NSString stringWithFormat:@":%@", c.port] : @""];
    }
    return result;
}

#pragma mark 刷新
- (void)onForeground {
    [self refreshIfNeeded];
}

- (void)updateBackupDomains:(id)raw {
    NSArray *routes = QXQParseBackupDomains(raw);
    if (!routes) return; // 老服务端没有这项，保留已有线路
    NSString *key = [QXQLineRoutesKeyFormat stringByAppendingString:QXQEnvKey()];
    [NSUserDefaults.standardUserDefaults setObject:routes forKey:key];
    NSLog(@"[Line] 已更新运行时线路 %lu 条", (unsigned long)routes.count);
    [self resetToPrimary]; // 拿到最新线路表：不再停在降级后的线路上
}

- (void)refreshIfNeeded {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSString *stampKey = [@"QXQBackupRoutesFetchedAt_" stringByAppendingString:QXQEnvKey()];
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    if (now - [defaults doubleForKey:stampKey] < QXQLineMinRefreshInterval) return;
    [defaults setDouble:now forKey:stampKey];
    // 依次尝试所有线路：第一条不通时，后面的线路也能拿到最新配置。
    NSArray *lines = [self lines];
    [self fetchGlobalConfigFrom:lines index:0];
}

- (void)fetchGlobalConfigFrom:(NSArray<NSDictionary *> *)lines index:(NSUInteger)index {
    if (index >= lines.count) { NSLog(@"[Line] 所有线路都拉不到 global_config"); return; }
    NSString *api = lines[index][@"api"];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[api stringByAppendingString:@"/global_config"]]];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 10;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [@"{}" dataUsingEncoding:NSUTF8StringEncoding];
    __weak typeof(self) weakSelf = self;
    NSArray *current = lines;
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSDictionary *dict = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSDictionary *result = [dict isKindOfClass:[NSDictionary class]] && [dict[@"result"] isKindOfClass:[NSDictionary class]] ? dict[@"result"] : nil;
        NSArray *versions = [result[@"version"] isKindOfClass:[NSArray class]] ? result[@"version"] : nil;
        NSDictionary *first = [versions.firstObject isKindOfClass:[NSDictionary class]] ? versions.firstObject : nil;
        if (!first) {
            dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf fetchGlobalConfigFrom:current index:index + 1]; });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf updateBackupDomains:first[@"backupDomains"]]; });
    }] resume];
}
@end

BOOL QXQReportAPIFailure(NSError *error) { return [[QXQLineManager shared] reportAPIFailure:error]; }
void QXQReportAPISuccess(void) { [[QXQLineManager shared] reportAPISuccess]; }
void QXQUpdateBackupDomains(id raw) { [[QXQLineManager shared] updateBackupDomains:raw]; }

void QXQApplySavedEnvironment(void) {
    APP_SERVER_ADDRESS = QXQBuiltinAPI();
    [FootChatClientService sharedFootChatService].appServerAddress = APP_SERVER_ADDRESS;
    // 2026-12-03 备用线路：有上次成功的线路或运行时线路时，APP_SERVER_ADDRESS 会改成当前线路。
    [[QXQLineManager shared] start];
}

void QXQSetTestEnvironment(BOOL enabled) {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:QXQTestEnvironmentKey];
    QXQApplySavedEnvironment();
}


//组织通讯录服务地址，如果没有部署，可以设置为nil
NSString *ORG_SERVER_ADDRESS = @"https://org.wildfirechat.cn";

// Turn服务配置，用户音视频通话功能，详情参考 https://docs.wildfirechat.net/webrtc/
// 我们提供的服务仅供用户测试和体验，为了保证测试可用，我们会不定期的更改密码。
// 上线时请一定要切换成你们自己的服务。
//NSString *ICE_ADDRESS = @"turn:turn.wildfirechat.net:3478";
//NSString *ICE_USERNAME = @"wfchat";
//NSString *ICE_PASSWORD = @"wfchat1";
NSString *ICE_ADDRESS = @"turn:54.254.43.61:3478";
NSString *ICE_USERNAME = @"wfchat";
NSString *ICE_PASSWORD = @"A6968F2A93949455DE1E7C305AA13F61";

//用户协议和隐私政策，上线前请替换成您自己的内容
NSString *USER_PRIVACY_URL = @"https://wildfirechat.net/wildfirechat_user_privacy.html";
NSString *USER_AGREEMENT_URL = @"https://wildfirechat.net/wildfirechat_user_agreement.html";

NSString *FILE_TRANSFER_ID = @"wfc_file_transfer";

//如果想要关掉工作台，把WORK_PLATFORM_URL设置为nil就可以了
//NSString *WORK_PLATFORM_URL = nil;
NSString *WORK_PLATFORM_URL = @"https://open.wildfirechat.cn/work.html";

//有2种登录方式，手机号码+验证码登录 和 手机号码+密码登录。
//这个开关是否优先密码登录
BOOL Prefer_Password_Login = YES;

//发送日志命令，当发送此文本消息时，会把协议栈日志发送到当前会话中，为空时关闭此功能。
NSString *Send_Log_Command = @"*#marslog#";
