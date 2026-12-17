//
//  FootChatContactIconCVCell.m
//  QXQ
//
//  Created by Loooooo on 10/13/23.
//

#import "FootChatContactIconCVCell.h"

@interface FootChatContactIconCVCell ()



@end
@implementation FootChatContactIconCVCell

- (void)awakeFromNib {
    [super awakeFromNib];
    ViewRadius(_eubnxowIconView, 20.0);
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.eubnxowIconView sd_cancelCurrentImageLoad];
    self.eubnxowIconView.image = nil;
}

@end
