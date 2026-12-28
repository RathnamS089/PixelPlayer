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

@interface Sleeve : UIView
@end
@implementation Sleeve
- (void)drawRect:(CGRect)rect {
    CGFloat side = self.bounds.size.width;
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextScaleCTM(c,side/100,side/100);
    [rgb(0xc2adff) setFill];
    UIRectFill(CGRectMake(0,0,100,100));
    for (int i=0;i<7;i++) {
        [rgb(i%2 ? 0x36304a : 0x211d31) setFill];
        CGContextFillEllipseInRect(c,CGRectMake(8+i*4,8+i*4,84-i*8,84-i*8));
    }
    [rgb(0xff926b) setFill];
    CGContextFillEllipseInRect(c,CGRectMake(32,32,36,36));
    [rgb(0x211d31) setFill];
    CGContextFillEllipseInRect(c,CGRectMake(46,46,8,8));
    [rgb(0xc5f990) setFill];
    for(int i=0;i<5;i++) UIRectFill(CGRectMake(6+i*5,70+abs(i-2)*4,3,24-abs(i-2)*8));
}
@end

@interface Player : UIViewController <UITableViewDataSource,UITableViewDelegate,AVAudioPlayerDelegate> {
    UITableView *list;
    UILabel *brand,*titleLabel,*detail,*elapsed,*length,*heading,*hint;
    UIButton *play,*back,*next,*repeat,*refresh;
    UIView *panel,*art;
    UISlider *seek;
    NSArray *songs;
    NSString *selected;
    AVAudioPlayer *audio;
    BOOL loop;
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
    [b setTitleColor:rgb(0xc5f990) forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateHighlighted];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [parent addSubview:b];
    return b;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = rgb(0x15141c);
    brand = [self label:25 color:0xf6f3ff in:self.view];
    brand.text = @"PixelPlayer";
    refresh = [self button:@"Rescan" action:@selector(scan) in:self.view];
    panel = [[UIView alloc] initWithFrame:CGRectZero];
    panel.backgroundColor = rgb(0x292634);
    panel.layer.cornerRadius = 20;
    [self.view addSubview:panel];
    art = [[Sleeve alloc] initWithFrame:CGRectZero];
    art.layer.cornerRadius = 12;
    art.clipsToBounds = YES;
    art.contentMode = UIViewContentModeRedraw;
    [panel addSubview:art];
    detail = [self label:12 color:0xc2adff in:panel];
    titleLabel = [self label:19 color:0xffffff in:panel];
    titleLabel.numberOfLines = 2;
    elapsed = [self label:12 color:0xddd9eb in:panel];
    length = [self label:12 color:0xddd9eb in:panel];
    length.textAlignment = NSTextAlignmentRight;
    seek = [[UISlider alloc] initWithFrame:CGRectZero];
    seek.minimumTrackTintColor = rgb(0xc5f990);
    seek.continuous = NO;
    [seek addTarget:self action:@selector(scrub) forControlEvents:UIControlEventValueChanged];
    [panel addSubview:seek];
    back = [self button:@"Prev" action:@selector(previous) in:panel];
    play = [self button:@"Play" action:@selector(toggle) in:panel];
    [play setTitleColor:rgb(0x15141c) forState:UIControlStateNormal];
    play.backgroundColor = rgb(0xc5f990);
    play.layer.cornerRadius = 22;
    next = [self button:@"Next" action:@selector(forward) in:panel];
    heading = [self label:18 color:0xf6f3ff in:self.view];
    repeat = [self button:@"Repeat all" action:@selector(changeLoop) in:self.view];
    list = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    list.backgroundColor = [UIColor clearColor];
    list.separatorStyle = UITableViewCellSeparatorStyleNone;
    list.rowHeight = 54;
    list.delegate = self;
    list.dataSource = self;
    [self.view addSubview:list];
    hint = [self label:15 color:0xc6c2d3 in:self.view];
    hint.numberOfLines = 0;
    hint.text = @"In iTunes File Sharing, add MP3, M4A or WAV files to PixelPlayer. Then tap Rescan.";
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(active:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [NSTimer scheduledTimerWithTimeInterval:0.4 target:self selector:@selector(update:) userInfo:nil repeats:YES];
    [self scan];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.view.bounds.size.width, h = self.view.bounds.size.height;
    CGFloat top = h > 700 ? 58 : 6;
    CGFloat a = h > 700 ? 126 : 76, p = w-28;
    brand.frame = CGRectMake(18,top,w-114,48);
    refresh.frame = CGRectMake(w-90,top,80,48);
    panel.frame = CGRectMake(14,top+56,p,a+120);
    art.frame = CGRectMake(14,14,a,a);
    detail.frame = CGRectMake(28+a,a/2-21,p-a-40,20);
    titleLabel.frame = CGRectMake(28+a,a/2,p-a-40,50);
    elapsed.frame = CGRectMake(12,a+20,44,36);
    length.frame = CGRectMake(p-56,a+20,44,36);
    seek.frame = CGRectMake(57,a+16,p-114,44);
    back.frame = CGRectMake(10,a+62,p/2-66,44);
    play.frame = CGRectMake(p/2-50,a+62,100,44);
    next.frame = CGRectMake(p/2+56,a+62,p/2-66,44);
    CGFloat y = CGRectGetMaxY(panel.frame)+4;
    heading.frame = CGRectMake(18,y,w-130,50);
    repeat.frame = CGRectMake(w-110,y,100,50);
    list.frame = CGRectMake(0,y+50,w,h-y-50);
    hint.frame = CGRectMake(18,y+50,w-36,90);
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
        [self previous];
        NSAssert(audio.playing && [selected isEqual:songs[1]], @"Previous failed");
        [self forward];
        NSAssert(audio.playing && [selected isEqual:songs[0]], @"Next failed");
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
        titleLabel.text = selected ? selected.lastPathComponent.stringByDeletingPathExtension : @"Add music";
        detail.text = @"LOCAL FILES";
    }
    heading.text = [NSString stringWithFormat:@"Library  ·  %lu",(unsigned long)songs.count];
    hint.hidden = songs.count > 0;
    play.enabled = back.enabled = next.enabled = repeat.enabled = songs.count > 0;
    panel.alpha = songs.count ? 1 : 0.72;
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
    [play setTitle:audio.playing ? @"Pause" : @"Play" forState:UIControlStateNormal];
}
- (void)scrub { audio.currentTime = seek.value; }
- (void)start:(NSString *)path {
    if (!path) return;
    if (![selected isEqual:path] || !audio) {
        [audio stop];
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
    NSInteger n = songs.count;
    if (!n) return;
    NSInteger i = [songs indexOfObject:selected];
    audio.currentTime = 0;
    [self start:songs[(i+n+delta)%n]];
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
    cell.backgroundColor = [UIColor clearColor];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.textLabel.text = path.lastPathComponent.stringByDeletingPathExtension;
    cell.textLabel.textColor = [selected isEqual:path] ? rgb(0xc5f990) : rgb(0xf6f3ff);
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%02ld   /   %@",(long)index.row+1,path.pathExtension.uppercaseString];
    cell.detailTextLabel.textColor = rgb(0xb2aabe);
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)index {
    audio.currentTime = 0;
    [self start:songs[index.row]];
}
@end

@interface App : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation App
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:nil];
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[Player alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass([App class])); }
}
