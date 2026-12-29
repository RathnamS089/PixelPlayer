// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <AVFoundation/AVFoundation.h>

static UIColor *rgb(unsigned c) {
    return [UIColor colorWithRed:(c >> 16)/255.0 green:((c >> 8)&255)/255.0 blue:(c&255)/255.0 alpha:1];
}
static NSString *clockText(NSTimeInterval seconds) {
    return [NSString stringWithFormat:@"%d:%02d", (int)seconds/60, (int)seconds%60];
}

@interface Sleeve : UIView {
    UIImage *cover;
    AVURLAsset *coverAsset;
}
- (void)loadCoverForPath:(NSString *)path;
@end
@implementation Sleeve
- (void)loadCoverForPath:(NSString *)path {
    cover = nil;
    coverAsset = nil;
    [self setNeedsDisplay];
    if (!path) return;

    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
    coverAsset = asset;
    [asset loadValuesAsynchronouslyForKeys:@[@"commonMetadata"] completionHandler:^{
        UIImage *image = nil;
        if ([asset statusOfValueForKey:@"commonMetadata" error:NULL] == AVKeyValueStatusLoaded) {
            for (AVMetadataItem *item in asset.commonMetadata) {
                if ([item.commonKey isEqual:AVMetadataCommonKeyArtwork]) {
                    NSData *data = item.dataValue;
                    if (data) image = [UIImage imageWithData:data];
                    if (image) break;
                }
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (coverAsset != asset) return;
            coverAsset = nil;
            if (!image) return;
            [UIView transitionWithView:self duration:0.22
                               options:UIViewAnimationOptionTransitionCrossDissolve |
                                       UIViewAnimationOptionAllowUserInteraction
                            animations:^{
                cover = image;
                [self setNeedsDisplay];
                [self.layer displayIfNeeded];
            } completion:nil];
        });
    }];
}
- (void)drawRect:(CGRect)rect {
    if (cover && cover.size.width > 0 && cover.size.height > 0) {
        CGSize bounds = self.bounds.size;
        CGFloat scale = MAX(bounds.width/cover.size.width, bounds.height/cover.size.height);
        CGFloat width = cover.size.width*scale, height = cover.size.height*scale;
        [cover drawInRect:CGRectMake((bounds.width-width)/2,(bounds.height-height)/2,width,height)];
        return;
    }
    CGFloat side = self.bounds.size.width;
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextScaleCTM(c,side/100,side/100);
    [rgb(0x2c261a) setFill];
    UIRectFill(CGRectMake(0,0,100,100));
    [rgb(0x151715) setFill];
    CGContextFillEllipseInRect(c,CGRectMake(9,9,82,82));
    [rgb(0x535041) setStroke];
    CGContextSetLineWidth(c,0.6);
    for (CGFloat inset = 13; inset < 35; inset += 3.6) {
        CGContextStrokeEllipseInRect(c,CGRectMake(inset,inset,100-2*inset,100-2*inset));
    }
    [rgb(0xb7d0a9) setFill];
    CGContextFillEllipseInRect(c,CGRectMake(35,35,30,30));
    [rgb(0x1e271e) setFill];
    CGContextFillEllipseInRect(c,CGRectMake(47,47,6,6));
}
@end

@interface Player : UIViewController <UITableViewDataSource,UITableViewDelegate,AVAudioPlayerDelegate> {
    UITableView *list;
    UILabel *brand,*titleLabel,*detail,*elapsed,*length,*heading,*hint;
    UIButton *play,*back,*next,*repeat,*refresh,*shuffle,*openPlayer,*closePlayer;
    UIView *panel;
    Sleeve *art;
    UISlider *seek;
    NSArray *songs,*shuffleOrder;
    NSString *selected;
    AVAudioPlayer *audio;
    BOOL loop,expanded;
}
@end

@implementation Player
- (UILabel *)label:(CGFloat)size color:(unsigned)color in:(UIView *)parent {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero];
    l.backgroundColor = [UIColor clearColor];
    l.textColor = rgb(color);
    l.font = size >= 16 ? [UIFont boldSystemFontOfSize:size] : [UIFont systemFontOfSize:size];
    [parent addSubview:l];
    return l;
}
- (UIButton *)button:(NSString *)text action:(SEL)action in:(UIView *)parent {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    [b setTitle:text forState:UIControlStateNormal];
    [b setTitleColor:rgb(0xefd184) forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateHighlighted];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [parent addSubview:b];
    return b;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = rgb(0x17150d);
    brand = [self label:34 color:0xefd184 in:self.view];
    brand.text = @"Library";
    refresh = [self button:@"Rescan" action:@selector(scan) in:self.view];
    refresh.backgroundColor = rgb(0x3d3521);
    refresh.layer.cornerRadius = 18;
    heading = [self label:13 color:0x17150d in:self.view];
    heading.text = @"SONGS";
    heading.textAlignment = NSTextAlignmentCenter;
    heading.backgroundColor = rgb(0xefd184);
    heading.layer.cornerRadius = 16;
    heading.clipsToBounds = YES;
    shuffle = [self button:@"⤨  Shuffle" action:@selector(toggleShuffle) in:self.view];
    [shuffle setTitleColor:rgb(0xadd1b5) forState:UIControlStateNormal];
    shuffle.backgroundColor = rgb(0x2b4836);
    shuffle.layer.cornerRadius = 17;
    list = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    list.backgroundColor = [UIColor clearColor];
    list.separatorStyle = UITableViewCellSeparatorStyleNone;
    list.rowHeight = 56;
    list.delegate = self;
    list.dataSource = self;
    [self.view addSubview:list];
    hint = [self label:15 color:0xc2b59a in:self.view];
    hint.numberOfLines = 0;
    hint.text = @"In iTunes File Sharing, add audio to PixelPlayer, then tap Rescan.";
    panel = [[UIView alloc] initWithFrame:CGRectZero];
    panel.backgroundColor = rgb(0x4f4205);
    panel.layer.cornerRadius = 22;
    [self.view addSubview:panel];
    art = [[Sleeve alloc] initWithFrame:CGRectZero];
    art.clipsToBounds = YES;
    art.contentMode = UIViewContentModeRedraw;
    [panel addSubview:art];
    [self addSwipe:UISwipeGestureRecognizerDirectionLeft action:@selector(swipeNext:)];
    [self addSwipe:UISwipeGestureRecognizerDirectionRight action:@selector(swipePrevious:)];
    [self addSwipe:UISwipeGestureRecognizerDirectionDown action:@selector(swipeDown:)];
    detail = [self label:12 color:0xcdbb83 in:panel];
    titleLabel = [self label:15 color:0xf5dc9b in:panel];
    elapsed = [self label:12 color:0xefd184 in:panel];
    length = [self label:12 color:0xefd184 in:panel];
    length.textAlignment = NSTextAlignmentRight;
    seek = [[UISlider alloc] initWithFrame:CGRectZero];
    seek.minimumTrackTintColor = rgb(0xefd184);
    seek.maximumTrackTintColor = rgb(0x817040);
    seek.accessibilityLabel = @"Playback position";
    seek.continuous = NO;
    [seek addTarget:self action:@selector(scrub) forControlEvents:UIControlEventValueChanged];
    [panel addSubview:seek];

    openPlayer = [self button:@"" action:@selector(togglePlayer) in:panel];
    openPlayer.accessibilityLabel = @"Open Now Playing";
    closePlayer = [self button:@"⌄   Now Playing" action:@selector(togglePlayer) in:panel];
    closePlayer.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    closePlayer.accessibilityLabel = @"Close Now Playing";
    back = [self button:@"◀" action:@selector(previous) in:panel];
    back.accessibilityLabel = @"Previous track";
    play = [self button:@"▶" action:@selector(toggle) in:panel];
    [play setTitleColor:rgb(0x17150d) forState:UIControlStateNormal];
    next = [self button:@"▶" action:@selector(forward) in:panel];
    next.accessibilityLabel = @"Next track";
    repeat = [self button:@"Repeat all" action:@selector(changeLoop) in:panel];
    repeat.backgroundColor = rgb(0x292310);
    repeat.layer.cornerRadius = 17;
#if TARGET_OS_SIMULATOR
    NSString *activation = UISceneDidActivateNotification;
#else
    NSString *activation = UIApplicationDidBecomeActiveNotification;
#endif
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(active:) name:activation object:nil];
    [NSTimer scheduledTimerWithTimeInterval:0.4 target:self selector:@selector(update:) userInfo:nil repeats:YES];
    [self scan];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.view.bounds.size.width, h = self.view.bounds.size.height;
    CGFloat top = h > 700 ? 58 : 8;
    CGFloat bottom = h > 700 ? 33 : 8;
    CGFloat miniTop = h-bottom-62;
    brand.frame = CGRectMake(16,top,w-100,48);
    refresh.frame = CGRectMake(w-85,top+5,70,36);
    heading.frame = CGRectMake(16,top+55,75,32);
    shuffle.frame = CGRectMake(16,top+99,105,34);
    list.frame = CGRectMake(9,top+143,w-18,MAX(0,miniTop-top-151));
    hint.frame = CGRectMake(17,top+99,w-34,72);

    brand.hidden = refresh.hidden = heading.hidden = list.hidden = expanded;
    hint.hidden = expanded || songs.count > 0;
    shuffle.hidden = expanded || songs.count == 0;
    panel.hidden = songs.count == 0;
    openPlayer.hidden = expanded;
    closePlayer.hidden = elapsed.hidden = length.hidden = seek.hidden = repeat.hidden = !expanded;
    if (!expanded) {
        CGFloat width = w-20;
        panel.frame = CGRectMake(10,miniTop,width,62);
        panel.layer.cornerRadius = 22;
        art.frame = CGRectMake(8,10,42,42);
        art.layer.cornerRadius = 21;
        titleLabel.frame = CGRectMake(58,9,width-206,23);
        detail.frame = CGRectMake(58,32,width-206,18);
        openPlayer.frame = CGRectMake(0,0,width-143,62);
        back.frame = CGRectMake(width-138,9,44,44);
        play.frame = CGRectMake(width-94,9,44,44);
        next.frame = CGRectMake(width-50,9,44,44);
        play.backgroundColor = rgb(0xefd184);
        back.backgroundColor = next.backgroundColor = rgb(0x3a300a);
        [back setTitleColor:rgb(0xefd184) forState:UIControlStateNormal];
        [next setTitleColor:rgb(0xefd184) forState:UIControlStateNormal];
    } else {
        CGFloat side = MAX(96, MIN(w-36, h-top-bottom-233));
        CGFloat y = top+48+side;
        CGFloat controlWidth = (w-52)/3;
        panel.frame = self.view.bounds;
        panel.layer.cornerRadius = 0;
        closePlayer.frame = CGRectMake(18,top,w-36,44);
        art.frame = CGRectMake((w-side)/2,top+48,side,side);
        art.layer.cornerRadius = 15;
        titleLabel.frame = CGRectMake(18,y+10,w-36,26);
        detail.frame = CGRectMake(18,y+36,w-36,18);
        seek.frame = CGRectMake(18,y+57,w-36,31);
        elapsed.frame = CGRectMake(18,y+86,55,18);
        length.frame = CGRectMake(w-73,y+86,55,18);
        back.frame = CGRectMake(18,y+112,controlWidth,50);
        play.frame = CGRectMake(26+controlWidth,y+112,controlWidth,50);
        next.frame = CGRectMake(34+2*controlWidth,y+112,controlWidth,50);
        repeat.frame = CGRectMake((w-132)/2,y+171,132,34);
        back.backgroundColor = next.backgroundColor = rgb(0xefd184);
        play.backgroundColor = rgb(0xadd1b5);
        [back setTitleColor:rgb(0x17150d) forState:UIControlStateNormal];
        [next setTitleColor:rgb(0x17150d) forState:UIControlStateNormal];
    }
    back.layer.cornerRadius = next.layer.cornerRadius = expanded ? 25 : 22;
    play.layer.cornerRadius = expanded ? 16 : 22;
    titleLabel.font = [UIFont boldSystemFontOfSize:expanded ? 21 : 14];
}
- (void)addSwipe:(UISwipeGestureRecognizerDirection)direction action:(SEL)action {
    UISwipeGestureRecognizer *gesture = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:action];
    gesture.direction = direction;
    [art addGestureRecognizer:gesture];
}
- (void)swipeNext:(UISwipeGestureRecognizer *)gesture {
    if (expanded) [self forward];
}
- (void)swipePrevious:(UISwipeGestureRecognizer *)gesture {
    if (expanded) [self previous];
}
- (void)swipeDown:(UISwipeGestureRecognizer *)gesture {
    if (expanded) [self togglePlayer];
}
- (void)togglePlayer {
    if (!songs.count) return;
    [self.view layoutIfNeeded];
    expanded = !expanded;
    [self.view setNeedsLayout];
    [UIView animateWithDuration:0.28 delay:0
                       options:UIViewAnimationOptionCurveEaseInOut |
                               UIViewAnimationOptionBeginFromCurrentState |
                               UIViewAnimationOptionAllowUserInteraction
                    animations:^{ [self.view layoutIfNeeded]; }
                    completion:nil];
}
- (void)rebuildShuffleOrder {
    NSMutableArray *queue = [NSMutableArray arrayWithArray:songs];
    for (NSUInteger remaining = queue.count; remaining > 1; remaining--) {
        [queue exchangeObjectAtIndex:remaining-1 withObjectAtIndex:arc4random_uniform((uint32_t)remaining)];
    }
    shuffleOrder = queue;
}
- (void)toggleShuffle {
    if (shuffleOrder) {
        shuffleOrder = nil;
        [shuffle setTitle:@"⤨  Shuffle" forState:UIControlStateNormal];
    } else {
        [self rebuildShuffleOrder];
        [shuffle setTitle:@"Shuffle on" forState:UIControlStateNormal];
        if (shuffleOrder.count) [self start:shuffleOrder[0]];
    }
}
- (void)active:(NSNotification *)note {
    [self scan];
#if TARGET_OS_SIMULATOR
    if ([[NSProcessInfo processInfo].arguments containsObject:@"-LegacySmokeTest"]) {
        NSAssert(songs.count == 2, @"Use a clean test container with two silent WAV files");
        [self toggle];
        NSAssert(audio.playing, @"Failed to start playback");
        [self toggle];
        NSAssert(!audio.playing, @"Failed to pause");
        seek.value = 1;
        [self scrub];
        NSAssert(fabs(audio.currentTime - 1) < 0.1, @"Failed to seek");
        [self togglePlayer];
        NSAssert(expanded, @"Now Playing did not open");
        [self swipePrevious:nil];
        NSAssert(audio.playing && [selected isEqual:songs[1]], @"Previous failed");
        [self swipeNext:nil];
        NSAssert(audio.playing && [selected isEqual:songs[0]], @"Next failed");
        [self swipeDown:nil];
        NSAssert(!expanded, @"Now Playing did not close");
        [self changeLoop];
        [self audioPlayerDidFinishPlaying:audio successfully:YES];
        NSAssert(audio.playing && [selected isEqual:songs[0]], @"Repeat failed");
        NSLog(@"Legacy smoke test passed");
    }
#endif
}
- (void)scan {
    NSString *folder = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES) objectAtIndex:0];
    NSMutableArray *files = [NSMutableArray array];
    NSArray *formats = @[@"mp3",@"m4a",@"aac",@"wav",@"aif",@"aiff",@"caf"];
    for (NSString *name in [[NSFileManager defaultManager] enumeratorAtPath:folder]) {
        if ([formats containsObject:name.pathExtension.lowercaseString] && ![name hasPrefix:@"."])
            [files addObject:[folder stringByAppendingPathComponent:name]];
    }
    songs = [files sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    if (![songs containsObject:selected ?: @""]) {
        [audio stop];
        audio = nil;
        selected = songs.count ? songs[0] : nil;
        [art loadCoverForPath:selected];
        titleLabel.text = selected ? selected.lastPathComponent.stringByDeletingPathExtension : @"Add music";
        detail.text = @"LOCAL FILES";
    }
    if (shuffleOrder) [self rebuildShuffleOrder];
    if (!songs.count) expanded = NO;
    hint.hidden = songs.count > 0;
    play.enabled = back.enabled = next.enabled = repeat.enabled = songs.count > 0;
    [self.view setNeedsLayout];
    [list reloadData];
    [self update:nil];
}
- (void)update:(NSTimer *)timer {
    if (!seek.tracking) {
        seek.enabled = audio != nil;
        seek.maximumValue = audio ? audio.duration : 1;
        seek.value = audio.currentTime;
        elapsed.text = clockText(audio.currentTime);
        length.text = clockText(audio.duration);
    }
    [play setTitle:audio.playing ? @"Ⅱ" : @"▶" forState:UIControlStateNormal];
    play.accessibilityLabel = audio.playing ? @"Pause" : @"Play";
}
- (void)scrub { audio.currentTime = seek.value; }
- (void)start:(NSString *)path {
    if (!path) return;
    if (![selected isEqual:path] || !audio) {
        [audio stop];
        if (![selected isEqual:path]) [art loadCoverForPath:path];
        selected = path;
        audio = [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path] error:nil];
        audio.delegate = self;
        titleLabel.text = path.lastPathComponent.stringByDeletingPathExtension;
        [list reloadData];
    }
    [[AVAudioSession sharedInstance] setActive:YES error:nil];
    detail.text = [audio play] ? @"NOW PLAYING" : @"CAN’T PLAY FILE";
    [self update:nil];
}
- (void)toggle {
    if (audio.playing) {
        [audio pause];
        detail.text = @"PAUSED";
        [self update:nil];
    } else [self start:selected];
}
- (void)step:(NSInteger)delta {
    NSArray *queue = shuffleOrder ?: songs;
    NSInteger n = queue.count;
    if (!n) return;
    NSInteger i = [queue indexOfObject:selected];
    if (i == NSNotFound) i = 0;
    audio.currentTime = 0;
    [self start:queue[(i+n+delta)%n]];
}
- (void)previous { [self step:-1]; }
- (void)forward { [self step:1]; }
- (void)changeLoop {
    loop = !loop;
    [repeat setTitle:loop ? @"Repeat one" : @"Repeat all" forState:UIControlStateNormal];
}
- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)ok {
    if (player != audio) return;
    if (ok) [self step:loop ? 0 : 1];
    else detail.text = @"PLAYBACK ERROR";
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return songs.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"song"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"song"];
    NSString *path = songs[index.row];
    if (!cell.backgroundView) {
        cell.backgroundView = [[UIView alloc] initWithFrame:CGRectZero];
        cell.backgroundView.layer.cornerRadius = 16;
    }
    BOOL current = [selected isEqual:path] && audio != nil;
    cell.backgroundView.backgroundColor = rgb(current ? 0x3d3521 : 0x292418);
    cell.backgroundColor = [UIColor clearColor];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.textLabel.text = path.lastPathComponent.stringByDeletingPathExtension;
    cell.textLabel.textColor = current ? rgb(0xefd184) : rgb(0xf5ebd9);
    cell.detailTextLabel.text = path.pathExtension.uppercaseString;
    cell.detailTextLabel.textColor = rgb(0xc2b59a);
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)index {
    audio.currentTime = 0;
    [self start:songs[index.row]];
}
@end

#if TARGET_OS_SIMULATOR
@interface PlayerScene : UIResponder <UIWindowSceneDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation PlayerScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session
      options:(UISceneConnectionOptions *)options {
    if (![scene isKindOfClass:[UIWindowScene class]]) return;
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = [[Player alloc] init];
    [self.window makeKeyAndVisible];
}
@end
#endif

@interface App : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation App
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:nil];
#if !TARGET_OS_SIMULATOR
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[Player alloc] init];
    [self.window makeKeyAndVisible];
#endif
    return YES;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass([App class])); }
}
