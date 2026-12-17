//
//  QXQShareDataSynchronizer.h
//  QXQ
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Prepares the app-group data consumed by the share extension.
@interface QXQShareDataSynchronizer : NSObject
- (void)synchronizeForShareExtension;
@end

NS_ASSUME_NONNULL_END
