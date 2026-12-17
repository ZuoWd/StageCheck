//
//  WDCARCustomFaceBoard.m
//  WFChatUIKit
//
//  Created by wtb on 2025/5/16.
//  Copyright © 2025 Tom Lee. All rights reserved.
//

#import "WDCARCustomFaceBoard.h"
#import "WDCARStickerItem.h"
#import <SDWebImage/UIImageView+WebCache.h>
#import <SDWebImage/SDAnimatedImageView.h>
#import "WDCARFaceButton.h"
#import <WFChatClient/WFCChatClient.h>
#import "WDCAREmojiCustomCell.h"
#import <WFChatUIKit/UIColor+YH.h>

@interface WDCARCustomFaceBoard() <UICollectionViewDataSource, UICollectionViewDelegate, UICollectionViewDelegateFlowLayout, UIScrollViewDelegate>

@property(nonatomic, strong)UICollectionView *collectionView;
@property(nonatomic, strong)NSMutableDictionary<NSString *, WDCARStickerItem *> *stickers;
@property(nonatomic, strong)NSArray<NSString *> *emojiStrings;
@property CGFloat numberOfItemsPerRow;

@property int type; //0:表情 1:添加 2:宠物 3:旗帜 4:足球 5:GIF
@property NSString *keyType;
@end

@implementation WDCARCustomFaceBoard

+ (NSString *)emojiPlistNameForType:(int)type {
    if (type == 2) {
        return @"PetEmoj.plist";
    }
    if (type == 3) {
        return @"FlagEmoj.plist";
    }
    return nil;
}

- (instancetype)initWithFrame:(CGRect)frame type:(int)type
{
    self = [super initWithFrame:frame];
    if (self) {
        self.type = type;
        NSString *key = @"宠物.png";
        if (self.type == 3) {
            key = @"旗帜.png";
        } else if (self.type == 4) {
            key = @"足球.png";
        } else if (self.type == 5) {
            key = @"GIF.png";
        }
        self.keyType = key;
        [self loadStickers];

        self.backgroundColor = [UIColor colorWithHexString:@"#FBFBFB"];
        [self addSubview:self.collectionView];
    }
    return self;
}

- (BOOL)usesEmojiStringMode {
    return self.type == 2 || self.type == 3;
}

- (NSArray<NSString *> *)configuredEmojiStrings {
    NSString *plistName = [WDCARCustomFaceBoard emojiPlistNameForType:self.type];
    if (!plistName.length) {
        return @[];
    }
    NSString *plistPath = [[[NSBundle bundleForClass:[self class]] resourcePath] stringByAppendingPathComponent:plistName];
    NSArray<NSString *> *emojiStrings = [NSArray arrayWithContentsOfFile:plistPath];
    return [emojiStrings isKindOfClass:[NSArray class]] ? emojiStrings : @[];
}


+ (NSString *)getStickerCachePath {
    NSArray * LibraryPaths = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES);
    return [[LibraryPaths objectAtIndex:0] stringByAppendingFormat:@"/Caches/Patch/"];
}

+ (NSString *)getStickerBundleName {
    NSString * bundleName = @"Stickers.bundle";
    return bundleName;
}

+ (void)load {
    [WDCARCustomFaceBoard initStickers];
}

static NSString *const kStickerCacheSyncedVersionKey = @"QXQStickerCacheSyncedVersion";

+ (void)initStickers {
    NSString * bundleName = [WDCARCustomFaceBoard getStickerBundleName];
    NSError * err = nil;
    NSFileManager * defaultManager = [NSFileManager defaultManager];
    
    NSString * cacheBundleDir = [WDCARCustomFaceBoard getStickerCachePath];
    NSLog(@"缓存资源目录: %@", cacheBundleDir);
    
    if (![defaultManager fileExistsAtPath:cacheBundleDir]) {
        [defaultManager createDirectoryAtPath:cacheBundleDir withIntermediateDirectories:YES attributes:nil error: &err];
        
        if(err){
            NSLog(@"初始化目录出错:%@", err);
            return;
        }
    }
    NSString * defaultBundlePath = [[NSBundle bundleForClass:[self class]].resourcePath stringByAppendingPathComponent: bundleName];
    
    NSString * cacheBundlePath = [cacheBundleDir stringByAppendingPathComponent:bundleName];
    if (![defaultManager fileExistsAtPath:cacheBundlePath]) {
        [defaultManager copyItemAtPath: defaultBundlePath toPath:cacheBundlePath error: &err];
        if(err){
            NSLog(@"复制初始资源文件出错:%@", err);
        }
        [self markStickerCacheSynced];
        return;
    }
    // 2026-12-03 原来缓存只在第一次拷贝，之后安装包里的表情更新了（如 GIF 压缩），老用户手机上的缓存一直是旧的。
    // 每个 App 版本检查一次：大小不同的文件用安装包里的替换，新增的补上。不整体删除缓存目录，
    // 因为已发出的表情消息 localPath 指向这里（密聊表情没有下载地址，删了就显示不出来）。
    if (![[[NSUserDefaults standardUserDefaults] stringForKey:kStickerCacheSyncedVersionKey] isEqualToString:[self stickerSyncVersion]]) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            [self syncStickerCacheFrom:defaultBundlePath to:cacheBundlePath];
        });
    }
}


+ (NSString *)stickerSyncVersion {
    NSDictionary *info = [NSBundle mainBundle].infoDictionary;
    return [NSString stringWithFormat:@"%@(%@)", info[@"CFBundleShortVersionString"] ?: @"", info[@"CFBundleVersion"] ?: @""];
}

+ (void)markStickerCacheSynced {
    [[NSUserDefaults standardUserDefaults] setObject:[self stickerSyncVersion] forKey:kStickerCacheSyncedVersionKey];
}

+ (void)syncStickerCacheFrom:(NSString *)bundlePath to:(NSString *)cachePath {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDirectoryEnumerator *it = [fm enumeratorAtPath:bundlePath];
    NSUInteger replaced = 0, failed = 0;
    for (NSString *rel in it) {
        NSString *src = [bundlePath stringByAppendingPathComponent:rel];
        NSString *dst = [cachePath stringByAppendingPathComponent:rel];
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:src isDirectory:&isDir]) continue;
        if (isDir) {
            [fm createDirectoryAtPath:dst withIntermediateDirectories:YES attributes:nil error:nil];
            continue;
        }
        unsigned long long srcSize = [[fm attributesOfItemAtPath:src error:nil] fileSize];
        NSDictionary *dstAttrs = [fm attributesOfItemAtPath:dst error:nil];
        if (dstAttrs && dstAttrs.fileSize == srcSize) continue;
        // 先拷到临时文件再原子替换：表情面板正在读时，读到的不是旧文件就是新文件，不会是半个。
        NSString *tmp = [dst stringByAppendingString:@".tmp"];
        [fm removeItemAtPath:tmp error:nil];
        NSError *error = nil;
        BOOL ok = [fm copyItemAtPath:src toPath:tmp error:&error];
        if (ok) {
            if (dstAttrs) {
                ok = [fm replaceItemAtURL:[NSURL fileURLWithPath:dst] withItemAtURL:[NSURL fileURLWithPath:tmp]
                           backupItemName:nil options:0 resultingItemURL:nil error:&error];
            } else {
                ok = [fm moveItemAtPath:tmp toPath:dst error:&error];
            }
        }
        if (ok) replaced++;
        else { failed++; [fm removeItemAtPath:tmp error:nil]; }
    }
    NSLog(@"[Sticker] 缓存同步完成，替换 %lu 个，失败 %lu 个", (unsigned long)replaced, (unsigned long)failed);
    if (failed == 0) [self markStickerCacheSynced]; // 有失败就下次启动再试
}

- (void)loadStickers {
    if ([self usesEmojiStringMode]) {
        self.emojiStrings = [self configuredEmojiStrings];
        return;
    }

    self.stickers = [[NSMutableDictionary alloc] init];
    
    NSString *stickerPath = [[WDCARCustomFaceBoard getStickerCachePath] stringByAppendingPathComponent:[WDCARCustomFaceBoard getStickerBundleName]];
    
    NSError * err = nil;
    NSFileManager * defaultManager = [NSFileManager defaultManager];
    NSArray *paths = [defaultManager contentsOfDirectoryAtPath:stickerPath error:&err];
    if (err != nil) {
        NSLog(@"error:%@", err);
        return;
    }
    
    for (NSString *file in paths) {
        BOOL isDir = false;
        NSString *absfile = [stickerPath stringByAppendingPathComponent:file];
        if ([defaultManager fileExistsAtPath:absfile isDirectory:&isDir]) {
            if (!isDir) {
                WDCARStickerItem *item = [[WDCARStickerItem alloc] init];
                item.key = file;
                item.tabIcon = absfile;
                item.stickerPaths = [[NSMutableArray alloc] init];
                NSString *name = [[file lastPathComponent] stringByDeletingPathExtension];
                NSString *stickerSubPath = [stickerPath stringByAppendingPathComponent:name];
                if ([defaultManager fileExistsAtPath:stickerSubPath isDirectory:&isDir]) {
                    if (isDir) {
                        NSArray *paths = [[defaultManager contentsOfDirectoryAtPath:stickerSubPath error:&err] sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
                        if (err != nil) {
                            NSLog(@"error:%@", err);
                            return;
                        }
                        for (NSString *p in paths) {
                            NSString *stickerabsfile = [stickerSubPath stringByAppendingPathComponent:p];
                            if ([defaultManager fileExistsAtPath:stickerabsfile isDirectory:&isDir]) {
                                if (!isDir) {
                                    [item.stickerPaths addObject:stickerabsfile];
                                }
                            }
                        }
                    }
                }
                self.stickers[item.key] = item;
            } else {
                NSLog(@"is dir %@", absfile);
            }
        }
    }
}


- (UICollectionView *)collectionView {
    if (!_collectionView) {
        UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
        layout.scrollDirection = UICollectionViewScrollDirectionVertical;
        
        CGFloat numberOfItemsPerRow = 8.0;
        if (self.type == 4 || self.type == 5) {
            numberOfItemsPerRow = 4;
        }
        self.numberOfItemsPerRow = numberOfItemsPerRow;
        CGFloat spacing = 4.0;
        CGFloat totalSpacing = spacing * (numberOfItemsPerRow - 1);

        CGFloat screenWidth = [UIScreen mainScreen].bounds.size.width;
        CGFloat itemWidth = (screenWidth - totalSpacing) / numberOfItemsPerRow;

        // 设置 item 大小（宽高一致，正方形）
        layout.itemSize = CGSizeMake(itemWidth, itemWidth);

        // 设置间距
        layout.minimumInteritemSpacing = spacing;
        layout.minimumLineSpacing = spacing;
                
        _collectionView = [[UICollectionView alloc] initWithFrame:self.bounds collectionViewLayout:layout];
        _collectionView.delegate = self;
        _collectionView.dataSource = self;
        _collectionView.showsVerticalScrollIndicator = NO;
        [_collectionView registerClass:[WDCAREmojiCustomCell class] forCellWithReuseIdentifier:@"WDCAREmojiCustomCell"];
    }
    return _collectionView;
}


- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)collectionView {
    return 1;
}

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    if ([self usesEmojiStringMode]) {
        return self.emojiStrings.count;
    }
    return self.stickers[self.keyType].stickerPaths.count;
}


- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    WDCAREmojiCustomCell * cell = (WDCAREmojiCustomCell *)[collectionView dequeueReusableCellWithReuseIdentifier:@"WDCAREmojiCustomCell" forIndexPath:indexPath];

    cell.emojBtn.buttonIndex = indexPath.row;
    cell.emojBtn.frame = cell.bounds;
    [cell.emojBtn setImage:nil forState:UIControlStateNormal];
    [cell.emojBtn setTitle:nil forState:UIControlStateNormal];
    cell.gifImageView.hidden = YES;
    cell.gifImageView.image = nil;
    cell.emojBtn.imageView.contentMode = UIViewContentModeScaleAspectFit;
    cell.emojBtn.titleLabel.font = [UIFont systemFontOfSize:(self.type == 3 ? 28.0 : 30.0)];
    [cell.emojBtn removeTarget:self action:@selector(onTapSticker:) forControlEvents:UIControlEventTouchUpInside];
    [cell.emojBtn addTarget:self
                   action:@selector(onTapSticker:)
         forControlEvents:UIControlEventTouchUpInside];

    if ([self usesEmojiStringMode]) {
        [cell.emojBtn setTitle:self.emojiStrings[indexPath.row] forState:UIControlStateNormal];
        [cell.emojBtn setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    } else {
        NSArray *paths = self.stickers[self.keyType].stickerPaths;
        if ([[paths[indexPath.row] pathExtension] isEqualToString:@"gif"]) {
            cell.gifImageView.hidden = NO;
            [cell.gifImageView sd_setImageWithURL:[NSURL fileURLWithPath:paths[indexPath.row]]];
        } else {
            [cell.emojBtn setImage:[UIImage imageWithContentsOfFile:paths[indexPath.row]] forState:UIControlStateNormal];
        }
    }
    return cell;
}

- (void)onTapSticker:(WDCARFaceButton *)sender {
    if ([self usesEmojiStringMode]) {
        if ([self.delegate respondsToSelector:@selector(didSelectedEmojiString:)]) {
            [self.delegate didSelectedEmojiString:self.emojiStrings[sender.buttonIndex]];
        }
        return;
    }
    NSString *selectSticker = self.stickers[self.keyType].stickerPaths[sender.buttonIndex];
    if ([self.delegate respondsToSelector:@selector(didSelectedSticker:)]) {
        [self.delegate didSelectedSticker:selectSticker];
    }
}
@end
