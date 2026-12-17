//
//  FootChatForwardTagVC.h
//  WildFireChat
//
//  Created by OpenAI on 2026/04/02.
//

#import <UIKit/UIKit.h>
#import <WFChatUIKit/WFChatUIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface FootChatForwardTagVC : UIViewController

@property (nonatomic, strong) FootChatMessage *message;
@property (nonatomic, strong) NSArray<FootChatMessage *> *messages;

@end

NS_ASSUME_NONNULL_END
