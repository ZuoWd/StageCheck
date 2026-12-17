#import "QXQContactsService.h"

@implementation QXQContactsEnvironment

static id<QXQContactsService> _service;

+ (void)setService:(id<QXQContactsService>)service {
    @synchronized (self) {
        _service = service;
    }
}

+ (id<QXQContactsService>)service {
    @synchronized (self) {
        return _service;
    }
}

@end
