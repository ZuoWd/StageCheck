#import "QXQCommunityService.h"

@implementation QXQCommunityEnvironment

static id<QXQCommunityService> _service;

+ (void)setService:(id<QXQCommunityService>)service {
    @synchronized (self) {
        _service = service;
    }
}

+ (id<QXQCommunityService>)service {
    @synchronized (self) {
        return _service;
    }
}

@end
