//
//  FootChatClientService.m
//  WFChatClient
//
//  Created by wtb on 2025/8/14.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import "FootChatClientService.h"
#import "FootChatSocketService.h"

@interface FootChatUploadProgressDelegate : NSObject <NSURLSessionTaskDelegate>
@property (nonatomic, copy) void (^progressBlock)(long uploaded, long total);
@property (nonatomic, assign) long fallbackTotalBytes;
@end

@implementation FootChatUploadProgressDelegate

- (void)URLSession:(NSURLSession *)session
              task:(NSURLSessionTask *)task
   didSendBodyData:(int64_t)bytesSent
    totalBytesSent:(int64_t)totalBytesSent
totalBytesExpectedToSend:(int64_t)totalBytesExpectedToSend {
    if (!self.progressBlock) {
        return;
    }
    long total = totalBytesExpectedToSend > 0 ? (long)totalBytesExpectedToSend : self.fallbackTotalBytes;
    self.progressBlock((long)totalBytesSent, total);
}

@end

#pragma mark - 分片上传（2026-12-03，协议见后端 multipart-upload-api.md）
// 文件走 /uploads/multipart/*（2026-12-08 起不限大小，小文件 1 片）：按服务端给的分片大小并发 PUT 到 S3，单片失败只重传该片，
// 24 小时内同一文件重发时从已上传分片续传。init 阶段失败（接口未部署、参数被拒、网络等）一律退回旧的单次 PUT。

static NSString *const QXQMultipartSessionsKey = @"QXQMultipartUploadSessions";

// 线上 JSON 可能把整数序列化成字符串，统一按数字取。
static long long QXQMPInt(id value) {
    if ([value isKindOfClass:[NSNumber class]] || [value isKindOfClass:[NSString class]]) return [value longLongValue];
    return 0;
}
static NSString *QXQMPString(id value) {
    return [value isKindOfClass:[NSString class]] ? value : nil;
}

@interface FootChatMultipartUploader : NSObject <NSURLSessionTaskDelegate>
+ (BOOL)isAvailableForBase:(NSString *)base;
- (instancetype)initWithBase:(NSString *)base
                    fileName:(NSString *)fileName
                        data:(NSData *)data
                     fileURL:(NSURL *)fileURL
                  totalBytes:(long long)totalBytes;
- (void)startWithProgress:(void(^)(long uploaded, long total))progress
                  success:(void(^)(NSString *remoteUrl))success
                     fail:(void(^)(int error_code, NSString *message))fail
                 fallback:(void(^)(void))fallback;
@end

@implementation FootChatMultipartUploader {
    NSString *_base;
    NSString *_fileName;
    NSData *_data;
    NSURL *_fileURL;
    long long _total;
    NSString *_identity;          // 文件路径+大小+修改时间；NSData 上传没有，不续传
    dispatch_queue_t _queue;      // 所有状态只在这个串行队列上读写
    NSURLSession *_session;
    NSString *_token;
    long long _partSize;
    NSInteger _partCount;
    NSInteger _concurrency;
    NSMutableDictionary<NSNumber *, NSDictionary *> *_tickets;
    NSMutableArray<NSNumber *> *_pending;
    NSInteger _active;
    long long _doneBytes;
    NSMutableDictionary<NSNumber *, NSNumber *> *_inflight; // taskIdentifier -> 已发送字节
    CFAbsoluteTime _lastReport;
    BOOL _finished;
    void (^_progress)(long, long);
    void (^_success)(NSString *);
    void (^_fail)(int, NSString *);
    void (^_fallback)(void);
}

static NSMutableDictionary<NSString *, NSDate *> *QXQMPUnavailableUntil;

+ (BOOL)isAvailableForBase:(NSString *)base {
    @synchronized (self) {
        NSDate *until = QXQMPUnavailableUntil[base];
        return !until || until.timeIntervalSinceNow <= 0;
    }
}

// 接口返回 404（服务器还没部署）时，10 分钟内不再尝试，直接走旧接口，省掉一次请求。
+ (void)markUnavailableForBase:(NSString *)base {
    @synchronized (self) {
        if (!QXQMPUnavailableUntil) QXQMPUnavailableUntil = [NSMutableDictionary dictionary];
        QXQMPUnavailableUntil[base] = [NSDate dateWithTimeIntervalSinceNow:600];
    }
}

- (instancetype)initWithBase:(NSString *)base fileName:(NSString *)fileName data:(NSData *)data
                     fileURL:(NSURL *)fileURL totalBytes:(long long)totalBytes {
    if (self = [super init]) {
        _base = [base copy];
        NSString *name = fileName.lastPathComponent; // 服务端不接受目录分隔符
        _fileName = name.length ? name : @"file";
        _data = data;
        _fileURL = fileURL;
        _total = totalBytes;
        _queue = dispatch_queue_create("qxq.multipart.upload", DISPATCH_QUEUE_SERIAL);
        _tickets = [NSMutableDictionary dictionary];
        _pending = [NSMutableArray array];
        _inflight = [NSMutableDictionary dictionary];
        if (fileURL.path.length) {
            NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:fileURL.path error:nil];
            long long mtime = (long long)[attrs.fileModificationDate timeIntervalSince1970];
            _identity = [NSString stringWithFormat:@"%@|%lld|%lld", fileURL.path, totalBytes, mtime];
        }
    }
    return self;
}

- (void)startWithProgress:(void(^)(long, long))progress success:(void(^)(NSString *))success
                     fail:(void(^)(int, NSString *))fail fallback:(void(^)(void))fallback {
    _progress = progress; _success = success; _fail = fail; _fallback = fallback;
    dispatch_async(_queue, ^{
        NSDictionary *saved = [self savedSession];
        if (!saved) { [self initTask]; return; }
        [self api:@"status" body:@{@"sessionToken": saved[@"sessionToken"]} completion:^(long long code, id result, NSString *message) {
            NSDictionary *r = [result isKindOfClass:[NSDictionary class]] ? result : nil;
            if (code == 0 && r) {
                NSString *url = QXQMPString(r[@"requestUrl"]);
                if ([QXQMPString(r[@"status"]) isEqualToString:@"COMPLETED"] && url.length) {
                    [self removeSavedSession];
                    [self finishWithURL:url];
                    return;
                }
                if (QXQMPInt(r[@"fileSize"]) == self->_total) {
                    NSLog(@"[Multipart] 续传，已上传 %lu 片", (unsigned long)([r[@"parts"] isKindOfClass:[NSArray class]] ? [r[@"parts"] count] : 0));
                    [self adoptSession:saved uploadedParts:r[@"parts"] tickets:nil];
                    return;
                }
            }
            [self removeSavedSession]; // 过期、被取消或不属于当前用户：重新开始
            [self initTask];
        }];
    });
}

- (void)initTask {
    NSDictionary *body = @{@"files": @[@{@"fileName": _fileName, @"fileSize": @(_total)}]};
    [self api:@"init" body:body completion:^(long long code, id result, NSString *message) {
        NSArray *files = [result isKindOfClass:[NSDictionary class]] ? result[@"files"] : nil;
        NSDictionary *s = ([files isKindOfClass:[NSArray class]] && [files.firstObject isKindOfClass:[NSDictionary class]]) ? files.firstObject : nil;
        if (code != 0 || QXQMPString(s[@"sessionToken"]).length == 0 || QXQMPInt(s[@"fileSize"]) != self->_total) {
            if (code == 404) [FootChatMultipartUploader markUnavailableForBase:self->_base];
            NSLog(@"[Multipart] init 失败 code=%lld，改走旧接口", code);
            [self fallback];
            return;
        }
        [self saveSession:s];
        [self adoptSession:s uploadedParts:nil tickets:s[@"parts"]];
    }];
}

// uploadedParts 来自 status（续传），tickets 来自 init（新任务自带全部分片地址）。
- (void)adoptSession:(NSDictionary *)s uploadedParts:(id)uploadedParts tickets:(id)tickets {
    _token = QXQMPString(s[@"sessionToken"]);
    _partSize = QXQMPInt(s[@"partSize"]);
    _partCount = (NSInteger)QXQMPInt(s[@"partCount"]);
    NSInteger c = (NSInteger)QXQMPInt(s[@"concurrency"]);
    _concurrency = MIN(MAX(c, 1), 6);
    if (c <= 0) _concurrency = 4;
    if (_partSize <= 0 || _partCount <= 0 || (_partCount - 1) * _partSize >= _total || _partCount * _partSize < _total) {
        [self removeSavedSession];
        [self failWithCode:-3 message:@"分片参数无效"];
        return;
    }
    if ([tickets isKindOfClass:[NSArray class]]) {
        for (NSDictionary *t in tickets) {
            if (![t isKindOfClass:[NSDictionary class]]) continue;
            NSInteger n = (NSInteger)QXQMPInt(t[@"partNumber"]);
            if (n > 0) _tickets[@(n)] = t;
        }
    }
    // 续传时跳过编号和大小都正确的分片。
    NSMutableSet<NSNumber *> *done = [NSMutableSet set];
    if ([uploadedParts isKindOfClass:[NSArray class]]) {
        for (NSDictionary *p in uploadedParts) {
            if (![p isKindOfClass:[NSDictionary class]]) continue;
            NSInteger n = (NSInteger)QXQMPInt(p[@"partNumber"]);
            if (n > 0 && n <= _partCount && QXQMPInt(p[@"size"]) == [self sizeOfPart:n]) [done addObject:@(n)];
        }
    }
    for (NSInteger n = 1; n <= _partCount; n++) {
        if ([done containsObject:@(n)]) _doneBytes += [self sizeOfPart:n];
        else [_pending addObject:@(n)];
    }
    NSOperationQueue *delegateQueue = [[NSOperationQueue alloc] init];
    delegateQueue.maxConcurrentOperationCount = 1;
    delegateQueue.underlyingQueue = _queue;
    _session = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration defaultSessionConfiguration]
                                             delegate:self delegateQueue:delegateQueue];
    [self reportProgress:YES];
    [self pump];
}

- (long long)sizeOfPart:(NSInteger)n {
    return MIN(_partSize, _total - (long long)(n - 1) * _partSize);
}

- (void)pump {
    if (_finished) return;
    if (_pending.count == 0 && _active == 0) { [self complete:0]; return; }
    while (_active < _concurrency && _pending.count > 0) {
        NSNumber *n = _pending.firstObject;
        [_pending removeObjectAtIndex:0];
        _active++;
        [self uploadPart:n.integerValue attempt:0];
    }
}

// 每片最多 3 次；重试或地址快过期（剩不到 30 秒）时先向 /parts 刷新该片地址，不重新 init。
- (void)uploadPart:(NSInteger)n attempt:(NSInteger)attempt {
    if (_finished) return;
    NSDictionary *ticket = _tickets[@(n)];
    BOOL stale = !ticket || QXQMPInt(ticket[@"expiresAt"]) <= (long long)[[NSDate date] timeIntervalSince1970] + 30;
    if (attempt == 0 && !stale) { [self putPart:n ticket:ticket attempt:attempt]; return; }
    [self api:@"parts" body:@{@"sessionToken": _token, @"partNumbers": @[@(n)]} completion:^(long long code, id result, NSString *message) {
        NSDictionary *t = ([result isKindOfClass:[NSArray class]] && [[result firstObject] isKindOfClass:[NSDictionary class]]) ? [result firstObject] : nil;
        if (code != 0 || !t) {
            [self partFailed:n attempt:attempt code:(int)code message:message ?: @"获取分片地址失败" terminal:(code == 403 || code == 404 || code == 409)];
            return;
        }
        self->_tickets[@(n)] = t;
        [self putPart:n ticket:t attempt:attempt];
    }];
}

- (void)putPart:(NSInteger)n ticket:(NSDictionary *)ticket attempt:(NSInteger)attempt {
    NSURL *url = [NSURL URLWithString:QXQMPString(ticket[@"uploadUrl"]) ?: @""];
    long long size = [self sizeOfPart:n];
    NSData *chunk = url ? [self chunkForPart:n] : nil;
    if (!chunk || (long long)chunk.length != size || QXQMPInt(ticket[@"size"]) != size) {
        [self partFailed:n attempt:2 code:-5 message:@"读取分片失败" terminal:YES];
        return;
    }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = QXQMPString(ticket[@"uploadMethod"]) ?: @"PUT";
    req.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    // 签名绑定了长度和返回的请求头：原样带上，不加登录头、不加 Content-Type、不压缩。
    NSDictionary *headers = [ticket[@"uploadHeaders"] isKindOfClass:[NSDictionary class]] ? ticket[@"uploadHeaders"] : nil;
    [headers enumerateKeysAndObjectsUsingBlock:^(id key, id obj, BOOL *stop) {
        if ([key isKindOfClass:[NSString class]] && [obj isKindOfClass:[NSString class]]) [req setValue:obj forHTTPHeaderField:key];
    }];
    __block NSURLSessionUploadTask *task = nil;
    task = [_session uploadTaskWithRequest:req fromData:chunk completionHandler:^(NSData *body, NSURLResponse *resp, NSError *error) {
        [self->_inflight removeObjectForKey:@(task.taskIdentifier)];
        if (self->_finished) return;
        NSInteger status = [resp isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)resp).statusCode : 0;
        // S3 出错返回 HTTP 状态和 XML，不是 RestResult，只看 HTTP 状态。
        if (error || status < 200 || status >= 300) {
            [self partFailed:n attempt:attempt code:(int)(status ?: -500) message:error.localizedDescription ?: @"分片上传失败" terminal:NO];
            return;
        }
        self->_doneBytes += size;
        self->_active--;
        [self reportProgress:NO];
        [self pump];
    }];
    [task resume];
}

- (void)partFailed:(NSInteger)n attempt:(NSInteger)attempt code:(int)code message:(NSString *)message terminal:(BOOL)terminal {
    if (_finished) return;
    if (!terminal && attempt < 2) {
        NSLog(@"[Multipart] 第 %ld 片失败 code=%d，第 %ld 次重试", (long)n, code, (long)attempt + 1);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * (1 << attempt) * NSEC_PER_SEC)), _queue, ^{
            [self uploadPart:n attempt:attempt + 1];
        });
        return;
    }
    // 任务本身已失效时丢掉记录；普通网络失败保留，下次重发同一文件从已传分片继续。
    if (terminal) [self removeSavedSession];
    [self failWithCode:code message:message];
}

// 响应丢失后再次 complete 会返回同一个下载地址，所以网络失败可以直接重试。
- (void)complete:(NSInteger)attempt {
    if (_finished) return;
    _active = 1; // 防止 pump 重复进入
    [self api:@"complete" body:@{@"sessionToken": _token} completion:^(long long code, id result, NSString *message) {
        NSString *url = [result isKindOfClass:[NSDictionary class]] ? QXQMPString(result[@"requestUrl"]) : nil;
        if (code == 0 && url.length) {
            [self removeSavedSession];
            [self finishWithURL:url];
            return;
        }
        if ((code < 0 || code == 502) && attempt < 2) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(NSEC_PER_SEC * (attempt + 1))), self->_queue, ^{
                [self complete:attempt + 1];
            });
            return;
        }
        // 409：缺片或大小不符，这个任务不能再用。
        if (code == 409 || code == 403 || code == 404) [self removeSavedSession];
        [self failWithCode:(int)code message:message ?: @"合并文件失败"];
    }];
}

- (void)finishWithURL:(NSString *)url {
    if (_finished) return;
    _finished = YES;
    [_session finishTasksAndInvalidate];
    long long total = _total;
    void (^progress)(long, long) = _progress;
    void (^success)(NSString *) = _success;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (progress) progress((long)total, (long)total);
        if (success) success(url);
    });
}

- (void)failWithCode:(int)code message:(NSString *)message {
    if (_finished) return;
    _finished = YES;
    [_session invalidateAndCancel];
    void (^fail)(int, NSString *) = _fail;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (fail) fail(code, message ?: @"上传失败");
    });
}

- (void)fallback {
    if (_finished) return;
    _finished = YES;
    [_session invalidateAndCancel];
    void (^fallback)(void) = _fallback;
    dispatch_async(dispatch_get_main_queue(), ^{ if (fallback) fallback(); });
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didSendBodyData:(int64_t)bytesSent
    totalBytesSent:(int64_t)totalBytesSent totalBytesExpectedToSend:(int64_t)totalBytesExpectedToSend {
    _inflight[@(task.taskIdentifier)] = @(totalBytesSent);
    [self reportProgress:NO];
}

// 已完成分片 + 进行中分片已发送字节；最多每 0.2 秒回调一次。
- (void)reportProgress:(BOOL)force {
    if (!_progress || _finished) return;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (!force && now - _lastReport < 0.2) return;
    _lastReport = now;
    long long sent = _doneBytes;
    for (NSNumber *v in _inflight.allValues) sent += v.longLongValue;
    sent = MIN(sent, _total);
    long long total = _total;
    void (^progress)(long, long) = _progress;
    dispatch_async(dispatch_get_main_queue(), ^{ progress((long)sent, (long)total); });
}

// 每片单独读进内存（最多 8 MiB），不把整个文件读进来。
- (NSData *)chunkForPart:(NSInteger)n {
    long long offset = (long long)(n - 1) * _partSize;
    long long size = [self sizeOfPart:n];
    if (_data) {
        if (offset + size > (long long)_data.length) return nil;
        return [_data subdataWithRange:NSMakeRange((NSUInteger)offset, (NSUInteger)size)];
    }
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingFromURL:_fileURL error:nil];
    if (!handle) return nil;
    NSData *chunk = nil;
    @try {
        [handle seekToFileOffset:(unsigned long long)offset];
        chunk = [handle readDataOfLength:(NSUInteger)size];
    } @catch (NSException *e) {
        chunk = nil;
    }
    [handle closeFile];
    return chunk;
}

#pragma mark 续传记录（UserDefaults，按文件路径+大小+修改时间；24 小时任务有效期）
- (NSDictionary *)savedSession {
    if (!_identity) return nil;
    NSDictionary *all = [[NSUserDefaults standardUserDefaults] dictionaryForKey:QXQMultipartSessionsKey];
    NSDictionary *s = all[_identity];
    if (![s isKindOfClass:[NSDictionary class]]) return nil;
    BOOL expired = QXQMPInt(s[@"expiresAt"]) <= (long long)[[NSDate date] timeIntervalSince1970] + 600;
    if (expired || ![s[@"base"] isEqual:_base] || QXQMPString(s[@"sessionToken"]).length == 0) {
        [self removeSavedSession];
        return nil;
    }
    return s;
}

- (void)saveSession:(NSDictionary *)s {
    if (!_identity) return;
    @synchronized ([FootChatMultipartUploader class]) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSMutableDictionary *all = [[defaults dictionaryForKey:QXQMultipartSessionsKey] mutableCopy] ?: [NSMutableDictionary dictionary];
        long long now = (long long)[[NSDate date] timeIntervalSince1970];
        for (NSString *key in all.allKeys) { // 顺手清掉过期记录
            NSDictionary *old = all[key];
            if (![old isKindOfClass:[NSDictionary class]] || QXQMPInt(old[@"expiresAt"]) <= now) [all removeObjectForKey:key];
        }
        // 只存续传需要的字段，不存分片签名地址。
        all[_identity] = @{@"sessionToken": QXQMPString(s[@"sessionToken"]) ?: @"",
                           @"fileSize": @(QXQMPInt(s[@"fileSize"])),
                           @"partSize": @(QXQMPInt(s[@"partSize"])),
                           @"partCount": @(QXQMPInt(s[@"partCount"])),
                           @"concurrency": @(QXQMPInt(s[@"concurrency"])),
                           @"expiresAt": @(QXQMPInt(s[@"expiresAt"])),
                           @"base": _base ?: @""};
        [defaults setObject:all forKey:QXQMultipartSessionsKey];
    }
}

- (void)removeSavedSession {
    if (!_identity) return;
    @synchronized ([FootChatMultipartUploader class]) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSMutableDictionary *all = [[defaults dictionaryForKey:QXQMultipartSessionsKey] mutableCopy];
        if (!all[_identity]) return;
        [all removeObjectForKey:_identity];
        [defaults setObject:all forKey:QXQMultipartSessionsKey];
    }
}

#pragma mark 接口请求：登录头与旧上传接口相同；业务错误多为 HTTP 200，读 code。completion 在 _queue 上执行。
// code：0 成功；业务码原样返回；网络/解析失败为负数。
- (void)api:(NSString *)op body:(NSDictionary *)body completion:(void(^)(long long code, id result, NSString *message))completion {
    NSURL *url = [NSURL URLWithString:[_base stringByAppendingFormat:@"/uploads/multipart/%@", op]];
    NSData *json = url ? [NSJSONSerialization dataWithJSONObject:body options:0 error:nil] : nil;
    if (!json) {
        dispatch_async(_queue, ^{ completion(-1, nil, @"上传地址无效"); });
        return;
    }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    req.HTTPBody = json;
    req.timeoutInterval = 30;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:[FootChatSocketService sharedInstance].getClientId forHTTPHeaderField:@"x-device-id"];
    NSString *token = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedToken"];
    if (token.length > 0) [req setValue:token forHTTPHeaderField:@"x-auth-token"];
    dispatch_queue_t queue = _queue;
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
        long long code = -1;
        id result = nil;
        NSString *message = error.localizedDescription;
        NSDictionary *dict = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if (!error && [dict isKindOfClass:[NSDictionary class]] && dict[@"code"]) {
            code = QXQMPInt(dict[@"code"]);
            result = dict[@"result"];
            message = QXQMPString(dict[@"message"]);
        } else if (!error) {
            NSInteger status = [resp isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)resp).statusCode : 0;
            code = status == 404 ? 404 : -2;
            message = @"返回数据无效";
        }
        dispatch_async(queue, ^{ completion(code, result, message); });
    }] resume];
}

@end

@implementation FootChatClientService

+ (instancetype)sharedFootChatService {
    static FootChatClientService *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s=[FootChatClientService new]; });
    return s;
}

- (instancetype)init {
    if (self=[super init]) {
//        _net=[FootChatSocketService sharedInstance];
//        _store=[NSMutableArray array];
//        _onlineCache=[NSCache new];
//        [_net addReceiveMessageFilter:self];
    }
    return self;
}

#pragma mark - Send
- (NSURL *)appServerURLForPath:(NSString *)path {
    NSString *address = self.appServerAddress;
    NSURL *baseURL = address.length ? [NSURL URLWithString:address] : nil;
    if (baseURL.host.length == 0 ||
        !([baseURL.scheme isEqualToString:@"https"] || [baseURL.scheme isEqualToString:@"http"])) {
        return nil;
    }
    return [NSURL URLWithString:[address stringByAppendingString:path]];
}

- (void)sendPrivateText:(NSString *)text to:(NSString *)userId {
//    FootChatConversation *c=[FootChatConversation new]; c.type=FootChatConversationTypeSingle; c.target=userId;
//    FootChatMessage *m=[FootChatMessage new]; m.conversation=c; m.content=text; m.from=_net.userId;
//    [_net sendJSON:[m toJSON]];
//    [self cacheLocal:m];
    
}

- (void)sendGroupText:(NSString *)text toGroup:(NSString *)groupId {
//    FootChatConversation *c=[FootChatConversation new]; c.type=FootChatConversationTypeGroup; c.target=groupId;
//    FootChatMessage *m=[FootChatMessage new]; m.conversation=c; m.content=text; m.from=_net.userId;
//    [_net sendJSON:[m toJSON]];
//    [self cacheLocal:m];
}

//通知发送
- (void)sendNotifyMessage:(NSDictionary *)params
                  success:(void(^)(NSDictionary *responseDict))successBlock
                  failure:(void(^)(NSError *error))errorBlock {
    [self postRequestWithPath:@"/sendNotifyMessage" data:params success:successBlock failure:errorBlock];
}

- (void)postRequestWithPath:(NSString *)path
                       data:(NSDictionary *)data
                    success:(void(^)(NSDictionary *responseDict))successBlock
                    failure:(void(^)(NSError *error))errorBlock {
    
    // 拼接 URL
    NSURL *url = [self appServerURLForPath:path];
    if (!url) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (errorBlock) errorBlock([NSError errorWithDomain:@"FootChatClientService" code:-1
                userInfo:@{NSLocalizedDescriptionKey: @"消息服务器地址未配置"}]);
        });
        return;
    }
    
    // 创建 request
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = @"POST";
    
    // 设置请求头
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [request setValue:[FootChatSocketService sharedInstance].getClientId
   forHTTPHeaderField:@"x-device-id"];
    NSString *token = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedToken"];
    if (token) {
        [request setValue:token forHTTPHeaderField:@"x-auth-token"];
    }
    
    // 设置请求体 (JSON)
    if (data) {
        NSError *jsonError = nil;
        NSData *jsonData = [NSJSONSerialization dataWithJSONObject:data options:0 error:&jsonError];
        if (!jsonError) {
            request.HTTPBody = jsonData;
        } else {
            if (errorBlock) {
                errorBlock(jsonError);
            }
            return;
        }
    }
    
    // 创建 session
    NSURLSession *session = [NSURLSession sharedSession];
    
    // 发起请求
    NSURLSessionDataTask *task = [session dataTaskWithRequest:request
                                            completionHandler:^(NSData * _Nullable responseData,
                                                                NSURLResponse * _Nullable response,
                                                                NSError * _Nullable error) {
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (errorBlock) {
                    errorBlock(error);
                }
            });
            return;
        }
        
        if (responseData) {
            NSError *jsonError = nil;
            NSDictionary *jsonDict = [NSJSONSerialization JSONObjectWithData:responseData
                                                                     options:0
                                                                       error:&jsonError];
            // 2026-11-11 回包顶层不是字典（数组、字符串等）时，调用方按字典取值会崩。按解析失败处理走失败回调，
            // 不能交 nil 给成功回调（发消息会把 code 为空当成发送成功）。
            if (!jsonError && ![jsonDict isKindOfClass:[NSDictionary class]]) {
                jsonError = [NSError errorWithDomain:@"FootChatClientService" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"返回数据格式错误"}];
                jsonDict = nil;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                if (jsonError) {
                    if (errorBlock) {
                        errorBlock(jsonError);
                    }
                } else {
                    if (successBlock) {
                        NSLog(@"url: %@\n params: %@",request.URL.absoluteString, data);
                        successBlock(jsonDict);
                    }
                }
            });
        }
    }];
    
    [task resume];
}

//文件上传
- (void)uploadFile:(NSString *)fileName
       data:(NSData *)data
          mimeType:(NSString *)mimeType
           success:(void(^)(NSString *remoteUrl))successBlock
          progress:(void(^)(long uploaded, long total))progressBlock
       fail:(void(^)(int error_code, NSString *message))errorBlock {
    [self uploadFile:fileName data:data fileURL:nil totalBytes:(long long)data.length mimeType:mimeType success:successBlock progress:progressBlock fail:errorBlock];
}

// 2026-11-11 从文件上传：uploadTaskWithRequest:fromFile: 由系统从磁盘流式读取，内存不随文件大小上涨。
- (void)uploadFile:(NSString *)fileName
          filePath:(NSString *)filePath
          mimeType:(NSString *)mimeType
           success:(void(^)(NSString *remoteUrl))successBlock
          progress:(void(^)(long uploaded, long total))progressBlock
       fail:(void(^)(int error_code, NSString *message))errorBlock {
    NSDictionary *attrs = filePath.length > 0 ? [[NSFileManager defaultManager] attributesOfItemAtPath:filePath error:nil] : nil;
    if (!attrs) {
        dispatch_async(dispatch_get_main_queue(), ^{
     if (errorBlock) errorBlock(-5, @"文件读取失败");
        });
        return;
    }
    [self uploadFile:fileName data:nil fileURL:[NSURL fileURLWithPath:filePath] totalBytes:(long long)[attrs fileSize] mimeType:mimeType success:successBlock progress:progressBlock fail:errorBlock];
}

// data 与 fileURL 二选一；fileURL 非空时从文件上传。
// 2026-12-03 超过 8 MiB 先走分片上传；分片接口不可用（init 失败）时退回下面的旧流程。
// 2026-12-08 与 Mac 一致：所有大小都走分片（小文件就是 1 片），存到 files/multipart/，下载 302 到 CloudFront。
// 旧接口上传的文件只能 Java 代理下载，用不上 CDN。正式服未部署分片接口时仍退回旧流程。
- (void)uploadFile:(NSString *)fileName
       data:(NSData *)data
    fileURL:(NSURL *)fileURL
        totalBytes:(long long)totalBytes
          mimeType:(NSString *)mimeType
    success:(void(^)(NSString *remoteUrl))successBlock
   progress:(void(^)(long uploaded, long total))progressBlock
fail:(void(^)(int error_code, NSString *message))errorBlock {
    NSString *base = self.appServerAddress;
    BOOL hasSource = fileURL != nil || data.length > 0;
    if (totalBytes > 0 && hasSource && [self appServerURLForPath:@"/uploads/multipart/init"] &&
        [FootChatMultipartUploader isAvailableForBase:base]) {
        FootChatMultipartUploader *uploader = [[FootChatMultipartUploader alloc] initWithBase:base fileName:fileName data:data
                                                                                    fileURL:fileURL totalBytes:totalBytes];
        [uploader startWithProgress:progressBlock success:successBlock fail:errorBlock fallback:^{
            [self legacyUploadFile:fileName data:data fileURL:fileURL totalBytes:totalBytes mimeType:mimeType
                           success:successBlock progress:progressBlock fail:errorBlock];
        }];
        return;
    }
    [self legacyUploadFile:fileName data:data fileURL:fileURL totalBytes:totalBytes mimeType:mimeType
                   success:successBlock progress:progressBlock fail:errorBlock];
}

// 旧流程：/generateUploadFile/json 申请地址后一次 PUT 整个文件。
- (void)legacyUploadFile:(NSString *)fileName
       data:(NSData *)data
    fileURL:(NSURL *)fileURL
        totalBytes:(long long)totalBytes
          mimeType:(NSString *)mimeType
    success:(void(^)(NSString *remoteUrl))successBlock
   progress:(void(^)(long uploaded, long total))progressBlock
fail:(void(^)(int error_code, NSString *message))errorBlock {
    
    // 1. 生成上传地址
    NSURL *url = [self appServerURLForPath:@"/generateUploadFile/json"];
    if (!url) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (errorBlock) errorBlock(-1, @"消息服务器地址未配置");
        });
        return;
    }

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = @"POST";
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    // 申请上传地址与发送消息使用相同鉴权；不要将登录令牌传给后续的存储 PUT 地址。
    [request setValue:[FootChatSocketService sharedInstance].getClientId forHTTPHeaderField:@"x-device-id"];
    NSString *token = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedToken"];
    if (token.length > 0) {
        [request setValue:token forHTTPHeaderField:@"x-auth-token"];
    }
    
    NSDictionary *param = @{@"fileName": fileName ?: @""};
    NSData *body = [NSJSONSerialization dataWithJSONObject:param options:0 error:nil];
    request.HTTPBody = body;
    
    NSURLSession *session = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration defaultSessionConfiguration]];
    
    NSURLSessionDataTask *task = [session dataTaskWithRequest:request
                                           completionHandler:^(NSData * _Nullable dataResp,
                                                               NSURLResponse * _Nullable response,
                                                               NSError * _Nullable error) {
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (errorBlock) errorBlock(-1, error.localizedDescription);
            });
            return;
        }
        
        NSDictionary *dict = [NSJSONSerialization JSONObjectWithData:dataResp options:0 error:nil];
        if (![dict isKindOfClass:[NSDictionary class]]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (errorBlock) errorBlock(-2, @"返回数据无效");
            });
            return;
        }
        
        if ([dict[@"code"] intValue] != 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (errorBlock) errorBlock([dict[@"code"] intValue], dict[@"message"] ?: @"生成上传地址失败");
            });
            return;
        }
        
        // 2026-11-11 result 为 null 或字符串时下标取值会崩。
        id uploadResult = dict[@"result"];
        NSDictionary *result = [uploadResult isKindOfClass:[NSDictionary class]] ? uploadResult : nil;
        NSString *uploadUrl = result[@"uploadUrl"];
        NSString *remoteUrl = result[@"requestUrl"];
        
        if(uploadUrl.length == 0 || remoteUrl.length == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (errorBlock) errorBlock(-3, @"uploadUrl 或 remoteUrl 无效");
            });
            return;
        }
        
        // 2. 上传文件
        NSMutableURLRequest *uploadRequest = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:uploadUrl]];
        uploadRequest.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        [uploadRequest setHTTPMethod:@"PUT"];
//        [uploadRequest setValue:@"application/octet-stream" forHTTPHeaderField:@"Content-Type"];
//        [uploadRequest setValue:@"image/png" forHTTPHeaderField:@"Content-Type"];
        if (mimeType) {
            [uploadRequest setValue:mimeType forHTTPHeaderField:@"Content-Type"];
        } else {
            [uploadRequest setValue:@"application/octet-stream" forHTTPHeaderField:@"Content-Type"];
        }

        NSURLSessionConfiguration *uploadConfig = [NSURLSessionConfiguration defaultSessionConfiguration];
        FootChatUploadProgressDelegate *progressDelegate = [[FootChatUploadProgressDelegate alloc] init];
        progressDelegate.progressBlock = progressBlock;
        progressDelegate.fallbackTotalBytes = (long)totalBytes;
        __block NSURLSession *uploadSession = [NSURLSession sessionWithConfiguration:uploadConfig
                                                                            delegate:progressDelegate
                                                                       delegateQueue:[NSOperationQueue mainQueue]];

        void (^uploadCompletion)(NSData * _Nullable, NSURLResponse * _Nullable, NSError * _Nullable) = ^(NSData * _Nullable respData, NSURLResponse * _Nullable resp, NSError * _Nullable uploadError) {
            if(uploadError) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (errorBlock) errorBlock(-500, uploadError.localizedDescription);
                    [uploadSession finishTasksAndInvalidate];
                    uploadSession = nil;
                });
                return;
            }
            
            NSInteger statusCode = ((NSHTTPURLResponse *)resp).statusCode;
            if(statusCode != 200) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (errorBlock) errorBlock((int)statusCode, @"上传失败");
                    [uploadSession finishTasksAndInvalidate];
                    uploadSession = nil;
                });
                return;
            }
            
            dispatch_async(dispatch_get_main_queue(), ^{
                if (progressBlock) progressBlock((long)totalBytes, (long)totalBytes);
                if(successBlock) successBlock(remoteUrl);
                [uploadSession finishTasksAndInvalidate];
                uploadSession = nil;
            });
        };
 NSURLSessionUploadTask *uploadTask = fileURL
     ? [uploadSession uploadTaskWithRequest:uploadRequest fromFile:fileURL completionHandler:uploadCompletion]
     : [uploadSession uploadTaskWithRequest:uploadRequest fromData:(data ?: [NSData data]) completionHandler:uploadCompletion];
        [uploadTask resume];
    }];
    
    [task resume];
}


@end
