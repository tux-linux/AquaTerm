#import "AQTConfig.h"

static NSString *gAQTDefaultsPrefix = nil;
static NSString *gAQTConfigBaseDirectory = nil;
static id gAQTDefaultsProxy = nil;

static NSString *aqt_mapped_key(NSString *key)
{
    if (!gAQTDefaultsPrefix || ![gAQTDefaultsPrefix length]) return key;
    if (![key isKindOfClass:[NSString class]]) return key;
    if ([key hasPrefix:@"AQT"] && [key length] > 3)
        return [gAQTDefaultsPrefix stringByAppendingString:
                    [key substringFromIndex:3]];
    return key;
}

@interface AQTDefaultsProxy : NSObject
@end

@implementation AQTDefaultsProxy

- (id)objectForKey:(NSString *)key
{
    return [[NSUserDefaults standardUserDefaults]
        objectForKey:aqt_mapped_key(key)];
}

- (NSString *)stringForKey:(NSString *)key
{
    return [[NSUserDefaults standardUserDefaults]
        stringForKey:aqt_mapped_key(key)];
}

- (float)floatForKey:(NSString *)key
{
    return [[NSUserDefaults standardUserDefaults]
        floatForKey:aqt_mapped_key(key)];
}

- (BOOL)boolForKey:(NSString *)key
{
    return [[NSUserDefaults standardUserDefaults]
        boolForKey:aqt_mapped_key(key)];
}

- (int)integerForKey:(NSString *)key
{
    return [[NSUserDefaults standardUserDefaults]
        integerForKey:aqt_mapped_key(key)];
}

- (void)setObject:(id)value forKey:(NSString *)key
{
    [[NSUserDefaults standardUserDefaults] setObject:value
                                              forKey:aqt_mapped_key(key)];
}

- (void)removeObjectForKey:(NSString *)key
{
    [[NSUserDefaults standardUserDefaults]
        removeObjectForKey:aqt_mapped_key(key)];
}

- (void)registerDefaults:(NSDictionary *)dictionary
{
    NSMutableDictionary *mapped;
    NSEnumerator *e;
    NSString *key;
    if (!dictionary) return;
    mapped = [NSMutableDictionary dictionary];
    e = [dictionary keyEnumerator];
    while ((key = [e nextObject])) {
        id value = [dictionary objectForKey:key];
        if (value) [mapped setObject:value forKey:aqt_mapped_key(key)];
    }
    [[NSUserDefaults standardUserDefaults] registerDefaults:mapped];
}

- (BOOL)synchronize
{
    return [[NSUserDefaults standardUserDefaults] synchronize];
}

@end

void AQTSetDefaultsPrefix(NSString *prefix)
{
    if (prefix == gAQTDefaultsPrefix) return;
    if (gAQTDefaultsPrefix) {
        if (prefix && [prefix isEqualToString:gAQTDefaultsPrefix]) return;
    }
    [gAQTDefaultsPrefix release];
    gAQTDefaultsPrefix = [prefix copy];
}

id AQTUserDefaults(void)
{
    if (!gAQTDefaultsPrefix || ![gAQTDefaultsPrefix length])
        return [NSUserDefaults standardUserDefaults];
    if (!gAQTDefaultsProxy) gAQTDefaultsProxy = [[AQTDefaultsProxy alloc] init];
    return gAQTDefaultsProxy;
}

void AQTSetConfigBaseDirectory(NSString *directory)
{
    if (directory == gAQTConfigBaseDirectory) return;
    if (gAQTConfigBaseDirectory && directory &&
        [directory isEqualToString:gAQTConfigBaseDirectory]) return;
    [gAQTConfigBaseDirectory release];
    gAQTConfigBaseDirectory = [directory copy];
}

void AQTEnsureDirectory(NSString *path)
{
    NSFileManager *fm;
    NSString *parent;
    if (!path || ![path length]) return;
    fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:path]) return;
    parent = [path stringByDeletingLastPathComponent];
    if (parent && [parent length] && ![parent isEqualToString:path])
        AQTEnsureDirectory(parent);
    [fm createDirectoryAtPath:path attributes:nil];
}

NSString *AQTConfigBaseDirectory(void)
{
    NSString *base;
    if (gAQTConfigBaseDirectory && [gAQTConfigBaseDirectory length])
        return gAQTConfigBaseDirectory;
#ifdef AQT_PUMA
    {
        NSArray *paths = NSSearchPathForDirectoriesInDomains(
            NSLibraryDirectory, NSUserDomainMask, YES);
        if ([paths count] > 0)
            base = [[paths objectAtIndex:0]
                stringByAppendingPathComponent:@"Application Support"];
        else
            base = [@"~/Library/Application Support" stringByExpandingTildeInPath];
    }
#else
    {
        NSArray *paths = NSSearchPathForDirectoriesInDomains(
            NSApplicationSupportDirectory, NSUserDomainMask, YES);
        if ([paths count] > 0)
            base = [paths objectAtIndex:0];
        else
            base = [@"~/Library/Application Support" stringByExpandingTildeInPath];
    }
#endif
    return [base stringByAppendingPathComponent:@"AquaTerm"];
}
