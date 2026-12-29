//
//  SwitcherController.m
//  AntigravitySwitcher
//

#import "SwitcherController.h"
#import <AppKit/AppKit.h>
#import <Security/Security.h>
#import <CommonCrypto/CommonDigest.h>
#import <sqlite3.h>
#import <sys/socket.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <ifaddrs.h>
#import <unistd.h>
#import <signal.h>

static NSString * const kVaultService = @"com.antigravity.switcher";
static NSString * const kAntigravityKeychainService = @"gemini";
static NSString * const kAntigravityKeychainAccount = @"antigravity";
static NSString * const kSqliteOAuthKey = @"antigravityUnifiedStateSync.oauthToken";

@interface SwitcherController ()
@property (nonatomic, strong) NSString *appSupportDir;
@property (nonatomic, strong) NSObject *storeLock;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *accessTokenCache;
@property (nonatomic, assign) int lanSyncSocket;
@property (nonatomic, assign) BOOL lanSyncRunning;
@property (nonatomic, assign) NSInteger lanSyncPort;
@property (nonatomic, strong) NSString *lanSyncPin;
@property (nonatomic, strong) NSString *lastAutoImportAttemptFp;
@property (nonatomic, strong) NSTask *cfTunnelTask;
@property (nonatomic, assign) BOOL cfTunnelRunning;
@property (nonatomic, strong) NSString *cfTunnelUrl;
@property (nonatomic, strong) NSString *ghUpdateETag;
@property (nonatomic, strong) NSDictionary *ghUpdateCachedResult;
@property (nonatomic, strong) NSDate *ghUpdateLastCheckedAt;
@end

@implementation SwitcherController

- (BOOL)isEnglishLocale {
    NSDictionary *s = [self loadSettingsDict];
    return [s[@"ui_locale"] isEqualToString:@"en"];
}

- (NSString *)locVi:(NSString *)vi en:(NSString *)en {
    return [self isEnglishLocale] ? en : vi;
}

+ (instancetype)sharedController {
    static SwitcherController *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[SwitcherController alloc] init];
    });
    return shared;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _storeLock = [[NSObject alloc] init];
        _accessTokenCache = [NSMutableDictionary dictionary];
        _lanSyncSocket = -1;
        _lanSyncPort = 48721;

        NSString *appSupport = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES) firstObject];
        _appSupportDir = [appSupport stringByAppendingPathComponent:@"AntigravitySwitcher"];
        [[NSFileManager defaultManager] createDirectoryAtPath:_appSupportDir withIntermediateDirectories:YES attributes:nil error:nil];
    }
    return self;
}

#pragma mark - File Paths & JSON Store

- (NSString *)accountsFilePath {
    return [self.appSupportDir stringByAppendingPathComponent:@"accounts.json"];
}

- (NSString *)settingsFilePath {
    return [self.appSupportDir stringByAppendingPathComponent:@"settings.json"];
}

- (NSMutableDictionary *)loadAccountsStoreLocked {
    NSString *path = [self accountsFilePath];
    if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
        NSData *data = [NSData dataWithContentsOfFile:path];
        if (data) {
            NSDictionary *dict = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([dict isKindOfClass:[NSDictionary class]]) {
                NSMutableDictionary *mut = [dict mutableCopy];
                if (![mut[@"accounts"] isKindOfClass:[NSArray class]]) {
                    mut[@"accounts"] = [NSMutableArray array];
                } else {
                    mut[@"accounts"] = [mut[@"accounts"] mutableCopy];
                }
                return mut;
            }
        }
    }
    return [@{
        @"current_account_id": [NSNull null],
        @"accounts": [NSMutableArray array]
    } mutableCopy];
}

- (void)saveAccountsStoreLocked:(NSDictionary *)store {
    NSData *data = [NSJSONSerialization dataWithJSONObject:store options:NSJSONWritingPrettyPrinted error:nil];
    if (data) {
        [data writeToFile:[self accountsFilePath] atomically:YES];
    }
}

- (NSMutableDictionary *)loadSettingsDict {
    NSMutableDictionary *defaults = [@{
        @"ui_locale": @"vi",
        @"auto_check_quota": @YES,
        @"auto_check_interval_minutes": @1,
        @"relaunch_after_switch": @YES,
        @"launch_at_login": @([self isLaunchAtLoginEnabled]),
        @"auto_import_new_session": @YES,
        @"tier_priority": @[@"ultra", @"pro_paid", @"pro_trial", @"free"],
        @"model_priority": @[@"neon", @"hydrogen"],
        @"model_mode": @"medium",
        @"auto_switch_on_exhausted": @YES,
        @"auto_switch_threshold_percent": @10
    } mutableCopy];

    NSString *path = [self settingsFilePath];
    if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
        NSData *data = [NSData dataWithContentsOfFile:path];
        if (data) {
            NSDictionary *saved = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([saved isKindOfClass:[NSDictionary class]]) {
                [defaults addEntriesFromDictionary:saved];
            }
        }
    }
    defaults[@"launch_at_login"] = @([self isLaunchAtLoginEnabled]);
    return defaults;
}

#pragma mark - macOS Keychain (via /usr/bin/security -A so rebuilds never prompt)

static const NSUInteger kVaultChunkSize = 3000;

- (BOOL)runSecurityInteractiveScript:(NSString *)script {
    if (!script.length) return NO;
    NSTask *add = [[NSTask alloc] init];
    add.launchPath = @"/usr/bin/security";
    add.arguments = @[@"-i"];
    NSPipe *inPipe = [NSPipe pipe];
    add.standardInput = inPipe;
    add.standardOutput = [NSPipe pipe];
    add.standardError = [NSPipe pipe];
    @try {
        [add launch];
        [[inPipe fileHandleForWriting] writeData:[script dataUsingEncoding:NSUTF8StringEncoding]];
        [[inPipe fileHandleForWriting] closeFile];
        [add waitUntilExit];
        return add.terminationStatus == 0;
    } @catch (NSException *e) {}
    return NO;
}

- (NSString *)vaultRawLoadKey:(NSString *)key {
    if (!key.length) return nil;
    NSTask *task = [[NSTask alloc] init];
    task.launchPath = @"/usr/bin/security";
    task.arguments = @[@"find-generic-password", @"-s", kVaultService, @"-a", key, @"-w"];
    NSPipe *outPipe = [NSPipe pipe];
    task.standardOutput = outPipe;
    task.standardError = [NSPipe pipe];
    @try {
        [task launch];
        [task waitUntilExit];
        if (task.terminationStatus == 0) {
            NSData *data = [[outPipe fileHandleForReading] readDataToEndOfFile];
            NSString *raw = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            return raw.length > 0 ? raw : nil;
        }
    } @catch (NSException *e) {}
    return nil;
}

- (void)vaultRawDeleteKey:(NSString *)key {
    if (!key.length) return;
    NSTask *del = [[NSTask alloc] init];
    del.launchPath = @"/usr/bin/security";
    del.arguments = @[@"delete-generic-password", @"-s", kVaultService, @"-a", key];
    del.standardOutput = [NSPipe pipe];
    del.standardError = [NSPipe pipe];
    @try { [del launch]; [del waitUntilExit]; } @catch (NSException *e) {}
}

- (BOOL)vaultSaveKey:(NSString *)key value:(NSString *)value {
    if (!key.length || !value.length) return NO;
    [self vaultDeleteKey:key];

    NSString *b64 = [[value dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
    if (!b64.length) return NO;

    // /usr/bin/security -i truncates interactive stdin lines around 4096 bytes.
    // Payloads <= 3000 base64 chars fit in one line (backwards compatible);
    // larger payloads (like ChatGPT ~/.codex/auth.json) are chunked safely.
    if (b64.length <= kVaultChunkSize) {
        NSString *payload = [NSString stringWithFormat:@"b64:%@", b64];
        NSString *script = [NSString stringWithFormat:@"add-generic-password -s %@ -a %@ -w %@ -A\n", kVaultService, key, payload];
        return [self runSecurityInteractiveScript:script];
    }

    NSUInteger chunkCount = (b64.length + kVaultChunkSize - 1) / kVaultChunkSize;
    for (NSUInteger i = 0; i < chunkCount; i++) {
        NSUInteger loc = i * kVaultChunkSize;
        NSUInteger len = MIN(kVaultChunkSize, b64.length - loc);
        NSString *part = [b64 substringWithRange:NSMakeRange(loc, len)];
        NSString *chunkKey = [NSString stringWithFormat:@"%@.__c%lu", key, (unsigned long)i];
        [self vaultRawDeleteKey:chunkKey];
        NSString *script = [NSString stringWithFormat:@"add-generic-password -s %@ -a %@ -w b64part:%@ -A\n", kVaultService, chunkKey, part];
        if (![self runSecurityInteractiveScript:script]) {
            [self vaultDeleteKey:key];
            return NO;
        }
    }
    NSString *manifest = [NSString stringWithFormat:@"b64chunk:%lu", (unsigned long)chunkCount];
    NSString *manifestScript = [NSString stringWithFormat:@"add-generic-password -s %@ -a %@ -w %@ -A\n", kVaultService, key, manifest];
    if (![self runSecurityInteractiveScript:manifestScript]) {
        for (NSUInteger i = 0; i < chunkCount; i++) {
            [self vaultRawDeleteKey:[NSString stringWithFormat:@"%@.__c%lu", key, (unsigned long)i]];
        }
        return NO;
    }
    return YES;
}

- (NSString *)vaultLoadKey:(NSString *)key {
    NSString *raw = [self vaultRawLoadKey:key];
    if (!raw.length) return nil;
    if ([raw hasPrefix:@"b64chunk:"]) {
        NSInteger chunkCount = [[raw substringFromIndex:9] integerValue];
        if (chunkCount <= 0 || chunkCount > 64) return nil;
        NSMutableString *b64 = [NSMutableString string];
        for (NSInteger i = 0; i < chunkCount; i++) {
            NSString *chunkKey = [NSString stringWithFormat:@"%@.__c%ld", key, (long)i];
            NSString *part = [self vaultRawLoadKey:chunkKey];
            if (!part.length) return nil;
            if ([part hasPrefix:@"b64part:"]) {
                part = [part substringFromIndex:8];
            }
            [b64 appendString:part];
        }
        NSData *dec = [[NSData alloc] initWithBase64EncodedString:b64 options:0];
        return dec ? [[NSString alloc] initWithData:dec encoding:NSUTF8StringEncoding] : nil;
    }
    if ([raw hasPrefix:@"b64:"]) {
        NSData *dec = [[NSData alloc] initWithBase64EncodedString:[raw substringFromIndex:4] options:0];
        return dec ? [[NSString alloc] initWithData:dec encoding:NSUTF8StringEncoding] : nil;
    }
    return raw;
}

- (void)vaultDeleteKey:(NSString *)key {
    if (!key.length) return;
    NSString *raw = [self vaultRawLoadKey:key];
    if ([raw hasPrefix:@"b64chunk:"]) {
        NSInteger chunkCount = [[raw substringFromIndex:9] integerValue];
        if (chunkCount > 0 && chunkCount <= 64) {
            for (NSInteger i = 0; i < chunkCount; i++) {
                [self vaultRawDeleteKey:[NSString stringWithFormat:@"%@.__c%ld", key, (long)i]];
            }
        }
    }
    [self vaultRawDeleteKey:key];
}

#pragma mark - Helpers (SHA256, ISO8601, JWT)

- (NSString *)tokenFingerprint:(NSString *)token {
    const char *str = [token UTF8String];
    if (!str) return @"";
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(str, (CC_LONG)strlen(str), hash);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", hash[i]];
    }
    return hex;
}

- (NSString *)iso8601Now {
    NSISO8601DateFormatter *fmt = [[NSISO8601DateFormatter alloc] init];
    return [fmt stringFromDate:[NSDate date]];
}

- (NSString *)iso8601AfterSeconds:(NSInteger)seconds {
    NSISO8601DateFormatter *fmt = [[NSISO8601DateFormatter alloc] init];
    return [fmt stringFromDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

- (NSString *)emailFromJwt:(NSString *)jwt {
    NSArray *parts = [jwt componentsSeparatedByString:@"."];
    if (parts.count < 2) return nil;
    NSMutableString *b64 = [parts[1] mutableCopy];
    [b64 replaceOccurrencesOfString:@"-" withString:@"+" options:0 range:NSMakeRange(0, b64.length)];
    [b64 replaceOccurrencesOfString:@"_" withString:@"/" options:0 range:NSMakeRange(0, b64.length)];
    while (b64.length % 4 != 0) [b64 appendString:@"="];
    NSData *data = [[NSData alloc] initWithBase64EncodedString:b64 options:0];
    if (!data) return nil;
    NSDictionary *claims = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if ([claims isKindOfClass:[NSDictionary class]]) {
        NSString *email = claims[@"email"];
        if ([email isKindOfClass:[NSString class]] && email.length > 0) {
            return [email stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        }
    }
    return nil;
}

#pragma mark - Antigravity Live Session (Keychain + Jetski + SQLite)

- (NSString *)jetskiTokenPath {
    return [NSHomeDirectory() stringByAppendingPathComponent:@".gemini/jetski-standalone-oauth-token"];
}

- (NSString *)jetskiUnifiedTokenPath {
    return [NSHomeDirectory() stringByAppendingPathComponent:@".gemini/jetski-standalone-oauth-token-unified"];
}

- (NSString *)unifiedSessionMarkerPath {
    return [NSHomeDirectory() stringByAppendingPathComponent:@".gemini/antigravity-unified-session"];
}

- (NSString *)generateRandomWriterId {
    uint8_t buf[32];
    if (SecRandomCopyBytes(kSecRandomDefault, sizeof(buf), buf) != errSecSuccess) {
        arc4random_buf(buf, sizeof(buf));
    }
    NSData *data = [NSData dataWithBytes:buf length:sizeof(buf)];
    NSMutableString *b64 = [[data base64EncodedStringWithOptions:0] mutableCopy];
    [b64 replaceOccurrencesOfString:@"+" withString:@"-" options:0 range:NSMakeRange(0, b64.length)];
    [b64 replaceOccurrencesOfString:@"/" withString:@"_" options:0 range:NSMakeRange(0, b64.length)];
    [b64 replaceOccurrencesOfString:@"=" withString:@"" options:0 range:NSMakeRange(0, b64.length)];
    return b64;
}

- (NSArray<NSArray<NSString *> *> *)antigravityKeychainCandidates {
    // Antigravity >= 2.42 uses unified keychain entries ("antigravity-unified" / "antigravity-oauth-token-unified"),
    // older versions use ("gemini", "antigravity").
    return @[
        @[@"gemini", @"antigravity-unified"],
        @[@"antigravity-unified", @"antigravity-oauth-token-unified"],
        @[@"antigravity-oauth-token-unified", @"antigravity"],
        @[@"gemini", @"antigravity-oauth-token-unified"],
        @[@"antigravity", @"antigravity-oauth-token-unified"],
        @[@"antigravity", @"antigravity-unified"],
        @[kAntigravityKeychainService, kAntigravityKeychainAccount],
        @[@"gemini", @"antigravity-oauth-token"],
        @[@"antigravity-oauth-token", @"antigravity"]
    ];
}

- (NSString *)ideStateDbPath {
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/Antigravity/User/globalStorage/state.vscdb"];
}

- (NSString *)readKeychainItemWithService:(NSString *)service account:(NSString *)account {
    NSTask *task = [[NSTask alloc] init];
    task.launchPath = @"/usr/bin/security";
    task.arguments = @[@"find-generic-password", @"-s", service, @"-a", account, @"-w"];
    NSPipe *outPipe = [NSPipe pipe];
    task.standardOutput = outPipe;
    task.standardError = [NSPipe pipe];
    @try {
        [task launch];
        [task waitUntilExit];
        if (task.terminationStatus == 0) {
            NSData *data = [[outPipe fileHandleForReading] readDataToEndOfFile];
            NSString *str = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            return str.length > 0 ? str : nil;
        }
    } @catch (NSException *e) {}
    return nil;
}

- (BOOL)writeKeychainItemWithService:(NSString *)service account:(NSString *)account secret:(NSString *)secret {
    if (!secret.length || [secret rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].location != NSNotFound) {
        return NO;
    }
    NSTask *del = [[NSTask alloc] init];
    del.launchPath = @"/usr/bin/security";
    del.arguments = @[@"delete-generic-password", @"-s", service, @"-a", account];
    del.standardOutput = [NSPipe pipe];
    del.standardError = [NSPipe pipe];
    @try { [del launch]; [del waitUntilExit]; } @catch (NSException *e) {}

    NSString *script = [NSString stringWithFormat:@"add-generic-password -s %@ -a %@ -w %@ -A\n", service, account, secret];
    NSTask *add = [[NSTask alloc] init];
    add.launchPath = @"/usr/bin/security";
    add.arguments = @[@"-i"];
    NSPipe *inPipe = [NSPipe pipe];
    add.standardInput = inPipe;
    add.standardOutput = [NSPipe pipe];
    add.standardError = [NSPipe pipe];
    @try {
        [add launch];
        [[inPipe fileHandleForWriting] writeData:[script dataUsingEncoding:NSUTF8StringEncoding]];
        [[inPipe fileHandleForWriting] closeFile];
        [add waitUntilExit];
        return add.terminationStatus == 0;
    } @catch (NSException *e) {}
    return NO;
}

- (NSDictionary *)decodeKeychainRaw:(NSString *)kc {
    if (!kc.length) return nil;
    NSData *jsonData = nil;
    if ([kc hasPrefix:@"go-keyring-base64:"]) {
        NSString *b64 = [kc substringFromIndex:[@"go-keyring-base64:" length]];
        jsonData = [[NSData alloc] initWithBase64EncodedString:b64 options:0];
    } else if ([kc hasPrefix:@"{"]) {
        jsonData = [kc dataUsingEncoding:NSUTF8StringEncoding];
    }
    return [self parseTokenPayloadJson:jsonData];
}

- (BOOL)writeAntigravityKeychainRaw:(NSString *)secret {
    // Write to both unified (Antigravity 2.42+) and legacy keychain entries so whichever one Antigravity reads stays in sync.
    BOOL okUnified = [self writeKeychainItemWithService:@"gemini" account:@"antigravity-unified" secret:secret];
    BOOL okLegacy = [self writeKeychainItemWithService:kAntigravityKeychainService account:kAntigravityKeychainAccount secret:secret];
    // Also update any other candidate entry that already exists in Keychain
    for (NSArray<NSString *> *pair in [self antigravityKeychainCandidates]) {
        NSString *svc = pair[0];
        NSString *acc = pair[1];
        if (([svc isEqualToString:@"gemini"] && ([acc isEqualToString:@"antigravity-unified"] || [acc isEqualToString:kAntigravityKeychainAccount]))) {
            continue;
        }
        if ([self readKeychainItemWithService:svc account:acc].length > 0) {
            [self writeKeychainItemWithService:svc account:acc secret:secret];
        }
    }
    return okUnified || okLegacy;
}

- (BOOL)vaultSaveSession:(NSDictionary *)session forAccountId:(NSString *)accountId {
    if (!accountId.length || ![session[@"refresh_token"] length]) return NO;
    NSMutableDictionary *clean = [NSMutableDictionary dictionary];
    clean[@"refresh_token"] = session[@"refresh_token"];
    if ([session[@"access_token"] length]) clean[@"access_token"] = session[@"access_token"];
    if ([session[@"expiry"] length]) clean[@"expiry"] = session[@"expiry"];
    if ([session[@"id_token"] length]) clean[@"id_token"] = session[@"id_token"];
    if ([session[@"email"] length]) clean[@"email"] = session[@"email"];
    if ([session[@"writer_id"] length]) clean[@"writer_id"] = session[@"writer_id"];
    if ([session[@"auth_method"] length]) clean[@"auth_method"] = session[@"auth_method"];
    NSData *data = [NSJSONSerialization dataWithJSONObject:clean options:0 error:nil];
    NSString *jsonStr = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : session[@"refresh_token"];
    return [self vaultSaveKey:accountId value:jsonStr];
}

- (NSDictionary *)vaultLoadSessionForAccountId:(NSString *)accountId {
    NSString *raw = [self vaultLoadKey:accountId];
    if (!raw.length) return nil;
    if ([raw hasPrefix:@"{"]) {
        NSData *data = [raw dataUsingEncoding:NSUTF8StringEncoding];
        NSDictionary *dict = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if ([dict isKindOfClass:[NSDictionary class]] && [dict[@"refresh_token"] length]) {
            return dict;
        }
    }
    return @{@"refresh_token": raw};
}

- (NSDictionary *)parseTokenPayloadJson:(NSData *)jsonData {
    if (!jsonData) return nil;
    NSDictionary *obj = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:nil];
    if (![obj isKindOfClass:[NSDictionary class]]) return nil;
    NSDictionary *token = obj[@"token"];
    if (![token isKindOfClass:[NSDictionary class]]) return nil;
    NSString *rt = token[@"refresh_token"];
    if (![rt isKindOfClass:[NSString class]] || !rt.length) return nil;

    NSString *email = obj[@"id_token_email"];
    if (!email.length && [obj[@"id_token"] isKindOfClass:[NSString class]]) {
        email = [self emailFromJwt:obj[@"id_token"]];
    }

    NSMutableDictionary *res = [NSMutableDictionary dictionary];
    res[@"refresh_token"] = rt;
    if ([token[@"access_token"] isKindOfClass:[NSString class]]) res[@"access_token"] = token[@"access_token"];
    if ([token[@"expiry"] isKindOfClass:[NSString class]]) res[@"expiry"] = token[@"expiry"];
    if ([obj[@"id_token"] isKindOfClass:[NSString class]]) res[@"id_token"] = obj[@"id_token"];
    if ([obj[@"writer_id"] isKindOfClass:[NSString class]] && [obj[@"writer_id"] length] > 0) res[@"writer_id"] = obj[@"writer_id"];
    if ([obj[@"auth_method"] isKindOfClass:[NSString class]] && [obj[@"auth_method"] length] > 0) res[@"auth_method"] = obj[@"auth_method"];
    if (email.length) res[@"email"] = email;
    return res;
}

- (NSDictionary *)readLiveAntigravitySession {
    // 1. Keychain candidates (unified Antigravity 2.42+ first, then legacy)
    NSDictionary *bestParsed = nil;
    NSDate *bestExpiry = [NSDate distantPast];
    NSISO8601DateFormatter *fmt = [[NSISO8601DateFormatter alloc] init];

    for (NSArray<NSString *> *pair in [self antigravityKeychainCandidates]) {
        NSString *kc = [self readKeychainItemWithService:pair[0] account:pair[1]];
        NSDictionary *parsed = [self decodeKeychainRaw:kc];
        if (!parsed) continue;
        NSDate *exp = [fmt dateFromString:parsed[@"expiry"] ?: @""] ?: [NSDate distantPast];
        if (!bestParsed || [exp compare:bestExpiry] == NSOrderedDescending) {
            bestParsed = parsed;
            bestExpiry = exp;
        }
    }

    // 2. Jetski standalone files (unified + legacy)
    for (NSString *path in @[[self jetskiUnifiedTokenPath], [self jetskiTokenPath]]) {
        if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
            NSData *data = [NSData dataWithContentsOfFile:path];
            NSDictionary *parsed = [self parseTokenPayloadJson:data];
            if (!parsed) continue;
            NSDate *exp = [fmt dateFromString:parsed[@"expiry"] ?: @""] ?: [NSDate distantPast];
            if (!bestParsed || [exp compare:bestExpiry] == NSOrderedDescending) {
                bestParsed = parsed;
                bestExpiry = exp;
            }
        }
    }
    // 3. SQLite state.vscdb (reads access_token, refresh_token, expiry, and email from antigravityAuthStatus)
    NSDictionary *sqliteSess = [self readSqliteSession];
    if (sqliteSess) {
        NSDate *exp = [fmt dateFromString:sqliteSess[@"expiry"] ?: @""] ?: [NSDate distantPast];
        if (!bestParsed || [exp compare:bestExpiry] == NSOrderedDescending) {
            bestParsed = sqliteSess;
            bestExpiry = exp;
        }
    }
    return bestParsed;
}

- (NSString *)buildTokenPayloadJson:(NSString *)accessToken
                       refreshToken:(NSString *)refreshToken
                             expiry:(NSString *)expiry
                            idToken:(NSString *)idToken
                              email:(NSString *)email
                           writerId:(NSString *)writerId
                         authMethod:(NSString *)authMethod
                            unified:(BOOL)unified {
    NSMutableDictionary *payload = [@{
        @"token": @{
            @"access_token": accessToken ?: @"",
            @"token_type": @"Bearer",
            @"refresh_token": refreshToken ?: @"",
            @"expiry": expiry ?: [self iso8601AfterSeconds:3600]
        },
        @"auth_method": authMethod.length > 0 ? authMethod : @"consumer",
        @"aicode_scope_sign_out_attempted_at": @((long)[[NSDate date] timeIntervalSince1970])
    } mutableCopy];
    if (unified) {
        payload[@"unified"] = @YES;
    }
    if (email.length > 0) {
        payload[@"id_token_email"] = email;
    }
    if (writerId.length > 0) {
        payload[@"writer_id"] = writerId;
    }
    if (idToken.length > 0) {
        payload[@"id_token"] = idToken;
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

#pragma mark - SQLite & Protobuf Helpers

- (NSData *)encodeVarint:(uint64_t)value {
    NSMutableData *data = [NSMutableData data];
    while (YES) {
        uint8_t byte = (uint8_t)(value & 0x7f);
        value >>= 7;
        if (value != 0) byte |= 0x80;
        [data appendBytes:&byte length:1];
        if (value == 0) break;
    }
    return data;
}

- (NSData *)encodeLenDelimField:(uint32_t)fieldNumber bytes:(NSData *)bytes {
    NSMutableData *out = [NSMutableData data];
    [out appendData:[self encodeVarint:((uint64_t)fieldNumber << 3) | 2]];
    [out appendData:[self encodeVarint:(uint64_t)bytes.length]];
    [out appendData:bytes];
    return out;
}

- (NSString *)encodeSqliteTokenValue:(NSString *)accessToken refreshToken:(NSString *)refreshToken expiry:(NSString *)expiry {
    NSISO8601DateFormatter *fmt = [[NSISO8601DateFormatter alloc] init];
    NSDate *dt = [fmt dateFromString:expiry ?: @""];
    int64_t expirySecs = dt ? (int64_t)[dt timeIntervalSince1970] : 0;

    NSMutableData *timestamp = [NSMutableData data];
    [timestamp appendData:[self encodeVarint:(1 << 3)]];
    [timestamp appendData:[self encodeVarint:(uint64_t)expirySecs]];

    NSMutableData *oauthInfo = [NSMutableData data];
    [oauthInfo appendData:[self encodeLenDelimField:1 bytes:[accessToken ?: @"" dataUsingEncoding:NSUTF8StringEncoding]]];
    [oauthInfo appendData:[self encodeLenDelimField:2 bytes:[@"Bearer" dataUsingEncoding:NSUTF8StringEncoding]]];
    [oauthInfo appendData:[self encodeLenDelimField:3 bytes:[refreshToken ?: @"" dataUsingEncoding:NSUTF8StringEncoding]]];
    [oauthInfo appendData:[self encodeLenDelimField:4 bytes:timestamp]];

    NSString *b64Payload = [oauthInfo base64EncodedStringWithOptions:0];
    NSData *row = [self encodeLenDelimField:1 bytes:[b64Payload dataUsingEncoding:NSUTF8StringEncoding]];

    NSMutableData *entry = [NSMutableData data];
    [entry appendData:[self encodeLenDelimField:1 bytes:[@"oauthTokenInfoSentinelKey" dataUsingEncoding:NSUTF8StringEncoding]]];
    [entry appendData:[self encodeLenDelimField:2 bytes:row]];

    NSData *topic = [self encodeLenDelimField:1 bytes:entry];
    return [topic base64EncodedStringWithOptions:0];
}

- (BOOL)readVarintFrom:(const uint8_t *)bytes length:(NSUInteger)len offset:(NSUInteger *)offset outValue:(uint64_t *)outVal {
    uint64_t val = 0;
    int shift = 0;
    while (*offset < len && shift < 64) {
        uint8_t b = bytes[(*offset)++];
        val |= (uint64_t)(b & 0x7f) << shift;
        if (b < 0x80) {
            *outVal = val;
            return YES;
        }
        shift += 7;
    }
    return NO;
}

- (NSData *)protobufField:(uint32_t)targetField fromData:(NSData *)data {
    const uint8_t *bytes = data.bytes;
    NSUInteger len = data.length;
    NSUInteger offset = 0;
    while (offset < len) {
        uint64_t tag = 0;
        if (![self readVarintFrom:bytes length:len offset:&offset outValue:&tag]) return nil;
        uint32_t fieldNum = (uint32_t)(tag >> 3);
        uint8_t wireType = (uint8_t)(tag & 7);
        if (wireType == 0) {
            uint64_t dummy = 0;
            if (![self readVarintFrom:bytes length:len offset:&offset outValue:&dummy]) return nil;
        } else if (wireType == 2) {
            uint64_t fieldLen = 0;
            if (![self readVarintFrom:bytes length:len offset:&offset outValue:&fieldLen]) return nil;
            if (offset + fieldLen > len) return nil;
            if (fieldNum == targetField) {
                return [NSData dataWithBytes:bytes + offset length:(NSUInteger)fieldLen];
            }
            offset += (NSUInteger)fieldLen;
        } else {
            return nil;
        }
    }
    return nil;
}

- (NSDictionary *)readSqliteSession {
    NSString *dbPath = [self ideStateDbPath];
    if (![[NSFileManager defaultManager] fileExistsAtPath:dbPath]) return nil;

    sqlite3 *db = NULL;
    if (sqlite3_open_v2([dbPath UTF8String], &db, SQLITE_OPEN_READONLY, NULL) != SQLITE_OK) {
        if (db) sqlite3_close(db);
        return nil;
    }

    NSString *encoded = nil;
    NSString *authStatusJson = nil;
    sqlite3_stmt *stmt = NULL;
    if (sqlite3_prepare_v2(db, "SELECT value FROM ItemTable WHERE key = ?", -1, &stmt, NULL) == SQLITE_OK) {
        sqlite3_bind_text(stmt, 1, [kSqliteOAuthKey UTF8String], -1, SQLITE_STATIC);
        if (sqlite3_step(stmt) == SQLITE_ROW) {
            const unsigned char *text = sqlite3_column_text(stmt, 0);
            if (text) encoded = [NSString stringWithUTF8String:(const char *)text];
        }
        sqlite3_finalize(stmt);
    }
    if (sqlite3_prepare_v2(db, "SELECT value FROM ItemTable WHERE key = 'antigravityAuthStatus'", -1, &stmt, NULL) == SQLITE_OK) {
        if (sqlite3_step(stmt) == SQLITE_ROW) {
            const unsigned char *text = sqlite3_column_text(stmt, 0);
            if (text) authStatusJson = [NSString stringWithUTF8String:(const char *)text];
        }
        sqlite3_finalize(stmt);
    }
    sqlite3_close(db);

    if (!encoded.length) return nil;
    NSData *topic = [[NSData alloc] initWithBase64EncodedString:encoded options:0];
    NSData *entry = [self protobufField:1 fromData:topic];
    NSData *row = [self protobufField:2 fromData:entry];
    NSData *payloadB64Data = [self protobufField:1 fromData:row];
    if (!payloadB64Data) return nil;
    NSString *payloadB64 = [[NSString alloc] initWithData:payloadB64Data encoding:NSUTF8StringEncoding];
    NSData *oauthInfo = [[NSData alloc] initWithBase64EncodedString:payloadB64 options:0];
    NSData *atData = [self protobufField:1 fromData:oauthInfo];
    NSData *rtData = [self protobufField:3 fromData:oauthInfo];
    NSString *rt = rtData ? [[NSString alloc] initWithData:rtData encoding:NSUTF8StringEncoding] : nil;
    if (!rt.length) return nil;

    NSMutableDictionary *res = [NSMutableDictionary dictionary];
    res[@"refresh_token"] = rt;
    if (atData.length) {
        NSString *at = [[NSString alloc] initWithData:atData encoding:NSUTF8StringEncoding];
        if (at.length) res[@"access_token"] = at;
    }
    NSData *tsData = [self protobufField:4 fromData:oauthInfo];
    if (tsData.length) {
        const uint8_t *tsBytes = tsData.bytes;
        NSUInteger off = 0;
        uint64_t tag = 0, secs = 0;
        if ([self readVarintFrom:tsBytes length:tsData.length offset:&off outValue:&tag] && (tag >> 3) == 1 &&
            [self readVarintFrom:tsBytes length:tsData.length offset:&off outValue:&secs] && secs > 0) {
            NSISO8601DateFormatter *fmt = [[NSISO8601DateFormatter alloc] init];
            res[@"expiry"] = [fmt stringFromDate:[NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)secs]];
        }
    }
    if (authStatusJson.length) {
        NSDictionary *statusObj = [NSJSONSerialization JSONObjectWithData:[authStatusJson dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        if ([statusObj isKindOfClass:[NSDictionary class]]) {
            NSString *em = statusObj[@"email"];
            if ([em isKindOfClass:[NSString class]] && em.length > 0) {
                res[@"email"] = [em stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            }
        }
    }
    return res;
}

- (BOOL)writeSqliteTokenValue:(NSString *)encoded {
    NSString *dbPath = [self ideStateDbPath];
    if (![[NSFileManager defaultManager] fileExistsAtPath:dbPath]) return YES; // Not installed / no DB yet

    sqlite3 *db = NULL;
    if (sqlite3_open([dbPath UTF8String], &db) != SQLITE_OK) {
        if (db) sqlite3_close(db);
        return NO;
    }
    sqlite3_busy_timeout(db, 3000);
    sqlite3_stmt *stmt = NULL;
    BOOL ok = NO;
    if (sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO ItemTable (key, value) VALUES (?, ?)", -1, &stmt, NULL) == SQLITE_OK) {
        sqlite3_bind_text(stmt, 1, [kSqliteOAuthKey UTF8String], -1, SQLITE_STATIC);
        sqlite3_bind_text(stmt, 2, [encoded UTF8String], -1, SQLITE_TRANSIENT);
        ok = (sqlite3_step(stmt) == SQLITE_DONE);
        sqlite3_finalize(stmt);
    }
    sqlite3_close(db);
    return ok;
}

#pragma mark - Process Management (Antigravity.app)

- (BOOL)isAntigravityRunning {
    for (NSRunningApplication *app in [[NSWorkspace sharedWorkspace] runningApplications]) {
        NSString *bundlePath = app.bundleURL.path ?: @"";
        if ([bundlePath containsString:@"Antigravity.app"]) {
            return YES;
        }
    }
    return NO;
}

- (BOOL)isLanguageServerRunning {
    NSTask *task = [[NSTask alloc] init];
    task.launchPath = @"/usr/bin/pgrep";
    task.arguments = @[@"-f", @"/Applications/Antigravity.app/Contents/Resources/bin/language_server"];
    task.standardOutput = [NSPipe pipe];
    task.standardError = [NSPipe pipe];
    @try {
        [task launch];
        [task waitUntilExit];
        return task.terminationStatus == 0;
    } @catch (NSException *e) {}
    return NO;
}

- (BOOL)quitAntigravityIfRunning {
    NSTask *task = [[NSTask alloc] init];
    task.launchPath = @"/usr/bin/osascript";
    task.arguments = @[@"-e", @"if application \"Antigravity\" is running then quit app \"Antigravity\""];
    task.standardOutput = [NSPipe pipe];
    task.standardError = [NSPipe pipe];
    @try { [task launch]; [task waitUntilExit]; } @catch (NSException *e) {}

    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:6.0];
    while ([[NSDate date] compare:deadline] == NSOrderedAscending) {
        if (![self isAntigravityRunning]) break;
        [NSThread sleepForTimeInterval:0.25];
    }
    if ([self isAntigravityRunning]) {
        return NO;
    }

    // Ensure child language_server process has exited before modifying Keychain/token files
    NSDate *lsSoftDeadline = [NSDate dateWithTimeIntervalSinceNow:1.5];
    while ([[NSDate date] compare:lsSoftDeadline] == NSOrderedAscending) {
        if (![self isLanguageServerRunning]) return YES;
        [NSThread sleepForTimeInterval:0.2];
    }
    if ([self isLanguageServerRunning]) {
        NSTask *killTask = [[NSTask alloc] init];
        killTask.launchPath = @"/usr/bin/pkill";
        killTask.arguments = @[@"-TERM", @"-f", @"/Applications/Antigravity.app/Contents/Resources/bin/language_server"];
        killTask.standardOutput = [NSPipe pipe];
        killTask.standardError = [NSPipe pipe];
        @try { [killTask launch]; [killTask waitUntilExit]; } @catch (NSException *e) {}

        NSDate *lsHardDeadline = [NSDate dateWithTimeIntervalSinceNow:1.5];
        while ([[NSDate date] compare:lsHardDeadline] == NSOrderedAscending) {
            if (![self isLanguageServerRunning]) return YES;
            [NSThread sleepForTimeInterval:0.2];
        }
    }
    return YES;
}

- (NSDictionary *)relaunchAntigravity {
    NSString *target = @"/Applications/Antigravity.app";
    if (![[NSFileManager defaultManager] fileExistsAtPath:target]) {
        return @{@"success": @NO, @"error": [self locVi:@"Không tìm thấy Antigravity.app trong /Applications." en:@"Antigravity.app not found in /Applications."]};
    }

    NSTask *task = [[NSTask alloc] init];
    task.launchPath = @"/usr/bin/open";
    task.arguments = @[target];
    NSMutableDictionary *env = [[NSProcessInfo processInfo].environment mutableCopy];
    for (NSString *key in [env allKeys]) {
        if ([key hasPrefix:@"ELECTRON_"] || [key hasPrefix:@"VSCODE_"] || [key hasPrefix:@"ANTIGRAVITY_"] || [key hasPrefix:@"JETSKI_"] || [key hasPrefix:@"AGY_"]) {
            [env removeObjectForKey:key];
        }
    }
    task.environment = env;
    @try {
        [task launch];
        [task waitUntilExit];
        return @{@"success": @(task.terminationStatus == 0)};
    } @catch (NSException *e) {
        return @{@"success": @NO, @"error": e.reason ?: [self locVi:@"Không thể mở Antigravity." en:@"Failed to launch Antigravity."]};
    }
}

#pragma mark - Synchronous HTTP Helpers (NSURLSession)

- (NSDictionary *)syncHttpRequest:(NSURLRequest *)request error:(NSString **)outError {
    NSInteger maxAttempts = 3;
    NSError *lastErr = nil;
    NSHTTPURLResponse *httpResp = nil;
    NSData *respData = nil;
    BOOL timedOut = NO;

    for (NSInteger attempt = 0; attempt < maxAttempts; attempt++) {
        if (attempt > 0) {
            [NSThread sleepForTimeInterval:0.7];
        }
        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        __block NSData *attemptData = nil;
        __block NSHTTPURLResponse *attemptResp = nil;
        __block NSError *attemptErr = nil;

        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.timeoutIntervalForRequest = 20.0;
        NSURLSession *session = [NSURLSession sessionWithConfiguration:cfg];

        [[session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            attemptData = data;
            attemptResp = (NSHTTPURLResponse *)response;
            attemptErr = error;
            dispatch_semaphore_signal(sem);
        }] resume];

        long waitRes = dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(22 * NSEC_PER_SEC)));
        [session invalidateAndCancel];

        if (waitRes != 0) {
            timedOut = YES;
            lastErr = nil;
            continue;
        }
        timedOut = NO;
        if (!attemptErr) {
            respData = attemptData;
            httpResp = attemptResp;
            lastErr = nil;
            break;
        }
        lastErr = attemptErr;
        NSInteger code = attemptErr.code;
        BOOL isTransient = (code == NSURLErrorNotConnectedToInternet ||
                            code == NSURLErrorNetworkConnectionLost ||
                            code == NSURLErrorTimedOut ||
                            code == NSURLErrorCannotFindHost ||
                            code == NSURLErrorDNSLookupFailed);
        if (!isTransient) break;
    }

    if (timedOut) {
        if (outError) *outError = [self locVi:@"Yêu cầu quá thời gian chờ (timeout)." en:@"Request timed out."];
        return nil;
    }
    if (lastErr) {
        NSString *msg = lastErr.localizedDescription ?: [self locVi:@"Lỗi kết nối mạng." en:@"Network connection error."];
        NSString *host = [[request.URL host] lowercaseString] ?: @"";
        BOOL isLanHost = ([host hasPrefix:@"192.168."] || [host hasPrefix:@"10."] || [host hasPrefix:@"172."] || [host hasSuffix:@".local"]);
        if (lastErr.code == NSURLErrorNotConnectedToInternet && isLanHost) {
            msg = [msg stringByAppendingString:[self locVi:@" (Kiểm tra: Cài đặt hệ thống → Quyền riêng tư & Bảo mật → Mạng cục bộ → bật AntigravitySwitcher)"
                                                        en:@" (Check: System Settings → Privacy & Security → Local Network → enable AntigravitySwitcher)"]];
        }
        if (outError) *outError = msg;
        return nil;
    }
    NSInteger status = httpResp ? httpResp.statusCode : 0;
    NSDictionary *json = respData ? [NSJSONSerialization JSONObjectWithData:respData options:0 error:nil] : nil;
    NSString *bodyText = respData ? [[NSString alloc] initWithData:respData encoding:NSUTF8StringEncoding] : @"";
    NSString *etag = httpResp ? ([httpResp valueForHTTPHeaderField:@"ETag"] ?: @"") : @"";
    return @{
        @"status": @(status),
        @"json": json ?: [NSNull null],
        @"body": bodyText ?: @"",
        @"etag": etag
    };
}

- (NSDictionary *)refreshAccessToken:(NSString *)refreshToken error:(NSString **)outError needsRelogin:(BOOL *)outRelogin {
    if (outRelogin) *outRelogin = NO;
    NSString *fp = [self tokenFingerprint:refreshToken];
    NSDictionary *cached = self.accessTokenCache[fp];
    if (cached && [cached[@"expires_at"] compare:[NSDate dateWithTimeIntervalSinceNow:60]] == NSOrderedDescending) {
        return cached;
    }

    NSDictionary *live = [self readLiveAntigravitySession];
    if (live[@"refresh_token"] && [[self tokenFingerprint:live[@"refresh_token"]] isEqualToString:fp] && [live[@"access_token"] length] > 0) {
        NSISO8601DateFormatter *fmt = [[NSISO8601DateFormatter alloc] init];
        NSDate *expDate = [fmt dateFromString:live[@"expiry"] ?: @""] ?: [NSDate dateWithTimeIntervalSinceNow:1800];
        if ([expDate compare:[NSDate dateWithTimeIntervalSinceNow:60]] == NSOrderedDescending) {
            NSDictionary *liveSession = @{
                @"access_token": live[@"access_token"],
                @"refresh_token": live[@"refresh_token"],
                @"expiry": live[@"expiry"] ?: [self iso8601AfterSeconds:1800],
                @"expires_at": expDate,
                @"id_token": live[@"id_token"] ?: @""
            };
            self.accessTokenCache[fp] = liveSession;
            return liveSession;
        }
    }

    if (outError) *outError = [self locVi:@"Phiên của tài khoản này đang chờ Antigravity làm mới (chỉ làm mới được tài khoản đang mở)." en:@"This account's session is waiting for Antigravity to refresh (only the active account can refresh)."];
    return nil;
}

- (NSString *)fetchUserEmailWithAccessToken:(NSString *)accessToken error:(NSString **)outError {
    NSURL *url = [NSURL URLWithString:@"https://www.googleapis.com/oauth2/v2/userinfo"];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    [req setValue:[NSString stringWithFormat:@"Bearer %@", accessToken] forHTTPHeaderField:@"Authorization"];

    NSString *httpErr = nil;
    NSDictionary *resp = [self syncHttpRequest:req error:&httpErr];
    NSDictionary *json = [resp[@"json"] isKindOfClass:[NSDictionary class]] ? resp[@"json"] : nil;
    NSString *email = json[@"email"];
    if ([email isKindOfClass:[NSString class]] && email.length > 0) {
        return [email stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
    if (outError) *outError = httpErr ?: [self locVi:@"Không lấy được email tài khoản từ Google." en:@"Could not fetch user email from Google."];
    return nil;
}

- (NSString *)antigravityUserAgent {
    NSString *cliVer = @"1.5.23";
    NSString *verFile = [NSHomeDirectory() stringByAppendingPathComponent:@".gemini/bin/agy.version.json"];
    NSData *vData = [NSData dataWithContentsOfFile:verFile];
    if (vData) {
        NSDictionary *vJson = [NSJSONSerialization JSONObjectWithData:vData options:0 error:nil];
        if ([vJson[@"version"] isKindOfClass:[NSString class]] && [vJson[@"version"] length] > 0) {
            cliVer = vJson[@"version"];
        }
    }
#if defined(__arm64__) || defined(__aarch64__)
    NSString *arch = @"arm64";
#else
    NSString *arch = @"x86_64";
#endif
    return [NSString stringWithFormat:@"antigravity/cli/%@ (aidev_client; os_type=darwin; arch=%@; cl=1035033525; auth_method=consumer)", cliVer, arch];
}

- (NSString *)antigravityClientVersion {
    NSDictionary *plist = [NSDictionary dictionaryWithContentsOfFile:@"/Applications/Antigravity.app/Contents/Info.plist"];
    NSString *ver = plist[@"CFBundleShortVersionString"];
    return ([ver isKindOfClass:[NSString class]] && ver.length > 0) ? ver : @"2.37.0";
}

- (NSDictionary *)postCloudCode:(NSArray<NSString *> *)endpoints accessToken:(NSString *)accessToken body:(NSDictionary *)body outError:(NSString **)outError {
    NSData *bodyData = [NSJSONSerialization dataWithJSONObject:body ?: @{} options:0 error:nil];
    NSString *ua = [self antigravityUserAgent];
    NSString *lastErr = @"No response";
    for (NSString *endpoint in endpoints) {
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:endpoint]];
        req.HTTPMethod = @"POST";
        [req setValue:[NSString stringWithFormat:@"Bearer %@", accessToken] forHTTPHeaderField:@"Authorization"];
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        [req setValue:ua forHTTPHeaderField:@"User-Agent"];
        req.HTTPBody = bodyData;

        NSString *httpErr = nil;
        NSDictionary *resp = [self syncHttpRequest:req error:&httpErr];
        if (!resp) {
            lastErr = httpErr ?: @"Network error";
            continue;
        }
        NSInteger status = [resp[@"status"] integerValue];
        if (status >= 200 && status < 300 && [resp[@"json"] isKindOfClass:[NSDictionary class]]) {
            return resp[@"json"];
        }
        lastErr = [NSString stringWithFormat:@"HTTP %ld", (long)status];
    }
    if (outError) *outError = lastErr;
    return nil;
}

- (NSDictionary *)fetchQuotaSnapshot:(NSString *)accessToken {
    NSArray *tierHosts = @[
        @"https://daily-cloudcode-pa.googleapis.com/v1internal:loadCodeAssist",
        @"https://daily-cloudcode-pa.sandbox.googleapis.com/v1internal:loadCodeAssist",
        @"https://cloudcode-pa.googleapis.com/v1internal:loadCodeAssist"
    ];
    NSArray *catalogHosts = @[
        @"https://daily-cloudcode-pa.googleapis.com/v1internal:fetchAvailableModels",
        @"https://daily-cloudcode-pa.sandbox.googleapis.com/v1internal:fetchAvailableModels",
        @"https://cloudcode-pa.googleapis.com/v1internal:fetchAvailableModels"
    ];
    NSArray *summaryHosts = @[
        @"https://daily-cloudcode-pa.googleapis.com/v1internal:retrieveUserQuotaSummary",
        @"https://daily-cloudcode-pa.sandbox.googleapis.com/v1internal:retrieveUserQuotaSummary",
        @"https://cloudcode-pa.googleapis.com/v1internal:retrieveUserQuotaSummary"
    ];

    NSDictionary *assistBody = @{
        @"metadata": @{
            @"ideName": @"antigravity",
            @"ideType": @"ANTIGRAVITY",
            @"ideVersion": [self antigravityClientVersion]
        }
    };
    NSString *assistErr = nil;
    NSDictionary *assistJson = [self postCloudCode:tierHosts accessToken:accessToken body:assistBody outError:&assistErr];

    NSString *tier = nil;
    NSString *projectId = nil;
    if (assistJson) {
        if ([assistJson[@"paidTier"][@"id"] isKindOfClass:[NSString class]]) {
            tier = assistJson[@"paidTier"][@"id"];
        } else if ([assistJson[@"currentTier"][@"id"] isKindOfClass:[NSString class]]) {
            tier = assistJson[@"currentTier"][@"id"];
        }
        if ([assistJson[@"cloudaicompanionProject"] isKindOfClass:[NSString class]]) {
            projectId = assistJson[@"cloudaicompanionProject"];
        } else if ([assistJson[@"cloudaicompanionProject"] isKindOfClass:[NSDictionary class]]) {
            projectId = assistJson[@"cloudaicompanionProject"][@"id"];
        }
    }

    NSDictionary *modelReq = projectId.length ? @{@"project": projectId} : @{};
    NSString *catalogErr = nil;
    NSDictionary *catalogJson = [self postCloudCode:catalogHosts accessToken:accessToken body:modelReq outError:&catalogErr];
    if (projectId.length > 0 && (!catalogJson || ![catalogJson[@"models"] isKindOfClass:[NSDictionary class]] || [catalogJson[@"models"] count] == 0)) {
        NSString *retryErr = nil;
        NSDictionary *retryCatalog = [self postCloudCode:catalogHosts accessToken:accessToken body:@{} outError:&retryErr];
        if (retryCatalog && [retryCatalog[@"models"] isKindOfClass:[NSDictionary class]] && [retryCatalog[@"models"] count] > 0) {
            catalogJson = retryCatalog;
            catalogErr = nil;
        } else if (retryErr && !catalogErr) {
            catalogErr = retryErr;
        }
    }

    NSString *summaryErr = nil;
    NSDictionary *summaryJson = [self postCloudCode:summaryHosts accessToken:accessToken body:modelReq outError:&summaryErr];
    if (projectId.length > 0 && (!summaryJson || ![summaryJson[@"groups"] isKindOfClass:[NSArray class]] || [summaryJson[@"groups"] count] == 0)) {
        NSString *retryErr = nil;
        NSDictionary *retrySummary = [self postCloudCode:summaryHosts accessToken:accessToken body:@{} outError:&retryErr];
        if (retrySummary && [retrySummary[@"groups"] isKindOfClass:[NSArray class]] && [retrySummary[@"groups"] count] > 0) {
            summaryJson = retrySummary;
            summaryErr = nil;
        } else if (retryErr && !summaryErr) {
            summaryErr = retryErr;
        }
    }

    NSMutableArray *preferredOrder = [NSMutableArray array];
    NSArray *sorts = [catalogJson[@"agentModelSorts"] isKindOfClass:[NSArray class]] ? catalogJson[@"agentModelSorts"] : @[];
    for (NSDictionary *sortObj in sorts) {
        NSArray *groups = [sortObj[@"groups"] isKindOfClass:[NSArray class]] ? sortObj[@"groups"] : @[];
        for (NSDictionary *grp in groups) {
            NSArray *mids = [grp[@"modelIds"] isKindOfClass:[NSArray class]] ? grp[@"modelIds"] : @[];
            for (NSString *mid in mids) {
                if ([mid isKindOfClass:[NSString class]]) [preferredOrder addObject:mid];
            }
        }
    }

    NSMutableDictionary<NSString *, NSMutableDictionary *> *groupedByBaseName = [NSMutableDictionary dictionary];
    NSDictionary *models = [catalogJson[@"models"] isKindOfClass:[NSDictionary class]] ? catalogJson[@"models"] : nil;
    if (models) {
        NSArray *suffixes = @[@" (High)", @" (Medium)", @" (Low)", @" (XHigh)", @" (Extra High)", @" (Max)", @" (Minimal)"];
        for (NSString *modelId in models) {
            NSString *lowerId = [modelId lowercaseString];
            if ([lowerId hasPrefix:@"tab_"] || [lowerId hasPrefix:@"chat_"] ||
                [lowerId hasSuffix:@"-sonar"] || [lowerId hasSuffix:@"-tiered"] || [lowerId hasSuffix:@"-disabled"]) {
                continue;
            }
            NSDictionary *m = models[modelId];
            if (![m isKindOfClass:[NSDictionary class]]) continue;
            if ([m[@"disabled"] boolValue]) continue;
            if (preferredOrder.count > 0 && ![preferredOrder containsObject:modelId] && ![m[@"recommended"] boolValue]) {
                continue;
            }

            NSDictionary *qi = [m[@"quotaInfo"] isKindOfClass:[NSDictionary class]] ? m[@"quotaInfo"] : nil;
            NSNumber *remFrac = qi ? qi[@"remainingFraction"] : nil;
            NSString *resetAt = (qi && [qi[@"resetTime"] isKindOfClass:[NSString class]]) ? qi[@"resetTime"] : @"";
            BOOL hasCatalogQuota = ([remFrac isKindOfClass:[NSNumber class]] || resetAt.length > 0);
            if (!hasCatalogQuota && ![summaryJson[@"groups"] isKindOfClass:[NSArray class]]) {
                continue;
            }

            NSInteger pct = hasCatalogQuota
                ? ([remFrac isKindOfClass:[NSNumber class]] ? (NSInteger)llround([remFrac doubleValue] * 100.0) : 0)
                : 100;
            if (pct < 0) pct = 0;
            if (pct > 100) pct = 100;

            NSString *rawName = [m[@"displayName"] isKindOfClass:[NSString class]] ? m[@"displayName"] : modelId;
            NSString *baseName = rawName;
            for (NSString *suf in suffixes) {
                if ([baseName hasSuffix:suf]) {
                    baseName = [baseName substringToIndex:baseName.length - suf.length];
                    break;
                }
            }

            NSUInteger sortIdx = [preferredOrder indexOfObject:modelId];
            NSInteger rank = (sortIdx != NSNotFound) ? (NSInteger)sortIdx : ([m[@"recommended"] boolValue] ? 900 : 1000);

            NSMutableDictionary *existing = groupedByBaseName[baseName];
            if (!existing) {
                groupedByBaseName[baseName] = [@{
                    @"model_id": modelId,
                    @"model_name": baseName,
                    @"window": @"5h",
                    @"percent_remaining": @(pct),
                    @"reset_at": resetAt,
                    @"sort_rank": @(rank),
                    @"has_catalog_quota": @(hasCatalogQuota)
                } mutableCopy];
            } else {
                if (rank < [existing[@"sort_rank"] integerValue]) {
                    existing[@"sort_rank"] = @(rank);
                }
                if (hasCatalogQuota && ![existing[@"has_catalog_quota"] boolValue]) {
                    existing[@"percent_remaining"] = @(pct);
                    existing[@"reset_at"] = resetAt;
                    existing[@"has_catalog_quota"] = @YES;
                }
            }
        }
    }

    NSMutableArray *quotaRows = [[groupedByBaseName allValues] mutableCopy];

    // Overlay live pool/model quotas from retrieveUserQuotaSummary (fixes Claude/3rd-party showing 100% in catalog)
    NSArray *summaryGroups = [summaryJson[@"groups"] isKindOfClass:[NSArray class]] ? summaryJson[@"groups"] : @[];
    for (NSDictionary *grp in summaryGroups) {
        if (![grp isKindOfClass:[NSDictionary class]]) continue;
        NSString *gName = [grp[@"displayName"] isKindOfClass:[NSString class]] ? [grp[@"displayName"] lowercaseString] : @"";
        NSString *gDesc = [grp[@"description"] isKindOfClass:[NSString class]] ? [grp[@"description"] lowercaseString] : @"";
        NSArray *buckets = [grp[@"buckets"] isKindOfClass:[NSArray class]] ? grp[@"buckets"] : @[];
        NSDictionary *limitingBucket = nil;
        NSInteger limitingPct = 101;
        for (NSDictionary *b in buckets) {
            if (![b isKindOfClass:[NSDictionary class]] || [b[@"disabled"] boolValue]) continue;
            if (b[@"remainingFraction"] == nil && ![b[@"resetTime"] length]) continue;
            NSNumber *rf = b[@"remainingFraction"];
            NSInteger pct = [rf isKindOfClass:[NSNumber class]] ? (NSInteger)llround([rf doubleValue] * 100.0) : 0;
            if (pct < 0) pct = 0;
            if (pct > 100) pct = 100;
            if (!limitingBucket || pct < limitingPct) {
                limitingPct = pct;
                limitingBucket = b;
            }
        }
        if (!limitingBucket) continue;
        NSInteger bPct = limitingPct;
        NSString *bReset = [limitingBucket[@"resetTime"] isKindOfClass:[NSString class]] ? limitingBucket[@"resetTime"] : @"";

        BOOL isThirdPartyGroup = ([gName containsString:@"claude"] || [gName containsString:@"gpt"] || [gDesc containsString:@"claude"]);
        BOOL isGeminiGroup = ([gName containsString:@"gemini"] || [gDesc containsString:@"gemini"]);
        BOOL isGenericGroup = ([gName containsString:@"all model"] || [gName isEqualToString:@"all"] || [gName isEqualToString:@"quota"]);
        BOOL matchedAnyRow = NO;

        for (NSMutableDictionary *row in quotaRows) {
            NSString *rName = [row[@"model_name"] lowercaseString];
            NSString *rId = [row[@"model_id"] lowercaseString];
            BOOL matchesDesc = (gDesc.length > 0 && [gDesc containsString:rName]);
            BOOL matchesPool = (isThirdPartyGroup && ([rName containsString:@"claude"] || [rName containsString:@"gpt"] || [rId containsString:@"claude"])) ||
                               (isGeminiGroup && ([rName containsString:@"gemini"] || [rName containsString:@"orchestrator"] || [rId containsString:@"gemini"]));
            if (matchesDesc || matchesPool || isGenericGroup) {
                matchedAnyRow = YES;
                NSInteger curPct = [row[@"percent_remaining"] integerValue];
                BOOL hadCatalogQuota = [row[@"has_catalog_quota"] boolValue];
                if (!hadCatalogQuota || bPct < curPct || isThirdPartyGroup) {
                    row[@"percent_remaining"] = @(bPct);
                    if (bReset.length > 0) {
                        row[@"reset_at"] = bReset;
                    }
                }
                row[@"matched_summary"] = @YES;
            }
        }

        if (!matchedAnyRow) {
            NSString *displayTitle = ([grp[@"displayName"] isKindOfClass:[NSString class]] && [grp[@"displayName"] length] > 0)
                ? grp[@"displayName"]
                : @"Quota";
            [quotaRows addObject:[@{
                @"model_id": gName.length > 0 ? gName : @"quota",
                @"model_name": displayTitle,
                @"window": @"5h",
                @"percent_remaining": @(bPct),
                @"reset_at": bReset,
                @"sort_rank": @(500),
                @"has_catalog_quota": @NO,
                @"matched_summary": @YES
            } mutableCopy]];
        }
    }

    // Drop models that had neither catalog quotaInfo nor a matching summary group, and clean temporary flags
    NSMutableArray *filteredRows = [NSMutableArray array];
    for (NSMutableDictionary *row in quotaRows) {
        BOOL keep = [row[@"has_catalog_quota"] boolValue] || [row[@"matched_summary"] boolValue];
        if (!keep) continue;
        [row removeObjectForKey:@"has_catalog_quota"];
        [row removeObjectForKey:@"matched_summary"];
        [filteredRows addObject:row];
    }
    quotaRows = filteredRows;

    [quotaRows sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult r = [a[@"sort_rank"] compare:b[@"sort_rank"]];
        if (r != NSOrderedSame) return r;
        return [a[@"model_name"] compare:b[@"model_name"]];
    }];

    BOOL gotQuota = (quotaRows.count > 0);
    return @{
        @"success": @(gotQuota),
        @"error": gotQuota ? @"" : (catalogErr ?: summaryErr ?: assistErr ?: [self locVi:@"Google trả về dữ liệu quota rỗng." en:@"Empty quota response from Google"]),
        @"tier": tier ?: [NSNull null],
        @"quota": quotaRows
    };
}

#pragma mark - Local language_server Quota Reader (Antigravity 2.43+)

- (NSDictionary *)findActiveLanguageServerDaemon {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *daemonDir = [NSHomeDirectory() stringByAppendingPathComponent:@".gemini/antigravity/daemon"];
    NSArray<NSString *> *files = [fm contentsOfDirectoryAtPath:daemonDir error:nil];
    if (!files.count) return nil;

    NSMutableArray<NSDictionary *> *candidates = [NSMutableArray array];
    for (NSString *fname in files) {
        if (![fname hasPrefix:@"hub_"] || ![fname hasSuffix:@".json"]) continue;
        NSString *fullPath = [daemonDir stringByAppendingPathComponent:fname];
        NSDictionary *attrs = [fm attributesOfItemAtPath:fullPath error:nil];
        NSDate *mtime = attrs[NSFileModificationDate] ?: [NSDate distantPast];
        [candidates addObject:@{@"path": fullPath, @"mtime": mtime}];
    }
    [candidates sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [b[@"mtime"] compare:a[@"mtime"]];
    }];

    for (NSDictionary *cand in candidates) {
        NSData *data = [NSData dataWithContentsOfFile:cand[@"path"]];
        if (!data) continue;
        NSDictionary *obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (![obj isKindOfClass:[NSDictionary class]]) continue;
        pid_t pid = (pid_t)[obj[@"pid"] intValue];
        NSInteger httpPort = [obj[@"httpPort"] integerValue];
        NSString *csrf = [obj[@"csrfToken"] isKindOfClass:[NSString class]] ? obj[@"csrfToken"] : @"";
        if (pid <= 0 || httpPort <= 0 || !csrf.length) continue;
        if (kill(pid, 0) == 0) {
            return obj;
        }
    }
    return nil;
}

- (NSDictionary *)postLocalLanguageServer:(NSDictionary *)daemon method:(NSString *)method body:(NSDictionary *)body {
    NSInteger httpPort = [daemon[@"httpPort"] integerValue];
    NSString *csrf = daemon[@"csrfToken"];
    if (httpPort <= 0 || ![csrf length]) return nil;

    NSString *urlStr = [NSString stringWithFormat:@"http://127.0.0.1:%ld/exa.language_server_pb.LanguageServerService/%@", (long)httpPort, method];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:@"1" forHTTPHeaderField:@"Connect-Protocol-Version"];
    [req setValue:csrf forHTTPHeaderField:@"x-codeium-csrf-token"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body ?: @{} options:0 error:nil];
    req.timeoutInterval = 8.0;

    NSString *err = nil;
    NSDictionary *resp = [self syncHttpRequest:req error:&err];
    if (!resp || [resp[@"status"] integerValue] != 200) return nil;
    return [resp[@"json"] isKindOfClass:[NSDictionary class]] ? resp[@"json"] : nil;
}

- (NSDictionary *)fetchQuotaSnapshotFromLocalLanguageServerForEmail:(NSString *)targetEmail {
    NSDictionary *daemon = [self findActiveLanguageServerDaemon];
    if (!daemon) return nil;

    NSDictionary *statusResp = [self postLocalLanguageServer:daemon method:@"GetUserStatus" body:@{}];
    NSDictionary *userStatus = [statusResp[@"userStatus"] isKindOfClass:[NSDictionary class]] ? statusResp[@"userStatus"] : nil;
    NSString *liveEmail = [userStatus[@"email"] isKindOfClass:[NSString class]] ? userStatus[@"email"] : @"";
    if (targetEmail.length > 0 && liveEmail.length > 0 && ![[liveEmail lowercaseString] isEqualToString:[targetEmail lowercaseString]]) {
        return nil; // Don't attach active account's quota to a different account
    }

    NSString *tier = nil;
    if ([userStatus[@"userTier"][@"id"] isKindOfClass:[NSString class]] && [userStatus[@"userTier"][@"id"] length] > 0) {
        tier = userStatus[@"userTier"][@"id"];
    } else if ([userStatus[@"planStatus"][@"planInfo"][@"planName"] isKindOfClass:[NSString class]]) {
        tier = userStatus[@"planStatus"][@"planInfo"][@"planName"];
    }

    NSDictionary *summaryResp = [self postLocalLanguageServer:daemon method:@"RetrieveUserQuotaSummary" body:@{}];
    NSDictionary *inner = [summaryResp[@"response"] isKindOfClass:[NSDictionary class]] ? summaryResp[@"response"] : summaryResp;
    NSArray *groups = [inner[@"groups"] isKindOfClass:[NSArray class]] ? inner[@"groups"] : @[];
    if (groups.count == 0) return nil;

    NSMutableArray *quotaRows = [NSMutableArray array];
    NSInteger rank = 0;
    for (NSDictionary *grp in groups) {
        if (![grp isKindOfClass:[NSDictionary class]]) continue;
        NSString *gName = [grp[@"displayName"] isKindOfClass:[NSString class]] ? grp[@"displayName"] : @"Quota";
        NSArray *buckets = [grp[@"buckets"] isKindOfClass:[NSArray class]] ? grp[@"buckets"] : @[];
        for (NSDictionary *b in buckets) {
            if (![b isKindOfClass:[NSDictionary class]]) continue;
            if ([b[@"disabled"] boolValue]) continue; // Skip disabled 5h bucket when weekly is exhausted
            NSNumber *rf = b[@"remainingFraction"];
            NSString *resetAt = [b[@"resetTime"] isKindOfClass:[NSString class]] ? b[@"resetTime"] : @"";
            if (![rf isKindOfClass:[NSNumber class]] && !resetAt.length) continue;
            NSInteger pct = [rf isKindOfClass:[NSNumber class]] ? (NSInteger)llround([rf doubleValue] * 100.0) : 0;
            if (pct < 0) pct = 0;
            if (pct > 100) pct = 100;

            NSString *window = [b[@"window"] isKindOfClass:[NSString class]] ? b[@"window"] : @"";
            NSString *bucketId = [b[@"bucketId"] isKindOfClass:[NSString class]] ? b[@"bucketId"] : gName;
            NSString *winLabel = [window isEqualToString:@"weekly"] ? @"Weekly" : ([window isEqualToString:@"5h"] ? @"5h" : window);
            NSString *displayName = winLabel.length > 0 ? [NSString stringWithFormat:@"%@ · %@", gName, winLabel] : gName;

            [quotaRows addObject:@{
                @"model_id": bucketId,
                @"model_name": displayName,
                @"window": window,
                @"percent_remaining": @(pct),
                @"reset_at": resetAt,
                @"sort_rank": @(rank++)
            }];
        }
    }

    if (quotaRows.count == 0) return nil;
    return @{
        @"success": @YES,
        @"email": liveEmail,
        @"tier": tier ?: [NSNull null],
        @"quota": quotaRows,
        @"source": @"language_server"
    };
}

#pragma mark - Tier & Model Priority Engine

- (NSString *)classifyAccountTierKey:(NSDictionary *)acc {
    NSString *override = [acc[@"tier_override"] isKindOfClass:[NSString class]] ? [acc[@"tier_override"] lowercaseString] : @"";
    if (override.length > 0 && ![override isEqualToString:@"auto"]) {
        return override;
    }
    NSString *tier = [acc[@"tier"] isKindOfClass:[NSString class]] ? [acc[@"tier"] lowercaseString] : @"";
    NSString *label = [acc[@"label"] isKindOfClass:[NSString class]] ? [acc[@"label"] lowercaseString] : @"";
    if ([tier containsString:@"ultra"] || [tier containsString:@"helium"] || [label containsString:@"ultra"]) {
        return @"ultra";
    }
    if ([tier containsString:@"trial"] || [label containsString:@"trial"]) {
        return @"pro_trial";
    }
    if ([tier containsString:@"pro"] || [tier containsString:@"paid"] || [tier containsString:@"premium"] || [tier containsString:@"advanced"]) {
        return @"pro_paid";
    }
    return @"free";
}

- (NSInteger)effectivePercentForQuotaRow:(NSDictionary *)q now:(NSDate *)now formatter:(NSISO8601DateFormatter *)fmt {
    NSInteger pct = [q[@"percent_remaining"] integerValue];
    NSString *resetAt = [q[@"reset_at"] isKindOfClass:[NSString class]] ? q[@"reset_at"] : @"";
    if (resetAt.length > 0) {
        NSDate *resetDate = [fmt dateFromString:resetAt];
        if (resetDate && [resetDate compare:now] != NSOrderedDescending) {
            return 100;
        }
    }
    return pct;
}

- (NSDictionary *)bestModelForAccount:(NSDictionary *)acc modelPriority:(NSArray<NSString *> *)modelPriority minPercent:(NSInteger)minPercent {
    NSArray *quota = [acc[@"quota"] isKindOfClass:[NSArray class]] ? acc[@"quota"] : @[];
    if (quota.count == 0) {
        return @{@"has_quota": @YES, @"unknown": @YES};
    }

    NSDate *now = [NSDate date];
    NSISO8601DateFormatter *fmt = [[NSISO8601DateFormatter alloc] init];
    BOOL foundPriorityModel = NO;
    for (NSInteger pIdx = 0; pIdx < (NSInteger)modelPriority.count; pIdx++) {
        NSString *kw = [modelPriority[pIdx] lowercaseString];
        if (!kw.length) continue;
        NSDictionary *bestMatch = nil;
        NSInteger bestPct = -1;
        for (NSDictionary *q in quota) {
            NSString *mName = [q[@"model_name"] isKindOfClass:[NSString class]] ? [q[@"model_name"] lowercaseString] : @"";
            NSString *mId = [q[@"model_id"] isKindOfClass:[NSString class]] ? [q[@"model_id"] lowercaseString] : @"";
            if ([mName containsString:kw] || [mId containsString:kw]) {
                foundPriorityModel = YES;
                NSInteger pct = [self effectivePercentForQuotaRow:q now:now formatter:fmt];
                if (pct > minPercent && pct > bestPct) {
                    bestPct = pct;
                    bestMatch = q;
                }
            }
        }
        if (bestMatch) {
            return @{
                @"has_quota": @YES,
                @"priority_index": @(pIdx),
                @"model_name": bestMatch[@"model_name"] ?: kw,
                @"percent_remaining": @(bestPct)
            };
        }
    }

    if (foundPriorityModel) {
        return @{@"has_quota": @NO};
    }

    // Fallback: only if account has none of the priority models
    NSDictionary *fallback = nil;
    NSInteger fallbackPct = -1;
    for (NSDictionary *q in quota) {
        NSInteger pct = [self effectivePercentForQuotaRow:q now:now formatter:fmt];
        if (pct > minPercent && pct > fallbackPct) {
            fallbackPct = pct;
            fallback = q;
        }
    }
    if (fallback) {
        return @{
            @"has_quota": @YES,
            @"priority_index": @(modelPriority.count),
            @"model_name": fallback[@"model_name"] ?: @"",
            @"percent_remaining": @(fallbackPct)
        };
    }

    return @{@"has_quota": @NO};
}

- (NSInteger)accountPriority:(NSDictionary *)acc {
    NSNumber *p = acc[@"priority"];
    if ([p isKindOfClass:[NSNumber class]]) {
        NSInteger val = [p integerValue];
        if (val >= 1 && val <= 5) return val;
    }
    return 3; // Normal default
}

- (NSDictionary *)evaluatePriorityRecommendationWithStore:(NSDictionary *)store {
    NSDictionary *settings = [self loadSettingsDict];
    NSArray *tierPriority = [settings[@"tier_priority"] isKindOfClass:[NSArray class]] ? settings[@"tier_priority"] : @[@"ultra", @"pro_paid", @"pro_trial", @"free"];
    NSArray *modelPriority = [settings[@"model_priority"] isKindOfClass:[NSArray class]] ? settings[@"model_priority"] : @[@"neon", @"hydrogen"];
    NSString *modelMode = [settings[@"model_mode"] isKindOfClass:[NSString class]] ? settings[@"model_mode"] : @"medium";
    NSInteger threshold = settings[@"auto_switch_threshold_percent"] ? [settings[@"auto_switch_threshold_percent"] integerValue] : 10;
    if (threshold < 0) threshold = 0;
    if (threshold > 50) threshold = 50;

    NSArray *accounts = [store[@"accounts"] isKindOfClass:[NSArray class]] ? store[@"accounts"] : @[];
    NSString *currentId = [store[@"current_account_id"] isKindOfClass:[NSString class]] ? store[@"current_account_id"] : nil;

    NSDictionary *currentAcc = nil;
    NSDictionary *currentEval = nil;
    for (NSDictionary *acc in accounts) {
        if ([acc[@"id"] isEqualToString:currentId]) {
            currentAcc = acc;
            currentEval = [self bestModelForAccount:acc modelPriority:modelPriority minPercent:threshold];
            break;
        }
    }

    BOOL currentHasQuota = currentAcc && ![currentAcc[@"needs_relogin"] boolValue] && [currentEval[@"has_quota"] boolValue];

    // Sort candidates by account priority (1..5), then tier priority, then model priority index, then highest remaining %
    NSMutableArray *candidates = [NSMutableArray array];
    for (NSDictionary *acc in accounts) {
        if ([acc[@"needs_relogin"] boolValue]) continue;
        NSDictionary *eval = [self bestModelForAccount:acc modelPriority:modelPriority minPercent:threshold];
        if (![eval[@"has_quota"] boolValue]) continue;
        NSString *tierKey = [self classifyAccountTierKey:acc];
        NSUInteger tierRank = [tierPriority indexOfObject:tierKey];
        if (tierRank == NSNotFound) tierRank = tierPriority.count;
        [candidates addObject:@{
            @"account": acc,
            @"acc_priority": @([self accountPriority:acc]),
            @"tier_key": tierKey,
            @"tier_rank": @(tierRank),
            @"eval": eval
        }];
    }

    [candidates sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult r0 = [a[@"acc_priority"] compare:b[@"acc_priority"]];
        if (r0 != NSOrderedSame) return r0;
        NSComparisonResult r1 = [a[@"tier_rank"] compare:b[@"tier_rank"]];
        if (r1 != NSOrderedSame) return r1;
        NSInteger pA = a[@"eval"][@"priority_index"] ? [a[@"eval"][@"priority_index"] integerValue] : 999;
        NSInteger pB = b[@"eval"][@"priority_index"] ? [b[@"eval"][@"priority_index"] integerValue] : 999;
        if (pA != pB) return pA < pB ? NSOrderedAscending : NSOrderedDescending;
        NSInteger pctA = [a[@"eval"][@"percent_remaining"] integerValue];
        NSInteger pctB = [b[@"eval"][@"percent_remaining"] integerValue];
        if (pctA != pctB) return pctA > pctB ? NSOrderedAscending : NSOrderedDescending;
        return NSOrderedSame;
    }];

    NSDictionary *best = candidates.firstObject;
    NSInteger currentAccPriority = currentAcc ? [self accountPriority:currentAcc] : 999;
    NSInteger bestAccPriority = best ? [best[@"acc_priority"] integerValue] : 999;
    BOOL hasHigherPriorityAvailable = (best != nil && bestAccPriority < currentAccPriority);
    BOOL shouldSwitch = ((!currentHasQuota || hasHigherPriorityAvailable) && best != nil && ![best[@"account"][@"id"] isEqualToString:currentId]);

    NSMutableDictionary *rec = [NSMutableDictionary dictionary];
    rec[@"model_mode"] = modelMode;
    rec[@"current_has_quota"] = @(currentHasQuota);
    rec[@"should_switch"] = @(shouldSwitch);
    if (currentHasQuota && currentEval[@"model_name"]) {
        rec[@"active_model"] = currentEval[@"model_name"];
        rec[@"active_model_percent"] = currentEval[@"percent_remaining"] ?: @0;
    }
    if (best) {
        rec[@"recommended_account_id"] = best[@"account"][@"id"];
        rec[@"recommended_email"] = best[@"account"][@"email"];
        rec[@"recommended_tier"] = best[@"tier_key"];
        if (best[@"eval"][@"model_name"]) {
            rec[@"recommended_model"] = best[@"eval"][@"model_name"];
            rec[@"recommended_model_percent"] = best[@"eval"][@"percent_remaining"] ?: @0;
        }
    }
    return rec;
}

- (NSDictionary *)smartSwitch {
    NSDictionary *rec = nil;
    @synchronized (self.storeLock) {
        NSDictionary *store = [self loadAccountsStoreLocked];
        rec = [self evaluatePriorityRecommendationWithStore:store];
    }
    NSString *targetId = rec[@"recommended_account_id"];
    if (!targetId.length) {
        return @{@"success": @NO, @"error": [self locVi:@"Không tìm thấy tài khoản nào còn quota khả dụng." en:@"No account with available quota found."]};
    }
    return [self switchToAccount:targetId];
}

#pragma mark - Public Controller Methods

- (BOOL)autoImportIfNewSession {
    NSDictionary *settings = [self loadSettingsDict];
    if (![settings[@"auto_import_new_session"] boolValue]) return NO;

    NSDictionary *live = [self readLiveAntigravitySession];
    NSString *rt = live[@"refresh_token"];
    if (!rt.length) return NO;

    NSString *liveFp = [self tokenFingerprint:rt];
    BOOL exists = NO;
    @synchronized (self.storeLock) {
        NSDictionary *store = [self loadAccountsStoreLocked];
        for (NSDictionary *acc in store[@"accounts"]) {
            if ([acc[@"token_fingerprint"] isEqualToString:liveFp]) {
                exists = YES;
                break;
            }
        }
    }
    if (exists || [self.lastAutoImportAttemptFp isEqualToString:liveFp]) {
        return NO;
    }
    self.lastAutoImportAttemptFp = liveFp;
    NSDictionary *res = [self importCurrentSession];
    return [res[@"success"] boolValue];
}

- (NSDictionary *)listAccounts {
    [self autoImportIfNewSession];
    @synchronized (self.storeLock) {
        NSMutableDictionary *store = [self loadAccountsStoreLocked];
        // Align current_account_id with live session fingerprint if possible
        NSDictionary *live = [self readLiveAntigravitySession];
        if (live[@"refresh_token"]) {
            NSString *liveFp = [self tokenFingerprint:live[@"refresh_token"]];
            for (NSDictionary *acc in store[@"accounts"]) {
                if ([acc[@"token_fingerprint"] isEqualToString:liveFp]) {
                    store[@"current_account_id"] = acc[@"id"];
                    [self saveAccountsStoreLocked:store];
                    break;
                }
            }
        }
        NSDictionary *rec = [self evaluatePriorityRecommendationWithStore:store];
        return @{
            @"success": @YES,
            @"accounts": store[@"accounts"] ?: @[],
            @"current_account_id": store[@"current_account_id"] ?: [NSNull null],
            @"ide_running": @([self isAntigravityRunning]),
            @"recommendation": rec
        };
    }
}

- (NSString *)localMachineDisplayName {
    NSString *name = [NSProcessInfo processInfo].hostName ?: @"Mac";
    if ([[name lowercaseString] hasSuffix:@".local"]) {
        name = [name substringToIndex:name.length - 6];
    }
    name = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return name.length > 0 ? name : @"Mac";
}

- (NSString *)accountNewestTimestamp:(NSDictionary *)acc {
    NSString *best = @"";
    for (NSString *k in @[@"updated_at", @"quota_refreshed_at", @"last_used_at", @"created_at"]) {
        NSString *v = [acc[k] isKindOfClass:[NSString class]] ? acc[k] : @"";
        if (v.length > 0 && [v compare:best] == NSOrderedDescending) {
            best = v;
        }
    }
    return best;
}

- (NSDictionary *)mergeTwoWayAccountsLocked:(NSMutableDictionary *)store
                            incomingEntries:(NSArray *)incoming
                            incomingDeleted:(NSDictionary *)inDeleted
                              remoteMachine:(NSString *)remoteMachine {
    NSString *localMachine = [self localMachineDisplayName];
    NSString *peerLabel = remoteMachine.length > 0 ? remoteMachine : @"Peer Mac";

    // Merge deletion tombstones (newest ISO8601 wins)
    NSMutableDictionary *mergedDeleted = [store[@"deleted_accounts"] isKindOfClass:[NSDictionary class]]
        ? [store[@"deleted_accounts"] mutableCopy]
        : [NSMutableDictionary dictionary];
    if ([inDeleted isKindOfClass:[NSDictionary class]]) {
        for (NSString *key in inDeleted.allKeys) {
            NSString *em = [key lowercaseString];
            NSString *ts = [inDeleted[key] isKindOfClass:[NSString class]] ? inDeleted[key] : @"";
            NSString *cur = [mergedDeleted[em] isKindOfClass:[NSString class]] ? mergedDeleted[em] : @"";
            if (ts.length > 0 && [ts compare:cur] == NSOrderedDescending) {
                mergedDeleted[em] = ts;
            }
        }
    }

    NSMutableDictionary<NSString *, NSMutableDictionary *> *accMap = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSMutableDictionary *> *sessMap = [NSMutableDictionary dictionary];
    NSArray *oldAccounts = [store[@"accounts"] isKindOfClass:[NSArray class]] ? store[@"accounts"] : @[];
    for (NSDictionary *acc in oldAccounts) {
        NSString *em = [acc[@"email"] isKindOfClass:[NSString class]] ? [acc[@"email"] lowercaseString] : @"";
        if (!em.length) continue;
        NSMutableDictionary *mut = [acc mutableCopy];
        if (![mut[@"source_machine"] isKindOfClass:[NSString class]] || ![mut[@"source_machine"] length]) {
            mut[@"source_machine"] = localMachine;
        }
        NSDictionary *sess = [self vaultLoadSessionForAccountId:mut[@"id"]];
        if (sess[@"refresh_token"]) {
            accMap[em] = mut;
            sessMap[em] = [sess mutableCopy];
        }
    }

    NSInteger addedCount = 0;
    NSInteger updatedCount = 0;
    NSInteger removedCount = 0;
    NSISO8601DateFormatter *isoFmt = [[NSISO8601DateFormatter alloc] init];

    if ([incoming isKindOfClass:[NSArray class]]) {
        for (NSDictionary *entry in incoming) {
            NSDictionary *inAcc = entry[@"account"];
            NSDictionary *inSess = entry[@"session"];
            if (![inAcc isKindOfClass:[NSDictionary class]] || ![inSess isKindOfClass:[NSDictionary class]]) continue;
            NSString *email = inAcc[@"email"];
            NSString *rt = inSess[@"refresh_token"];
            if (![email isKindOfClass:[NSString class]] || !email.length || ![rt isKindOfClass:[NSString class]] || !rt.length) continue;
            NSString *emKey = [email lowercaseString];

            NSString *inTs = [self accountNewestTimestamp:inAcc];
            NSString *delTs = [mergedDeleted[emKey] isKindOfClass:[NSString class]] ? mergedDeleted[emKey] : @"";
            if (delTs.length > 0 && [delTs compare:inTs] == NSOrderedDescending) {
                continue; // Deleted more recently
            }

            NSMutableDictionary *cleanSess = [inSess mutableCopy];
            [cleanSess removeObjectForKey:@"writer_id"];

            NSMutableDictionary *inMut = [inAcc mutableCopy];
            if (![inMut[@"id"] isKindOfClass:[NSString class]] || ![inMut[@"id"] length]) {
                inMut[@"id"] = [[NSUUID UUID] UUIDString];
            }
            if (![inMut[@"source_machine"] isKindOfClass:[NSString class]] || ![inMut[@"source_machine"] length]) {
                inMut[@"source_machine"] = peerLabel;
            }
            inMut[@"token_fingerprint"] = [self tokenFingerprint:rt];

            NSMutableDictionary *existing = accMap[emKey];
            if (!existing) {
                accMap[emKey] = inMut;
                sessMap[emKey] = cleanSess;
                addedCount++;
            } else {
                NSString *localTs = [self accountNewestTimestamp:existing];
                NSString *keepId = existing[@"id"];
                if ([inTs compare:localTs] == NSOrderedDescending) {
                    NSString *fallbackSrc = existing[@"source_machine"];
                    inMut[@"id"] = keepId;
                    if (![inMut[@"source_machine"] length] && fallbackSrc.length > 0) {
                        inMut[@"source_machine"] = fallbackSrc;
                    }
                    accMap[emKey] = inMut;
                    updatedCount++;
                }
                NSDate *localExp = [isoFmt dateFromString:sessMap[emKey][@"expiry"] ?: @""] ?: [NSDate distantPast];
                NSDate *inExp = [isoFmt dateFromString:cleanSess[@"expiry"] ?: @""] ?: [NSDate distantPast];
                if ([inExp compare:localExp] == NSOrderedDescending) {
                    sessMap[emKey] = cleanSess;
                }
            }
        }
    }

    // Apply tombstones to local-only entries
    NSMutableSet *keepIds = [NSMutableSet set];
    NSMutableArray *finalAccounts = [NSMutableArray array];
    NSArray<NSString *> *sortedKeys = [[accMap allKeys] sortedArrayUsingSelector:@selector(compare:)];
    for (NSString *emKey in sortedKeys) {
        NSMutableDictionary *acc = accMap[emKey];
        NSString *accTs = [self accountNewestTimestamp:acc];
        NSString *delTs = [mergedDeleted[emKey] isKindOfClass:[NSString class]] ? mergedDeleted[emKey] : @"";
        if (delTs.length > 0 && [delTs compare:accTs] == NSOrderedDescending) {
            removedCount++;
            continue;
        }
        NSMutableDictionary *sess = sessMap[emKey];
        if (acc[@"id"] && sess[@"refresh_token"]) {
            [self vaultSaveSession:sess forAccountId:acc[@"id"]];
            [keepIds addObject:acc[@"id"]];
            [finalAccounts addObject:acc];
        }
    }

    // Clean removed vault keys
    for (NSDictionary *oldAcc in oldAccounts) {
        NSString *oid = oldAcc[@"id"];
        if (oid.length > 0 && ![keepIds containsObject:oid]) {
            [self vaultDeleteKey:oid];
        }
    }

    store[@"accounts"] = finalAccounts;
    store[@"deleted_accounts"] = mergedDeleted;
    NSString *curId = [store[@"current_account_id"] isKindOfClass:[NSString class]] ? store[@"current_account_id"] : nil;
    if (!curId || ![keepIds containsObject:curId]) {
        store[@"current_account_id"] = [NSNull null];
    }
    [self saveAccountsStoreLocked:store];

    return @{
        @"added": @(addedCount),
        @"updated": @(updatedCount),
        @"removed": @(removedCount),
        @"total": @(finalAccounts.count)
    };
}

- (NSDictionary *)importCurrentSession {
    NSDictionary *live = [self readLiveAntigravitySession];
    if (!live || !live[@"refresh_token"]) {
        return @{@"success": @NO, @"error": [self locVi:@"Không tìm thấy phiên đăng nhập Antigravity đang hoạt động trong Keychain hoặc database." en:@"No active Antigravity session found in Keychain or IDE database."]};
    }

    NSString *refreshToken = live[@"refresh_token"];
    NSString *accessToken = live[@"access_token"];
    NSString *email = live[@"email"];

    if (accessToken.length > 0) {
        NSString *fpInit = [self tokenFingerprint:refreshToken];
        NSISO8601DateFormatter *fmt = [[NSISO8601DateFormatter alloc] init];
        NSDate *expDate = [fmt dateFromString:live[@"expiry"] ?: @""] ?: [NSDate dateWithTimeIntervalSinceNow:1800];
        self.accessTokenCache[fpInit] = @{
            @"access_token": accessToken,
            @"refresh_token": refreshToken,
            @"expiry": live[@"expiry"] ?: [self iso8601AfterSeconds:1800],
            @"expires_at": expDate,
            @"id_token": @""
        };
    }

    if (!email.length && accessToken.length) {
        email = [self fetchUserEmailWithAccessToken:accessToken error:nil];
    }
    if (!email.length) {
        email = [NSString stringWithFormat:@"account-%@", [[self tokenFingerprint:refreshToken] substringToIndex:8]];
    }

    NSDictionary *snap = [self fetchQuotaSnapshotFromLocalLanguageServerForEmail:email];
    if (![snap[@"success"] boolValue]) {
        snap = accessToken.length ? [self fetchQuotaSnapshot:accessToken] : nil;
    }

    @synchronized (self.storeLock) {
        NSMutableDictionary *store = [self loadAccountsStoreLocked];
        NSMutableArray *accounts = store[@"accounts"];
        NSString *fp = [self tokenFingerprint:refreshToken];
        NSMutableDictionary *target = nil;

        for (NSUInteger i = 0; i < accounts.count; i++) {
            NSDictionary *acc = accounts[i];
            if ([acc[@"email"] isEqualToString:email] || [acc[@"token_fingerprint"] isEqualToString:fp]) {
                target = [acc mutableCopy];
                accounts[i] = target;
                break;
            }
        }
        if (!target) {
            target = [@{
                @"id": [[NSUUID UUID] UUIDString],
                @"email": email,
                @"created_at": [self iso8601Now],
                @"protected": @NO,
                @"label": [NSNull null]
            } mutableCopy];
            [accounts addObject:target];
        }

        target[@"email"] = email;
        target[@"token_fingerprint"] = fp;
        target[@"needs_relogin"] = @NO;
        target[@"last_error"] = [NSNull null];
        target[@"source_machine"] = [self localMachineDisplayName];
        target[@"updated_at"] = [self iso8601Now];
        if ([store[@"deleted_accounts"] isKindOfClass:[NSDictionary class]]) {
            NSMutableDictionary *del = [store[@"deleted_accounts"] mutableCopy];
            [del removeObjectForKey:[email lowercaseString]];
            store[@"deleted_accounts"] = del;
        }
        if ([snap[@"success"] boolValue]) {
            target[@"quota"] = snap[@"quota"] ?: @[];
            target[@"tier"] = snap[@"tier"] ?: [NSNull null];
            target[@"quota_refreshed_at"] = [self iso8601Now];
        } else {
            target[@"quota"] = target[@"quota"] ?: @[];
        }

        [self vaultSaveSession:@{
            @"refresh_token": refreshToken,
            @"access_token": accessToken ?: @"",
            @"expiry": live[@"expiry"] ?: [self iso8601AfterSeconds:1800],
            @"id_token": live[@"id_token"] ?: @"",
            @"email": email ?: @"",
            @"writer_id": live[@"writer_id"] ?: @"",
            @"auth_method": live[@"auth_method"] ?: @""
        } forAccountId:target[@"id"]];
        store[@"current_account_id"] = target[@"id"];
        [self saveAccountsStoreLocked:store];

        return @{@"success": @YES, @"account": target};
    }
}

- (NSDictionary *)refreshAccount:(NSString *)accountId {
    NSString *accountEmail = nil;
    @synchronized (self.storeLock) {
        NSDictionary *store = [self loadAccountsStoreLocked];
        for (NSDictionary *acc in store[@"accounts"]) {
            if ([acc[@"id"] isEqualToString:accountId]) {
                accountEmail = [acc[@"email"] isKindOfClass:[NSString class]] ? acc[@"email"] : nil;
                break;
            }
        }
    }

    // 1. Prefer live local language_server RPC for the currently signed-in account (works even if Keychain access_token is stale)
    NSDictionary *snap = [self fetchQuotaSnapshotFromLocalLanguageServerForEmail:accountEmail];
    if (![snap[@"success"] boolValue]) {
        NSDictionary *savedSession = [self vaultLoadSessionForAccountId:accountId];
        NSString *refreshToken = savedSession[@"refresh_token"];
        if (!refreshToken.length) {
            return @{@"success": @NO, @"error": [self locVi:@"Không tìm thấy Refresh token trong Keychain." en:@"Refresh token not found in Keychain."]};
        }

        NSString *err = nil;
        BOOL needsRelogin = NO;
        NSDictionary *fresh = [self refreshAccessToken:refreshToken error:&err needsRelogin:&needsRelogin];

        NSString *accessToken = fresh ? fresh[@"access_token"] : nil;
        if (!fresh && [savedSession[@"access_token"] length] > 0) {
            NSISO8601DateFormatter *fmt = [[NSISO8601DateFormatter alloc] init];
            NSDate *expDate = [fmt dateFromString:savedSession[@"expiry"] ?: @""];
            if (expDate && [expDate compare:[NSDate dateWithTimeIntervalSinceNow:60]] == NSOrderedDescending) {
                accessToken = savedSession[@"access_token"];
            }
        }

        if (!accessToken.length) {
            @synchronized (self.storeLock) {
                NSMutableDictionary *store = [self loadAccountsStoreLocked];
                NSMutableArray *accounts = store[@"accounts"];
                for (NSUInteger i = 0; i < accounts.count; i++) {
                    if ([accounts[i][@"id"] isEqualToString:accountId]) {
                        return @{@"success": @NO, @"error": err ?: [self locVi:@"Không làm mới được quota." en:@"Failed to refresh quota."], @"account": accounts[i]};
                    }
                }
            }
            return @{@"success": @NO, @"error": err ?: [self locVi:@"Không làm mới được quota." en:@"Failed to refresh quota."]};
        }

        snap = [self fetchQuotaSnapshot:accessToken];
    }

    @synchronized (self.storeLock) {
        NSMutableDictionary *store = [self loadAccountsStoreLocked];
        NSMutableArray *accounts = store[@"accounts"];
        for (NSUInteger i = 0; i < accounts.count; i++) {
            if ([accounts[i][@"id"] isEqualToString:accountId]) {
                NSMutableDictionary *mut = [accounts[i] mutableCopy];
                mut[@"needs_relogin"] = @NO;
                if ([snap[@"success"] boolValue]) {
                    mut[@"quota"] = snap[@"quota"] ?: @[];
                    mut[@"tier"] = snap[@"tier"] ?: [NSNull null];
                    mut[@"quota_refreshed_at"] = [self iso8601Now];
                    mut[@"last_error"] = [NSNull null];
                } else {
                    if ([snap[@"tier"] isKindOfClass:[NSString class]] && [snap[@"tier"] length] > 0) {
                        mut[@"tier"] = snap[@"tier"];
                    }
                    mut[@"last_error"] = [NSString stringWithFormat:[self locVi:@"Không lấy được quota từ Google (%@)." en:@"Could not fetch quota from Google (%@)."], snap[@"error"] ?: @"unknown"];
                }
                mut[@"updated_at"] = [self iso8601Now];
                accounts[i] = mut;
                [self saveAccountsStoreLocked:store];
                return @{@"success": @YES, @"account": mut};
            }
        }
    }
    return @{@"success": @NO, @"error": [self locVi:@"Không tìm thấy tài khoản." en:@"Account not found."]};
}

- (NSDictionary *)refreshAllAccounts {
    NSArray *accountIds = nil;
    @synchronized (self.storeLock) {
        NSDictionary *store = [self loadAccountsStoreLocked];
        NSMutableArray *ids = [NSMutableArray array];
        for (NSDictionary *acc in store[@"accounts"]) {
            if (acc[@"id"]) [ids addObject:acc[@"id"]];
        }
        accountIds = ids;
    }

    NSInteger failed = 0;
    NSString *firstError = nil;
    for (NSString *aid in accountIds) {
        NSDictionary *res = [self refreshAccount:aid];
        if (![res[@"success"] boolValue]) {
            failed++;
            if (!firstError) firstError = res[@"error"];
        }
        [NSThread sleepForTimeInterval:0.4];
    }

    NSDictionary *list = [self listAccounts];
    NSDictionary *settings = [self loadSettingsDict];
    NSDictionary *rec = list[@"recommendation"];
    if ([settings[@"auto_switch_on_exhausted"] boolValue] && [rec[@"should_switch"] boolValue] && rec[@"recommended_account_id"]) {
        [self switchToAccount:rec[@"recommended_account_id"]];
        list = [self listAccounts];
    }
    return @{
        @"success": @YES,
        @"accounts": list[@"accounts"] ?: @[],
        @"failed_count": @(failed),
        @"error_summary": firstError ?: [NSNull null]
    };
}

- (void)updateAppStorageLastLoginUsername:(NSString *)email {
    if (!email.length) return;
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/Antigravity/app_storage.json"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) return;
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) return;
    NSDictionary *obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![obj isKindOfClass:[NSDictionary class]]) return;
    NSMutableDictionary *mut = [obj mutableCopy];
    mut[@"agy.onboarding.lastLoginUsername"] = email;
    NSData *outData = [NSJSONSerialization dataWithJSONObject:mut options:NSJSONWritingPrettyPrinted error:nil];
    if (outData) {
        [outData writeToFile:path atomically:YES];
    }
}

- (NSDictionary *)switchToAccount:(NSString *)accountId {
    // Always preserve/import the current live Antigravity session before overwriting it
    NSDictionary *liveBeforeSwitch = [self readLiveAntigravitySession];
    if ([liveBeforeSwitch[@"refresh_token"] length] > 0) {
        NSString *liveFp = [self tokenFingerprint:liveBeforeSwitch[@"refresh_token"]];
        NSString *matchedId = nil;
        @synchronized (self.storeLock) {
            NSDictionary *store = [self loadAccountsStoreLocked];
            for (NSDictionary *acc in store[@"accounts"]) {
                if ([acc[@"token_fingerprint"] isEqualToString:liveFp]) {
                    matchedId = acc[@"id"];
                    break;
                }
            }
        }
        if (matchedId.length > 0) {
            // Update outgoing account's freshest access_token/expiry in vault
            if (![matchedId isEqualToString:accountId]) {
                [self vaultSaveSession:@{
                    @"refresh_token": liveBeforeSwitch[@"refresh_token"],
                    @"access_token": liveBeforeSwitch[@"access_token"] ?: @"",
                    @"expiry": liveBeforeSwitch[@"expiry"] ?: [self iso8601AfterSeconds:1800],
                    @"id_token": liveBeforeSwitch[@"id_token"] ?: @"",
                    @"email": liveBeforeSwitch[@"email"] ?: @"",
                    @"writer_id": liveBeforeSwitch[@"writer_id"] ?: @"",
                    @"auth_method": liveBeforeSwitch[@"auth_method"] ?: @""
                } forAccountId:matchedId];
            }
        } else {
            // Unsaved newly logged-in account -> import it before switching away!
            [self importCurrentSession];
        }
    }

    NSDictionary *savedSession = [self vaultLoadSessionForAccountId:accountId];
    NSString *refreshToken = savedSession[@"refresh_token"];
    if (!refreshToken.length) {
        return @{@"success": @NO, @"error": [self locVi:@"Không tìm thấy Refresh token trong Keychain." en:@"Refresh token not found in Keychain."]};
    }

    NSString *accessToken = savedSession[@"access_token"] ?: @"";
    NSString *newRefresh = refreshToken;
    NSString *expiry = savedSession[@"expiry"] ?: [self iso8601AfterSeconds:3600];
    NSString *idToken = savedSession[@"id_token"] ?: @"";
    NSString *targetEmail = savedSession[@"email"];
    NSString *writerId = ([liveBeforeSwitch[@"writer_id"] length] > 0)
        ? liveBeforeSwitch[@"writer_id"]
        : savedSession[@"writer_id"];
    if (!writerId.length) {
        writerId = [self generateRandomWriterId];
    }
    NSString *authMethod = savedSession[@"auth_method"];

    @synchronized (self.storeLock) {
        NSDictionary *store = [self loadAccountsStoreLocked];
        for (NSDictionary *acc in store[@"accounts"]) {
            if ([acc[@"id"] isEqualToString:accountId]) {
                if (!targetEmail.length && [acc[@"email"] isKindOfClass:[NSString class]]) {
                    NSString *em = acc[@"email"];
                    if (![em hasPrefix:@"account-"]) targetEmail = em;
                }
                break;
            }
        }
    }

    BOOL wasRunning = [self isAntigravityRunning];
    if (wasRunning) {
        if (![self quitAntigravityIfRunning]) {
            return @{@"success": @NO, @"error": [self locVi:@"Không thể thoát Antigravity. Hãy đóng thủ công rồi thử lại." en:@"Could not quit Antigravity. Please close it manually and retry."]};
        }
    }

    // 1. Write unified & legacy Keychain items for Antigravity
    NSString *unifiedJson = [self buildTokenPayloadJson:accessToken refreshToken:newRefresh expiry:expiry idToken:idToken email:targetEmail writerId:writerId authMethod:authMethod unified:YES];
    NSString *legacyJson = [self buildTokenPayloadJson:accessToken refreshToken:newRefresh expiry:expiry idToken:idToken email:targetEmail writerId:nil authMethod:authMethod unified:NO];
    NSString *unifiedKc = [NSString stringWithFormat:@"go-keyring-base64:%@", [[unifiedJson dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0]];
    NSString *legacyKc = [NSString stringWithFormat:@"go-keyring-base64:%@", [[legacyJson dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0]];

    BOOL okUnified = [self writeKeychainItemWithService:@"gemini" account:@"antigravity-unified" secret:unifiedKc];
    BOOL okLegacy = [self writeKeychainItemWithService:kAntigravityKeychainService account:kAntigravityKeychainAccount secret:legacyKc];
    if (!okUnified && !okLegacy) {
        return @{@"success": @NO, @"error": [self locVi:@"Không thể ghi session Antigravity vào macOS Keychain." en:@"Failed to write Antigravity session to macOS Keychain."]};
    }

    // 2. Write Jetski standalone files (unified + legacy) and unified session marker
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *unifiedJetski = [self jetskiUnifiedTokenPath];
    NSString *geminiDir = [unifiedJetski stringByDeletingLastPathComponent];
    [fm createDirectoryAtPath:geminiDir withIntermediateDirectories:YES attributes:nil error:nil];

    [unifiedJson writeToFile:unifiedJetski atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [fm setAttributes:@{NSFilePosixPermissions: @(0600)} ofItemAtPath:unifiedJetski error:nil];

    NSString *legacyJetski = [self jetskiTokenPath];
    [legacyJson writeToFile:legacyJetski atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [fm setAttributes:@{NSFilePosixPermissions: @(0600)} ofItemAtPath:legacyJetski error:nil];

    NSString *markerPath = [self unifiedSessionMarkerPath];
    if (![fm fileExistsAtPath:markerPath]) {
        [[NSData data] writeToFile:markerPath atomically:YES];
        [fm setAttributes:@{NSFilePosixPermissions: @(0600)} ofItemAtPath:markerPath error:nil];
    }

    // 3. Write SQLite state.vscdb if it exists
    NSString *sqliteVal = [self encodeSqliteTokenValue:accessToken refreshToken:newRefresh expiry:expiry];
    [self writeSqliteTokenValue:sqliteVal];

    // 3b. Update app_storage.json onboarding username so Antigravity doesn't show the "One last thing before getting started..." modal
    [self updateAppStorageLastLoginUsername:targetEmail];

    // 4. Update local store
    NSDictionary *updatedAcc = nil;
    @synchronized (self.storeLock) {
        NSMutableDictionary *store = [self loadAccountsStoreLocked];
        NSMutableArray *accounts = store[@"accounts"];
        for (NSUInteger i = 0; i < accounts.count; i++) {
            if ([accounts[i][@"id"] isEqualToString:accountId]) {
                NSMutableDictionary *mut = [accounts[i] mutableCopy];
                mut[@"last_used_at"] = [self iso8601Now];
                mut[@"token_fingerprint"] = [self tokenFingerprint:newRefresh];
                accounts[i] = mut;
                updatedAcc = mut;
                break;
            }
        }
        store[@"current_account_id"] = accountId;
        [self saveAccountsStoreLocked:store];
    }

    NSDictionary *settings = [self loadSettingsDict];
    if (wasRunning || [settings[@"relaunch_after_switch"] boolValue]) {
        [self relaunchAntigravity];
    }

    return @{@"success": @YES, @"account": updatedAcc ?: @{}};
}

- (NSDictionary *)deleteAccount:(NSString *)accountId {
    @synchronized (self.storeLock) {
        NSMutableDictionary *store = [self loadAccountsStoreLocked];
        NSMutableArray *accounts = store[@"accounts"];
        for (NSUInteger i = 0; i < accounts.count; i++) {
            if ([accounts[i][@"id"] isEqualToString:accountId]) {
                if ([accounts[i][@"protected"] boolValue]) {
                    return @{@"success": @NO, @"error": [self locVi:@"Tài khoản đang được bảo vệ. Hãy bỏ bảo vệ trước khi xóa." en:@"Account is protected. Unprotect it before deleting."]};
                }
                NSString *delEmail = [accounts[i][@"email"] isKindOfClass:[NSString class]] ? [accounts[i][@"email"] lowercaseString] : @"";
                if (delEmail.length > 0) {
                    NSMutableDictionary *delMap = [store[@"deleted_accounts"] isKindOfClass:[NSDictionary class]]
                        ? [store[@"deleted_accounts"] mutableCopy]
                        : [NSMutableDictionary dictionary];
                    delMap[delEmail] = [self iso8601Now];
                    store[@"deleted_accounts"] = delMap;
                }
                [accounts removeObjectAtIndex:i];
                id curId = store[@"current_account_id"];
                if ([curId isKindOfClass:[NSString class]] && [curId isEqualToString:accountId]) {
                    store[@"current_account_id"] = [NSNull null];
                }
                [self vaultDeleteKey:accountId];
                [self saveAccountsStoreLocked:store];
                return @{@"success": @YES};
            }
        }
    }
    return @{@"success": @NO, @"error": [self locVi:@"Không tìm thấy tài khoản." en:@"Account not found."]};
}

- (NSDictionary *)updateAccountMeta:(NSString *)accountId label:(NSString *)label isProtected:(BOOL)isProtected priority:(NSInteger)priority tierOverride:(NSString *)tierOverride {
    @synchronized (self.storeLock) {
        NSMutableDictionary *store = [self loadAccountsStoreLocked];
        NSMutableArray *accounts = store[@"accounts"];
        for (NSUInteger i = 0; i < accounts.count; i++) {
            if ([accounts[i][@"id"] isEqualToString:accountId]) {
                NSMutableDictionary *mut = [accounts[i] mutableCopy];
                NSString *cleanLabel = ([label isKindOfClass:[NSString class]])
                    ? [label stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
                    : @"";
                mut[@"label"] = cleanLabel.length > 0 ? cleanLabel : [NSNull null];
                mut[@"protected"] = @(isProtected);
                mut[@"priority"] = @(MAX(1, MIN(5, priority)));
                NSString *cleanTier = ([tierOverride isKindOfClass:[NSString class]])
                    ? [[tierOverride stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString]
                    : @"auto";
                if (cleanTier.length > 0 && ![cleanTier isEqualToString:@"auto"]) {
                    mut[@"tier_override"] = cleanTier;
                } else {
                    [mut removeObjectForKey:@"tier_override"];
                }
                mut[@"updated_at"] = [self iso8601Now];
                accounts[i] = mut;
                [self saveAccountsStoreLocked:store];
                return @{@"success": @YES, @"account": mut};
            }
        }
    }
    return @{@"success": @NO, @"error": [self locVi:@"Không tìm thấy tài khoản." en:@"Account not found."]};
}

#pragma mark - Settings & Launch at Login

- (NSString *)launchAgentPath {
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/LaunchAgents/com.antigravity.switcher.plist"];
}

- (BOOL)isLaunchAtLoginEnabled {
    return [[NSFileManager defaultManager] fileExistsAtPath:[self launchAgentPath]];
}

- (BOOL)setLaunchAtLogin:(BOOL)enabled {
    NSString *plistPath = [self launchAgentPath];
    if (enabled) {
        NSString *dir = [plistPath stringByDeletingLastPathComponent];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *installedPath = @"/Applications/AntigravitySwitcher.app";
        NSString *appPath = [[NSFileManager defaultManager] fileExistsAtPath:installedPath]
            ? installedPath
            : [[NSBundle mainBundle] bundlePath];
        NSString *plist = [NSString stringWithFormat:
            @"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
            @"<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
            @"<plist version=\"1.0\">\n<dict>\n"
            @"    <key>Label</key>\n    <string>com.antigravity.switcher</string>\n"
            @"    <key>ProgramArguments</key>\n    <array>\n"
            @"        <string>/usr/bin/open</string>\n        <string>-a</string>\n        <string>%@</string>\n"
            @"    </array>\n"
            @"    <key>RunAtLoad</key>\n    <true/>\n"
            @"</dict>\n</plist>\n", appPath];
        return [plist writeToFile:plistPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
    } else {
        if ([[NSFileManager defaultManager] fileExistsAtPath:plistPath]) {
            return [[NSFileManager defaultManager] removeItemAtPath:plistPath error:nil];
        }
        return YES;
    }
}

- (NSDictionary *)getSettings {
    NSMutableDictionary *settings = [self loadSettingsDict];
    settings[@"cf_tunnel_token"] = [self vaultLoadKey:@"cf_tunnel_token"] ?: @"";
    settings[@"cf_tunnel_domain"] = settings[@"cf_tunnel_domain"] ?: @"";
    settings[@"github_update_repo"] = [settings[@"github_update_repo"] length] ? settings[@"github_update_repo"] : @"toda93/ai-account-switcher";
    NSInteger ghMins = MAX(10, [settings[@"github_check_interval_minutes"] integerValue] ?: 10);
    settings[@"github_check_interval_minutes"] = @(ghMins);
    settings[@"app_version"] = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"1.0.0";
    settings[@"success"] = @YES;
    return settings;
}

- (NSString *)normalizeGitHubRepoSlug:(NSString *)raw {
    if (![raw isKindOfClass:[NSString class]]) return @"";
    NSString *s = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!s.length) return @"";
    for (NSString *prefix in @[@"https://github.com/", @"http://github.com/", @"github.com/"]) {
        if ([[s lowercaseString] hasPrefix:prefix]) {
            s = [s substringFromIndex:prefix.length];
            break;
        }
    }
    while ([s hasSuffix:@"/"]) {
        s = [s substringToIndex:s.length - 1];
    }
    if ([s hasSuffix:@".git"]) {
        s = [s substringToIndex:s.length - 4];
    }
    return s;
}

- (NSDictionary *)saveSettings:(NSDictionary *)settings {
    NSMutableDictionary *current = [self loadSettingsDict];
    if (settings[@"ui_locale"]) current[@"ui_locale"] = settings[@"ui_locale"];
    if (settings[@"auto_check_quota"] != nil) current[@"auto_check_quota"] = settings[@"auto_check_quota"];
    if (settings[@"auto_check_interval_minutes"]) current[@"auto_check_interval_minutes"] = settings[@"auto_check_interval_minutes"];
    if (settings[@"relaunch_after_switch"] != nil) current[@"relaunch_after_switch"] = settings[@"relaunch_after_switch"];
    if (settings[@"launch_at_login"] != nil) {
        BOOL lal = [settings[@"launch_at_login"] boolValue];
        [self setLaunchAtLogin:lal];
        current[@"launch_at_login"] = @(lal);
    }
    if ([settings[@"tier_priority"] isKindOfClass:[NSArray class]]) {
        current[@"tier_priority"] = settings[@"tier_priority"];
    }
    if ([settings[@"model_priority"] isKindOfClass:[NSArray class]]) {
        current[@"model_priority"] = settings[@"model_priority"];
    }
    if ([settings[@"model_mode"] isKindOfClass:[NSString class]]) {
        current[@"model_mode"] = settings[@"model_mode"];
    }
    if (settings[@"auto_switch_on_exhausted"] != nil) {
        current[@"auto_switch_on_exhausted"] = settings[@"auto_switch_on_exhausted"];
    }
    if (settings[@"auto_switch_threshold_percent"] != nil) {
        current[@"auto_switch_threshold_percent"] = settings[@"auto_switch_threshold_percent"];
    }
    if (settings[@"auto_import_new_session"] != nil) {
        current[@"auto_import_new_session"] = settings[@"auto_import_new_session"];
    }
    if ([settings[@"cf_tunnel_domain"] isKindOfClass:[NSString class]]) {
        NSString *dom = [settings[@"cf_tunnel_domain"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (dom.length > 0 && ![dom hasPrefix:@"http://"] && ![dom hasPrefix:@"https://"]) {
            dom = [@"https://" stringByAppendingString:dom];
        }
        current[@"cf_tunnel_domain"] = dom;
    }
    if ([settings[@"cf_tunnel_token"] isKindOfClass:[NSString class]]) {
        NSString *tok = [settings[@"cf_tunnel_token"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (tok.length > 0) [self vaultSaveKey:@"cf_tunnel_token" value:tok];
        else [self vaultDeleteKey:@"cf_tunnel_token"];
    }
    if ([settings[@"github_update_repo"] isKindOfClass:[NSString class]]) {
        current[@"github_update_repo"] = [self normalizeGitHubRepoSlug:settings[@"github_update_repo"]];
    }
    if (settings[@"github_check_interval_minutes"] != nil) {
        NSInteger ghMins = MAX(10, [settings[@"github_check_interval_minutes"] integerValue]);
        current[@"github_check_interval_minutes"] = @(ghMins);
    }

    NSData *data = [NSJSONSerialization dataWithJSONObject:current options:NSJSONWritingPrettyPrinted error:nil];
    if (data) [data writeToFile:[self settingsFilePath] atomically:YES];
    return [self getSettings];
}

- (NSDictionary *)openExternalUrl:(NSString *)urlString {
    if ([urlString hasPrefix:@"https://myaccount.google.com/"] || [urlString hasPrefix:@"https://github.com/"]) {
        NSURL *url = [NSURL URLWithString:urlString];
        if (url) {
            [[NSWorkspace sharedWorkspace] openURL:url];
            return @{@"success": @YES};
        }
    }
    return @{@"success": @NO, @"error": [self locVi:@"URL không được phép." en:@"URL not allowed."]};
}

- (NSDictionary *)openAppSupportFolder {
    [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:self.appSupportDir]];
    return @{@"success": @YES};
}

#pragma mark - LAN Sync (Local Network Account Transfer)

- (NSString *)ensureLanSyncPin {
    if (self.lanSyncPin.length == 6) return self.lanSyncPin;
    NSString *saved = [self vaultLoadKey:@"lan_sync_pin"];
    if (saved.length == 6) {
        self.lanSyncPin = saved;
        return saved;
    }
    uint32_t num = arc4random_uniform(900000) + 100000;
    self.lanSyncPin = [NSString stringWithFormat:@"%u", num];
    [self vaultSaveKey:@"lan_sync_pin" value:self.lanSyncPin];
    return self.lanSyncPin;
}

- (NSString *)localLanIpAddress {
    NSString *fallback = @"127.0.0.1";
    struct ifaddrs *interfaces = NULL;
    if (getifaddrs(&interfaces) == 0) {
        for (struct ifaddrs *addr = interfaces; addr != NULL; addr = addr->ifa_next) {
            if (!addr->ifa_addr || addr->ifa_addr->sa_family != AF_INET) continue;
            NSString *name = [NSString stringWithUTF8String:addr->ifa_name];
            if ([name isEqualToString:@"lo0"]) continue;
            char ipBuf[INET_ADDRSTRLEN];
            struct sockaddr_in *sin = (struct sockaddr_in *)addr->ifa_addr;
            if (inet_ntop(AF_INET, &sin->sin_addr, ipBuf, sizeof(ipBuf))) {
                NSString *ip = [NSString stringWithUTF8String:ipBuf];
                if ([name isEqualToString:@"en0"]) {
                    freeifaddrs(interfaces);
                    return ip;
                }
                fallback = ip;
            }
        }
        freeifaddrs(interfaces);
    }
    return fallback;
}

- (BOOL)isCloudflareLoggedIn {
    NSString *cert = [NSHomeDirectory() stringByAppendingPathComponent:@".cloudflared/cert.pem"];
    return [[NSFileManager defaultManager] fileExistsAtPath:cert];
}

- (NSDictionary *)getLanSyncStatus {
    NSDictionary *settings = [self loadSettingsDict];
    NSString *cfUrl = self.cfTunnelUrl.length > 0 ? self.cfTunnelUrl : (settings[@"cf_tunnel_domain"] ?: @"");
    return @{
        @"success": @YES,
        @"enabled": @(self.lanSyncRunning),
        @"ip": [self localLanIpAddress],
        @"port": @(self.lanSyncPort),
        @"pin": [self ensureLanSyncPin],
        @"cf_enabled": @(self.cfTunnelRunning),
        @"cf_url": cfUrl ?: @"",
        @"cf_logged_in": @([self isCloudflareLoggedIn]),
        @"peer_host": settings[@"lan_peer_host"] ?: @"",
        @"peer_pin": [self vaultLoadKey:@"lan_peer_pin"] ?: @""
    };
}

- (NSDictionary *)loginCloudflare {
    NSString *bin = [self findCloudflaredBinary];
    if (!bin) {
        return @{@"success": @NO, @"error": [self locVi:@"Không tìm thấy cloudflared. Cài bằng lệnh: brew install cloudflared" en:@"cloudflared not found. Install via: brew install cloudflared"]};
    }
    NSTask *task = [[NSTask alloc] init];
    task.launchPath = bin;
    task.arguments = @[@"tunnel", @"login"];
    task.standardOutput = [NSPipe pipe];
    task.standardError = [NSPipe pipe];
    @try {
        [task launch];
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:120.0];
        while (task.isRunning && [[NSDate date] compare:deadline] == NSOrderedAscending) {
            if ([self isCloudflareLoggedIn]) break;
            [NSThread sleepForTimeInterval:0.5];
        }
        if ([self isCloudflareLoggedIn]) {
            if (task.isRunning) [task terminate];
            return @{@"success": @YES, @"cf_logged_in": @YES};
        }
        if (task.isRunning) [task terminate];
        return @{@"success": @NO, @"error": [self locVi:@"Đăng nhập Cloudflare quá thời gian hoặc đã bị hủy." en:@"Cloudflare login timed out or was cancelled."]};
    } @catch (NSException *e) {
        return @{@"success": @NO, @"error": e.reason ?: [self locVi:@"Không thể bắt đầu đăng nhập Cloudflare." en:@"Failed to start Cloudflare login."]};
    }
}

- (NSString *)findCloudflaredBinary {
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *path in @[@"/opt/homebrew/bin/cloudflared", @"/usr/local/bin/cloudflared", @"/usr/bin/cloudflared"]) {
        if ([fm isExecutableFileAtPath:path]) return path;
    }
    return nil;
}

- (void)stopCloudflareTunnel {
    if (self.cfTunnelTask) {
        if (self.cfTunnelTask.isRunning) {
            [self.cfTunnelTask terminate];
        }
        self.cfTunnelTask = nil;
    }
    self.cfTunnelRunning = NO;
    self.cfTunnelUrl = nil;
}

- (void)saveSyncBoolSetting:(NSString *)key value:(BOOL)val {
    NSMutableDictionary *settings = [self loadSettingsDict];
    settings[key] = @(val);
    NSData *data = [NSJSONSerialization dataWithJSONObject:settings options:NSJSONWritingPrettyPrinted error:nil];
    if (data) [data writeToFile:[self settingsFilePath] atomically:YES];
}

- (void)restoreSavedSyncServices {
    NSDictionary *settings = [self loadSettingsDict];
    if ([settings[@"lan_sync_enabled"] boolValue]) {
        [self setLanSyncEnabled:YES port:self.lanSyncPort regeneratePin:NO];
    }
    if ([settings[@"cf_tunnel_enabled"] boolValue]) {
        [self setCloudflareTunnelEnabled:YES];
    }
}

- (NSDictionary *)setCloudflareTunnelEnabled:(BOOL)enabled {
    [self saveSyncBoolSetting:@"cf_tunnel_enabled" value:enabled];
    if (!enabled) {
        [self stopCloudflareTunnel];
        return [self getLanSyncStatus];
    }

    NSString *bin = [self findCloudflaredBinary];
    if (!bin) {
        return @{@"success": @NO, @"error": [self locVi:@"Không tìm thấy cloudflared. Cài bằng lệnh: brew install cloudflared" en:@"cloudflared not found. Install via: brew install cloudflared"]};
    }

    // Ensure local sync server is running on port 48721
    if (!self.lanSyncRunning) {
        NSDictionary *srv = [self setLanSyncEnabled:YES port:self.lanSyncPort regeneratePin:NO];
        if (![srv[@"success"] boolValue]) return srv;
    }

    [self stopCloudflareTunnel];

    NSString *token = [self vaultLoadKey:@"cf_tunnel_token"];
    NSDictionary *settings = [self loadSettingsDict];
    NSString *customDomain = settings[@"cf_tunnel_domain"];

    NSTask *task = [[NSTask alloc] init];
    task.launchPath = bin;
    NSString *cleanDomain = [customDomain isKindOfClass:[NSString class]]
        ? [customDomain stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
        : @"";
    if (token.length > 0 && cleanDomain.length > 0) {
        task.arguments = @[@"tunnel", @"--no-autoupdate", @"run", @"--token", token];
        self.cfTunnelUrl = cleanDomain;
    } else {
        task.arguments = @[@"tunnel", @"--no-autoupdate", @"--url", [NSString stringWithFormat:@"http://127.0.0.1:%ld", (long)self.lanSyncPort]];
    }

    NSPipe *outPipe = [NSPipe pipe];
    NSPipe *errPipe = [NSPipe pipe];
    task.standardOutput = outPipe;
    task.standardError = errPipe;

    NSMutableString *logBuffer = [NSMutableString string];
    NSObject *bufLock = [[NSObject alloc] init];
    __weak typeof(self) weakSelf = self;

    void (^processData)(NSData *) = ^(NSData *data) {
        if (!data.length) return;
        NSString *str = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        if (!str) return;
        @synchronized (bufLock) {
            [logBuffer appendString:str];
            if (!weakSelf.cfTunnelUrl.length) {
                NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"https://[a-zA-Z0-9-]+\\.trycloudflare\\.com" options:0 error:nil];
                NSTextCheckingResult *match = [regex firstMatchInString:logBuffer options:0 range:NSMakeRange(0, logBuffer.length)];
                if (match) {
                    weakSelf.cfTunnelUrl = [logBuffer substringWithRange:match.range];
                    if (weakSelf.eventHandler) {
                        weakSelf.eventHandler(@"lanSyncUpdated", [weakSelf getLanSyncStatus]);
                    }
                }
            }
        }
    };

    outPipe.fileHandleForReading.readabilityHandler = ^(NSFileHandle *handle) {
        processData([handle availableData]);
    };
    errPipe.fileHandleForReading.readabilityHandler = ^(NSFileHandle *handle) {
        processData([handle availableData]);
    };

    task.terminationHandler = ^(NSTask *t) {
        outPipe.fileHandleForReading.readabilityHandler = nil;
        errPipe.fileHandleForReading.readabilityHandler = nil;
        weakSelf.cfTunnelRunning = NO;
        if (weakSelf.eventHandler) {
            weakSelf.eventHandler(@"lanSyncUpdated", [weakSelf getLanSyncStatus]);
        }
    };

    @try {
        [task launch];
        self.cfTunnelTask = task;
        self.cfTunnelRunning = YES;

        // Wait up to 8s for trycloudflare.com URL to appear
        if (!self.cfTunnelUrl.length) {
            NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:8.0];
            while (task.isRunning && !self.cfTunnelUrl.length && [[NSDate date] compare:deadline] == NSOrderedAscending) {
                [NSThread sleepForTimeInterval:0.2];
            }
        }
        if (!task.isRunning && !self.cfTunnelUrl.length) {
            self.cfTunnelRunning = NO;
            return @{@"success": @NO, @"error": [self locVi:@"cloudflared đã thoát trước khi tạo được tunnel URL." en:@"cloudflared exited before creating tunnel URL."]};
        }
        return [self getLanSyncStatus];
    } @catch (NSException *e) {
        return @{@"success": @NO, @"error": e.reason ?: [self locVi:@"Không thể khởi chạy cloudflared." en:@"Failed to start cloudflared."]};
    }
}

- (void)stopLanSyncServer {
    self.lanSyncRunning = NO;
    if (self.lanSyncSocket >= 0) {
        close(self.lanSyncSocket);
        self.lanSyncSocket = -1;
    }
}

- (NSDictionary *)setLanSyncEnabled:(BOOL)enabled port:(NSInteger)port regeneratePin:(BOOL)regeneratePin {
    [self saveSyncBoolSetting:@"lan_sync_enabled" value:enabled];
    if (regeneratePin) {
        uint32_t num = arc4random_uniform(900000) + 100000;
        self.lanSyncPin = [NSString stringWithFormat:@"%u", num];
        [self vaultSaveKey:@"lan_sync_pin" value:self.lanSyncPin];
    } else {
        [self ensureLanSyncPin];
    }

    if (port >= 1024 && port <= 65535) {
        self.lanSyncPort = port;
    }

    [self stopLanSyncServer];
    if (!enabled) {
        return [self getLanSyncStatus];
    }

    int sock = socket(AF_INET, SOCK_STREAM, 0);
    if (sock < 0) {
        return @{@"success": @NO, @"error": [self locVi:@"Không thể tạo socket LAN sync." en:@"Failed to create LAN sync socket."]};
    }
    int yes = 1;
    setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = INADDR_ANY;
    addr.sin_port = htons((uint16_t)self.lanSyncPort);

    if (bind(sock, (struct sockaddr *)&addr, sizeof(addr)) < 0 || listen(sock, 8) < 0) {
        close(sock);
        return @{@"success": @NO, @"error": [NSString stringWithFormat:[self locVi:@"Cổng %ld đang được sử dụng." en:@"Port %ld is already in use."], (long)self.lanSyncPort]};
    }

    self.lanSyncSocket = sock;
    self.lanSyncRunning = YES;

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [self runLanSyncAcceptLoop:sock];
    });

    return [self getLanSyncStatus];
}

- (void)sendAllBytes:(const void *)bytes length:(size_t)length toSocket:(int)conn {
    const uint8_t *ptr = (const uint8_t *)bytes;
    size_t remaining = length;
    while (remaining > 0) {
        ssize_t sent = send(conn, ptr, remaining, 0);
        if (sent <= 0) break;
        ptr += sent;
        remaining -= (size_t)sent;
    }
}

- (NSDictionary *)readHttpRequestFromSocket:(int)conn {
    NSMutableData *bufData = [NSMutableData data];
    NSData *headerSep = [@"\r\n\r\n" dataUsingEncoding:NSASCIIStringEncoding];
    NSRange sepRange = NSMakeRange(NSNotFound, 0);
    uint8_t chunk[8192];

    // Read headers (max 64 KB)
    while (bufData.length < 65536) {
        ssize_t n = recv(conn, chunk, sizeof(chunk), 0);
        if (n <= 0) break;
        [bufData appendBytes:chunk length:(NSUInteger)n];
        sepRange = [bufData rangeOfData:headerSep options:0 range:NSMakeRange(0, bufData.length)];
        if (sepRange.location != NSNotFound) break;
    }
    if (sepRange.location == NSNotFound) return nil;

    NSData *headerData = [bufData subdataWithRange:NSMakeRange(0, sepRange.location)];
    NSString *headerStr = [[NSString alloc] initWithData:headerData encoding:NSUTF8StringEncoding] ?: @"";
    NSArray<NSString *> *lines = [headerStr componentsSeparatedByString:@"\r\n"];
    NSString *firstLine = lines.firstObject ?: @"";

    NSMutableDictionary<NSString *, NSString *> *headers = [NSMutableDictionary dictionary];
    for (NSUInteger i = 1; i < lines.count; i++) {
        NSString *line = lines[i];
        NSRange colon = [line rangeOfString:@":"];
        if (colon.location != NSNotFound) {
            NSString *hName = [[line substringToIndex:colon.location] lowercaseString];
            NSString *hVal = [[line substringFromIndex:colon.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            headers[hName] = hVal;
        }
    }

    NSString *transferEnc = [[headers[@"transfer-encoding"] lowercaseString] ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    BOOL isChunked = [transferEnc containsString:@"chunked"];
    NSUInteger bodyStart = sepRange.location + sepRange.length;
    NSMutableData *rawBody = [NSMutableData data];
    if (bufData.length > bodyStart) {
        [rawBody appendData:[bufData subdataWithRange:NSMakeRange(bodyStart, bufData.length - bodyStart)]];
    }

    NSMutableData *bodyData = [NSMutableData data];
    if (isChunked) {
        NSData *endMarker = [@"0\r\n\r\n" dataUsingEncoding:NSASCIIStringEncoding];
        while (rawBody.length < 16 * 1024 * 1024) {
            NSRange endRange = [rawBody rangeOfData:endMarker options:0 range:NSMakeRange(0, rawBody.length)];
            if (endRange.location != NSNotFound) break;
            ssize_t n = recv(conn, chunk, sizeof(chunk), 0);
            if (n <= 0) break;
            [rawBody appendBytes:chunk length:(NSUInteger)n];
        }
        // Decode HTTP chunked transfer-encoding
        NSData *crlf = [@"\r\n" dataUsingEncoding:NSASCIIStringEncoding];
        NSUInteger pos = 0;
        while (pos < rawBody.length) {
            NSRange lineEnd = [rawBody rangeOfData:crlf options:0 range:NSMakeRange(pos, rawBody.length - pos)];
            if (lineEnd.location == NSNotFound) break;
            NSData *sizeData = [rawBody subdataWithRange:NSMakeRange(pos, lineEnd.location - pos)];
            NSString *sizeStr = [[[NSString alloc] initWithData:sizeData encoding:NSASCIIStringEncoding] ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            NSRange semi = [sizeStr rangeOfString:@";"];
            if (semi.location != NSNotFound) sizeStr = [sizeStr substringToIndex:semi.location];
            unsigned long chunkLen = strtoul([sizeStr UTF8String], NULL, 16);
            pos = lineEnd.location + lineEnd.length;
            if (chunkLen == 0) break;
            if (pos + chunkLen > rawBody.length) break;
            [bodyData appendData:[rawBody subdataWithRange:NSMakeRange(pos, (NSUInteger)chunkLen)]];
            pos += (NSUInteger)chunkLen;
            if (pos + 2 <= rawBody.length) pos += 2; // skip trailing CRLF
        }
    } else {
        NSInteger contentLength = [headers[@"content-length"] integerValue];
        if (contentLength < 0 || contentLength > 16 * 1024 * 1024) contentLength = 0;
        bodyData = rawBody;
        while ((NSInteger)bodyData.length < contentLength) {
            ssize_t n = recv(conn, chunk, sizeof(chunk), 0);
            if (n <= 0) break;
            [bodyData appendBytes:chunk length:(NSUInteger)n];
        }
        if ((NSInteger)bodyData.length > contentLength && contentLength >= 0) {
            bodyData = [[bodyData subdataWithRange:NSMakeRange(0, (NSUInteger)contentLength)] mutableCopy];
        }
    }

    return @{
        @"firstLine": firstLine,
        @"headers": headers,
        @"body": bodyData
    };
}

- (void)runLanSyncAcceptLoop:(int)listenSock {
    while (self.lanSyncRunning && self.lanSyncSocket == listenSock) {
        struct sockaddr_in clientAddr;
        socklen_t clientLen = sizeof(clientAddr);
        int conn = accept(listenSock, (struct sockaddr *)&clientAddr, &clientLen);
        if (conn < 0) break;

        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            struct timeval tv;
            tv.tv_sec = 20;
            tv.tv_usec = 0;
            setsockopt(conn, SOL_SOCKET, SO_RCVTIMEO, (const char *)&tv, sizeof(tv));

            NSDictionary *httpReq = [self readHttpRequestFromSocket:conn];
            if (!httpReq) {
                close(conn);
                return;
            }
            NSString *firstLine = httpReq[@"firstLine"] ?: @"";
            NSDictionary<NSString *, NSString *> *headers = httpReq[@"headers"] ?: @{};
            NSData *reqBody = httpReq[@"body"] ?: [NSData data];

            BOOL isSyncReq = [firstLine hasPrefix:@"POST /api/sync "];
            BOOL isBundleReq = [firstLine hasPrefix:@"GET /api/app-bundle "];
            BOOL isSkillsGetReq = [firstLine hasPrefix:@"GET /api/skills "];
            BOOL isSkillsApplyReq = [firstLine hasPrefix:@"POST /api/skills/apply "];
            BOOL isChatGPTSyncReq = [firstLine hasPrefix:@"POST /api/chatgpt/sync "];
            BOOL isChatGPTSkillsGetReq = [firstLine hasPrefix:@"GET /api/chatgpt/skills "];
            BOOL isChatGPTSkillsApplyReq = [firstLine hasPrefix:@"POST /api/chatgpt/skills/apply "];
            if (!isSyncReq && !isBundleReq && !isSkillsGetReq && !isSkillsApplyReq && !isChatGPTSyncReq && !isChatGPTSkillsGetReq && !isChatGPTSkillsApplyReq) {
                NSString *resp = @"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                [self sendAllBytes:[resp UTF8String] length:strlen([resp UTF8String]) toSocket:conn];
                close(conn);
                return;
            }

            NSString *providedPin = headers[@"x-sync-pin"];
            NSString *expectedPin = [self ensureLanSyncPin];
            if (!providedPin || ![providedPin isEqualToString:expectedPin]) {
                NSString *errBody = @"{\"success\":false,\"error\":\"Invalid Sync PIN\"}";
                NSString *resp = [NSString stringWithFormat:@"HTTP/1.1 401 Unauthorized\r\nContent-Type: application/json\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n%@", (unsigned long)strlen([errBody UTF8String]), errBody];
                [self sendAllBytes:[resp UTF8String] length:strlen([resp UTF8String]) toSocket:conn];
                close(conn);
                return;
            }

            if (isBundleReq) {
                NSString *bundlePath = [[NSBundle mainBundle] bundlePath];
                NSString *zipPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"AntigravitySwitcher_lan_export.zip"];
                [[NSFileManager defaultManager] removeItemAtPath:zipPath error:nil];

                NSTask *ditto = [[NSTask alloc] init];
                ditto.launchPath = @"/usr/bin/ditto";
                ditto.arguments = @[@"-c", @"-k", @"--keepParent", bundlePath, zipPath];
                ditto.standardOutput = [NSPipe pipe];
                ditto.standardError = [NSPipe pipe];
                @try { [ditto launch]; [ditto waitUntilExit]; } @catch (NSException *e) {}

                NSData *zipData = [NSData dataWithContentsOfFile:zipPath];
                [[NSFileManager defaultManager] removeItemAtPath:zipPath error:nil];
                if (!zipData || ditto.terminationStatus != 0) {
                    NSString *errBody = @"{\"success\":false,\"error\":\"Failed to package app bundle\"}";
                    NSString *resp = [NSString stringWithFormat:@"HTTP/1.1 500 Internal Server Error\r\nContent-Type: application/json\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n%@", (unsigned long)strlen([errBody UTF8String]), errBody];
                    [self sendAllBytes:[resp UTF8String] length:strlen([resp UTF8String]) toSocket:conn];
                    close(conn);
                    return;
                }
                NSString *header = [NSString stringWithFormat:@"HTTP/1.1 200 OK\r\nContent-Type: application/zip\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n", (unsigned long)zipData.length];
                [self sendAllBytes:[header UTF8String] length:strlen([header UTF8String]) toSocket:conn];
                [self sendAllBytes:zipData.bytes length:zipData.length toSocket:conn];
                close(conn);
                return;
            }

            if (isSkillsGetReq) {
                NSDictionary *skills = [self scanLocalSkillsDict];
                NSDictionary *payload = @{
                    @"success": @YES,
                    @"machine_name": [NSProcessInfo processInfo].hostName ?: @"Machine 1",
                    @"skills": skills ?: @{}
                };
                NSData *jsonData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil] ?: [@"{}" dataUsingEncoding:NSUTF8StringEncoding];
                NSString *header = [NSString stringWithFormat:@"HTTP/1.1 200 OK\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n", (unsigned long)jsonData.length];
                [self sendAllBytes:[header UTF8String] length:strlen([header UTF8String]) toSocket:conn];
                [self sendAllBytes:jsonData.bytes length:jsonData.length toSocket:conn];
                close(conn);
                return;
            }

            if (isChatGPTSkillsGetReq) {
                NSDictionary *skills = [self scanLocalChatGPTSkillsDict];
                NSDictionary *payload = @{
                    @"success": @YES,
                    @"machine_name": [self localMachineDisplayName],
                    @"skills": skills ?: @{}
                };
                NSData *jsonData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil] ?: [@"{}" dataUsingEncoding:NSUTF8StringEncoding];
                NSString *header = [NSString stringWithFormat:@"HTTP/1.1 200 OK\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n", (unsigned long)jsonData.length];
                [self sendAllBytes:[header UTF8String] length:strlen([header UTF8String]) toSocket:conn];
                [self sendAllBytes:jsonData.bytes length:jsonData.length toSocket:conn];
                close(conn);
                return;
            }

            if (isChatGPTSkillsApplyReq) {
                NSDictionary *bodyObj = reqBody.length ? [NSJSONSerialization JSONObjectWithData:reqBody options:0 error:nil] : nil;
                NSInteger appliedCount = 0;
                if ([bodyObj isKindOfClass:[NSDictionary class]]) {
                    NSArray *skillsToWrite = [bodyObj[@"skills"] isKindOfClass:[NSArray class]] ? bodyObj[@"skills"] : @[];
                    for (NSDictionary *sk in skillsToWrite) {
                        if (![sk isKindOfClass:[NSDictionary class]]) continue;
                        NSString *name = sk[@"name"];
                        NSDictionary *files = [sk[@"files"] isKindOfClass:[NSDictionary class]] ? sk[@"files"] : nil;
                        NSInteger ver = MAX(1, [sk[@"version"] integerValue]);
                        NSString *hash = sk[@"content_hash"] ?: @"";
                        if (name.length && files && [self writeLocalChatGPTSkill:name files:files version:ver contentHash:hash markSynced:YES]) {
                            appliedCount++;
                        }
                    }
                    NSArray *markSame = [bodyObj[@"mark_same"] isKindOfClass:[NSArray class]] ? bodyObj[@"mark_same"] : @[];
                    for (NSDictionary *sk in markSame) {
                        if (![sk isKindOfClass:[NSDictionary class]]) continue;
                        NSString *name = sk[@"name"];
                        NSInteger ver = MAX(1, [sk[@"version"] integerValue]);
                        NSString *hash = sk[@"content_hash"] ?: @"";
                        if (name.length && hash.length) {
                            [self markLocalChatGPTSkillSynced:name version:ver contentHash:hash];
                        }
                    }
                }
                if (appliedCount > 0 && self.eventHandler) {
                    self.eventHandler(@"chatgptSkillsChanged", @{});
                }
                NSDictionary *payload = @{@"success": @YES, @"applied_count": @(appliedCount)};
                NSData *jsonData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil] ?: [@"{}" dataUsingEncoding:NSUTF8StringEncoding];
                NSString *header = [NSString stringWithFormat:@"HTTP/1.1 200 OK\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n", (unsigned long)jsonData.length];
                [self sendAllBytes:[header UTF8String] length:strlen([header UTF8String]) toSocket:conn];
                [self sendAllBytes:jsonData.bytes length:jsonData.length toSocket:conn];
                close(conn);
                return;
            }

            if (isChatGPTSyncReq) {
                NSDictionary *bodyObj = reqBody.length ? [NSJSONSerialization JSONObjectWithData:reqBody options:0 error:nil] : nil;
                NSArray *inAccounts = ([bodyObj isKindOfClass:[NSDictionary class]] && [bodyObj[@"accounts"] isKindOfClass:[NSArray class]]) ? bodyObj[@"accounts"] : nil;
                NSDictionary *inDeleted = ([bodyObj isKindOfClass:[NSDictionary class]] && [bodyObj[@"deleted_accounts"] isKindOfClass:[NSDictionary class]]) ? bodyObj[@"deleted_accounts"] : nil;
                NSString *remoteMachine = ([bodyObj isKindOfClass:[NSDictionary class]] && [bodyObj[@"machine_name"] isKindOfClass:[NSString class]]) ? bodyObj[@"machine_name"] : @"Peer Mac";

                NSMutableArray *exportAccounts = [NSMutableArray array];
                NSDictionary *exportDeleted = @{};
                NSInteger pushedToServer = 0;
                BOOL didChangeServer = NO;

                @synchronized (self.storeLock) {
                    NSMutableDictionary *store = [self loadChatGPTAccountsStoreLocked];
                    if (inAccounts.count > 0 || inDeleted.count > 0) {
                        NSDictionary *mergeStats = [self mergeTwoWayChatGPTAccountsLocked:store
                                                                          incomingEntries:inAccounts ?: @[]
                                                                          incomingDeleted:inDeleted ?: @{}
                                                                            remoteMachine:remoteMachine];
                        pushedToServer = [mergeStats[@"added"] integerValue];
                        didChangeServer = ([mergeStats[@"added"] integerValue] > 0 || [mergeStats[@"updated"] integerValue] > 0 || [mergeStats[@"removed"] integerValue] > 0);
                        store = [self loadChatGPTAccountsStoreLocked];
                    }

                    NSString *localMachine = [self localMachineDisplayName];
                    for (NSDictionary *acc in store[@"accounts"]) {
                        NSString *authRaw = [self vaultLoadKey:[self chatGPTVaultKeyForAccountId:acc[@"id"]]];
                        if (!authRaw.length) continue;
                        NSMutableDictionary *accOut = [acc mutableCopy];
                        if (![accOut[@"source_machine"] isKindOfClass:[NSString class]] || ![accOut[@"source_machine"] length]) {
                            accOut[@"source_machine"] = localMachine;
                        }
                        [exportAccounts addObject:@{
                            @"account": accOut,
                            @"auth_json": authRaw
                        }];
                    }
                    exportDeleted = [store[@"deleted_accounts"] isKindOfClass:[NSDictionary class]] ? store[@"deleted_accounts"] : @{};
                }

                if (didChangeServer && self.eventHandler) {
                    self.eventHandler(@"chatgptAccountsChanged", @{});
                }

                NSDictionary *payload = @{
                    @"success": @YES,
                    @"machine_name": [self localMachineDisplayName],
                    @"accounts": exportAccounts,
                    @"deleted_accounts": exportDeleted,
                    @"pushed_to_peer": @(pushedToServer)
                };
                NSData *jsonData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil] ?: [@"{}" dataUsingEncoding:NSUTF8StringEncoding];
                NSString *header = [NSString stringWithFormat:@"HTTP/1.1 200 OK\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n", (unsigned long)jsonData.length];
                [self sendAllBytes:[header UTF8String] length:strlen([header UTF8String]) toSocket:conn];
                [self sendAllBytes:jsonData.bytes length:jsonData.length toSocket:conn];
                close(conn);
                return;
            }

            if (isSkillsApplyReq) {
                NSDictionary *bodyObj = reqBody.length ? [NSJSONSerialization JSONObjectWithData:reqBody options:0 error:nil] : nil;
                NSInteger appliedCount = 0;
                if ([bodyObj isKindOfClass:[NSDictionary class]]) {
                    NSArray *skillsToWrite = [bodyObj[@"skills"] isKindOfClass:[NSArray class]] ? bodyObj[@"skills"] : @[];
                    for (NSDictionary *sk in skillsToWrite) {
                        if (![sk isKindOfClass:[NSDictionary class]]) continue;
                        NSString *name = sk[@"name"];
                        NSDictionary *files = [sk[@"files"] isKindOfClass:[NSDictionary class]] ? sk[@"files"] : nil;
                        NSInteger ver = MAX(1, [sk[@"version"] integerValue]);
                        NSString *hash = sk[@"content_hash"] ?: @"";
                        if (name.length && files && [self writeLocalSkill:name files:files version:ver contentHash:hash markSynced:YES]) {
                            appliedCount++;
                        }
                    }
                    NSArray *markSame = [bodyObj[@"mark_same"] isKindOfClass:[NSArray class]] ? bodyObj[@"mark_same"] : @[];
                    for (NSDictionary *sk in markSame) {
                        if (![sk isKindOfClass:[NSDictionary class]]) continue;
                        NSString *name = sk[@"name"];
                        NSInteger ver = MAX(1, [sk[@"version"] integerValue]);
                        NSString *hash = sk[@"content_hash"] ?: @"";
                        if (name.length && hash.length) {
                            [self markLocalSkillSynced:name version:ver contentHash:hash];
                        }
                    }
                }
                if (appliedCount > 0 && self.eventHandler) {
                    self.eventHandler(@"skillsChanged", @{});
                }
                NSDictionary *payload = @{@"success": @YES, @"applied_count": @(appliedCount)};
                NSData *jsonData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil] ?: [@"{}" dataUsingEncoding:NSUTF8StringEncoding];
                NSString *header = [NSString stringWithFormat:@"HTTP/1.1 200 OK\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n", (unsigned long)jsonData.length];
                [self sendAllBytes:[header UTF8String] length:strlen([header UTF8String]) toSocket:conn];
                [self sendAllBytes:jsonData.bytes length:jsonData.length toSocket:conn];
                close(conn);
                return;
            }

            NSDictionary *bodyObj = reqBody.length ? [NSJSONSerialization JSONObjectWithData:reqBody options:0 error:nil] : nil;
            NSArray *inAccounts = ([bodyObj isKindOfClass:[NSDictionary class]] && [bodyObj[@"accounts"] isKindOfClass:[NSArray class]]) ? bodyObj[@"accounts"] : nil;
            NSDictionary *inDeleted = ([bodyObj isKindOfClass:[NSDictionary class]] && [bodyObj[@"deleted_accounts"] isKindOfClass:[NSDictionary class]]) ? bodyObj[@"deleted_accounts"] : nil;
            NSString *remoteMachine = ([bodyObj isKindOfClass:[NSDictionary class]] && [bodyObj[@"machine_name"] isKindOfClass:[NSString class]]) ? bodyObj[@"machine_name"] : @"Peer Mac";

            NSMutableArray *exportAccounts = [NSMutableArray array];
            NSDictionary *exportDeleted = @{};
            NSDictionary *prioritySettings = nil;
            NSInteger pushedToServer = 0;
            BOOL didChangeServer = NO;

            @synchronized (self.storeLock) {
                NSMutableDictionary *store = [self loadAccountsStoreLocked];
                if (inAccounts.count > 0 || inDeleted.count > 0) {
                    NSDictionary *mergeStats = [self mergeTwoWayAccountsLocked:store
                                                               incomingEntries:inAccounts ?: @[]
                                                               incomingDeleted:inDeleted ?: @{}
                                                                 remoteMachine:remoteMachine];
                    pushedToServer = [mergeStats[@"added"] integerValue];
                    didChangeServer = ([mergeStats[@"added"] integerValue] > 0 || [mergeStats[@"updated"] integerValue] > 0 || [mergeStats[@"removed"] integerValue] > 0);
                    store = [self loadAccountsStoreLocked];
                }

                NSString *localMachine = [self localMachineDisplayName];
                for (NSDictionary *acc in store[@"accounts"]) {
                    NSDictionary *sess = [self vaultLoadSessionForAccountId:acc[@"id"]];
                    if (!sess[@"refresh_token"]) continue;
                    NSMutableDictionary *accOut = [acc mutableCopy];
                    if (![accOut[@"source_machine"] isKindOfClass:[NSString class]] || ![accOut[@"source_machine"] length]) {
                        accOut[@"source_machine"] = localMachine;
                    }
                    [exportAccounts addObject:@{
                        @"account": accOut,
                        @"session": sess
                    }];
                }
                exportDeleted = [store[@"deleted_accounts"] isKindOfClass:[NSDictionary class]] ? store[@"deleted_accounts"] : @{};
                NSDictionary *settings = [self loadSettingsDict];
                prioritySettings = @{
                    @"tier_priority": settings[@"tier_priority"] ?: @[@"ultra", @"pro_paid", @"pro_trial", @"free"],
                    @"model_priority": settings[@"model_priority"] ?: @[@"neon", @"hydrogen"],
                    @"model_mode": settings[@"model_mode"] ?: @"medium"
                };
            }

            if (didChangeServer && self.eventHandler) {
                self.eventHandler(@"accountsChanged", @{});
            }

            NSDictionary *payload = @{
                @"success": @YES,
                @"machine_name": [self localMachineDisplayName],
                @"accounts": exportAccounts,
                @"deleted_accounts": exportDeleted,
                @"pushed_to_peer": @(pushedToServer),
                @"priority": prioritySettings ?: @{}
            };
            NSData *jsonData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil] ?: [@"{}" dataUsingEncoding:NSUTF8StringEncoding];
            NSString *header = [NSString stringWithFormat:@"HTTP/1.1 200 OK\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n", (unsigned long)jsonData.length];
            [self sendAllBytes:[header UTF8String] length:strlen([header UTF8String]) toSocket:conn];
            [self sendAllBytes:jsonData.bytes length:jsonData.length toSocket:conn];
            close(conn);
        });
    }
}

- (NSURL *)buildPeerUrlWithHost:(NSString *)trimmedHost path:(NSString *)path {
    NSString *base = trimmedHost;
    while ([base hasSuffix:@"/"]) {
        base = [base substringToIndex:base.length - 1];
    }
    if ([base hasPrefix:@"http://"] || [base hasPrefix:@"https://"]) {
        return [NSURL URLWithString:[NSString stringWithFormat:@"%@%@", base, path]];
    }
    NSString *hostWithPort = [base containsString:@":"]
        ? base
        : [NSString stringWithFormat:@"%@:%ld", base, (long)48721];
    return [NSURL URLWithString:[NSString stringWithFormat:@"http://%@%@", hostWithPort, path]];
}

- (NSDictionary *)syncFromLanPeer:(NSString *)host pin:(NSString *)pin {
    NSString *trimmedHost = [host stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *trimmedPin = [pin stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!trimmedHost.length) {
        return @{@"success": @NO, @"error": [self locVi:@"Vui lòng nhập IP máy nguồn hoặc Cloudflare URL." en:@"Please enter the source machine IP or Cloudflare URL."]};
    }
    if (!trimmedPin.length) {
        return @{@"success": @NO, @"error": [self locVi:@"Vui lòng nhập mã PIN 6 chữ số." en:@"Please enter the 6-digit Sync PIN."]};
    }

    NSURL *url = [self buildPeerUrlWithHost:trimmedHost path:@"/api/sync"];
    if (!url) {
        return @{@"success": @NO, @"error": [self locVi:@"Định dạng IP hoặc URL không hợp lệ." en:@"Invalid IP or URL format."]};
    }

    // Build local 2-way payload (accounts + tombstones + machine name)
    NSMutableArray *localExport = [NSMutableArray array];
    NSDictionary *localDeleted = @{};
    NSString *localMachine = [self localMachineDisplayName];
    @synchronized (self.storeLock) {
        NSDictionary *store = [self loadAccountsStoreLocked];
        for (NSDictionary *acc in store[@"accounts"]) {
            NSDictionary *sess = [self vaultLoadSessionForAccountId:acc[@"id"]];
            if (!sess[@"refresh_token"]) continue;
            NSMutableDictionary *cleanSess = [sess mutableCopy];
            [cleanSess removeObjectForKey:@"writer_id"];
            NSMutableDictionary *accOut = [acc mutableCopy];
            if (![accOut[@"source_machine"] isKindOfClass:[NSString class]] || ![accOut[@"source_machine"] length]) {
                accOut[@"source_machine"] = localMachine;
            }
            [localExport addObject:@{
                @"account": accOut,
                @"session": cleanSess
            }];
        }
        localDeleted = [store[@"deleted_accounts"] isKindOfClass:[NSDictionary class]] ? store[@"deleted_accounts"] : @{};
    }

    NSDictionary *reqPayload = @{
        @"machine_name": localMachine,
        @"accounts": localExport,
        @"deleted_accounts": localDeleted
    };
    NSData *reqBodyData = [NSJSONSerialization dataWithJSONObject:reqPayload options:0 error:nil];

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    [req setValue:trimmedPin forHTTPHeaderField:@"X-Sync-Pin"];
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = reqBodyData;
    req.timeoutInterval = 20.0;

    NSString *httpErr = nil;
    NSDictionary *resp = [self syncHttpRequest:req error:&httpErr];
    if (!resp) {
        return @{@"success": @NO, @"error": httpErr ?: [self locVi:@"Không kết nối được tới máy kia." en:@"Could not connect to peer."]};
    }
    NSInteger status = [resp[@"status"] integerValue];
    NSDictionary *json = [resp[@"json"] isKindOfClass:[NSDictionary class]] ? resp[@"json"] : nil;
    if (status == 401) {
        return @{@"success": @NO, @"error": [self locVi:@"Mã PIN đồng bộ không đúng." en:@"Invalid Sync PIN."]};
    }
    if (status < 200 || status >= 300 || ![json[@"success"] boolValue]) {
        return @{@"success": @NO, @"error": json[@"error"] ?: [NSString stringWithFormat:[self locVi:@"Đồng bộ thất bại (HTTP %ld)." en:@"Sync failed (HTTP %ld)."], (long)status]};
    }

    NSArray *incoming = [json[@"accounts"] isKindOfClass:[NSArray class]] ? json[@"accounts"] : @[];
    NSDictionary *remoteDeleted = [json[@"deleted_accounts"] isKindOfClass:[NSDictionary class]] ? json[@"deleted_accounts"] : @{};
    NSString *remoteMachine = [json[@"machine_name"] isKindOfClass:[NSString class]] ? json[@"machine_name"] : trimmedHost;
    NSInteger pushedCount = [json[@"pushed_to_peer"] integerValue];
    NSInteger pulledCount = 0;
    NSInteger syncedCount = 0;

    @synchronized (self.storeLock) {
        NSMutableDictionary *store = [self loadAccountsStoreLocked];
        NSDictionary *mergeStats = [self mergeTwoWayAccountsLocked:store
                                                   incomingEntries:incoming
                                                   incomingDeleted:remoteDeleted
                                                     remoteMachine:remoteMachine];
        pulledCount = [mergeStats[@"added"] integerValue];
        syncedCount = [mergeStats[@"total"] integerValue];

        if ([json[@"priority"] isKindOfClass:[NSDictionary class]] && [json[@"priority"] count] > 0) {
            [self saveSettings:json[@"priority"]];
        }
    }

    // Remember peer host & PIN for quick re-sync
    NSMutableDictionary *settings = [self loadSettingsDict];
    settings[@"lan_peer_host"] = trimmedHost;
    NSData *sData = [NSJSONSerialization dataWithJSONObject:settings options:NSJSONWritingPrettyPrinted error:nil];
    if (sData) [sData writeToFile:[self settingsFilePath] atomically:YES];
    [self vaultSaveKey:@"lan_peer_pin" value:trimmedPin];

    return @{
        @"success": @YES,
        @"synced_count": @(syncedCount),
        @"pushed_count": @(pushedCount),
        @"pulled_count": @(pulledCount)
    };
}

- (NSDictionary *)installAndRelaunchFromZipData:(NSData *)zipData {
    if (!zipData || zipData.length < 1024) {
        return @{@"success": @NO, @"error": [self locVi:@"File tải về bị lỗi hoặc quá nhỏ." en:@"Downloaded archive is invalid or too small."]};
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *zipPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"AntigravitySwitcher_update.zip"];
    NSString *extractDir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"AntigravitySwitcher_extract"];
    [fm removeItemAtPath:zipPath error:nil];
    [fm removeItemAtPath:extractDir error:nil];
    [fm createDirectoryAtPath:extractDir withIntermediateDirectories:YES attributes:nil error:nil];
    [zipData writeToFile:zipPath atomically:YES];

    NSTask *unzip = [[NSTask alloc] init];
    unzip.launchPath = @"/usr/bin/ditto";
    unzip.arguments = @[@"-x", @"-k", zipPath, extractDir];
    unzip.standardOutput = [NSPipe pipe];
    unzip.standardError = [NSPipe pipe];
    @try { [unzip launch]; [unzip waitUntilExit]; } @catch (NSException *e) {}
    if (unzip.terminationStatus != 0) {
        [fm removeItemAtPath:zipPath error:nil];
        [fm removeItemAtPath:extractDir error:nil];
        return @{@"success": @NO, @"error": [self locVi:@"Giải nén bản cập nhật thất bại." en:@"Failed to extract app bundle."]};
    }

    NSString *extractedApp = [extractDir stringByAppendingPathComponent:@"AntigravitySwitcher.app"];
    if (![fm fileExistsAtPath:extractedApp]) {
        // Fallback: search 1 level deep inside extracted folder
        for (NSString *entry in [fm contentsOfDirectoryAtPath:extractDir error:nil]) {
            NSString *sub = [extractDir stringByAppendingPathComponent:entry];
            NSString *candidate = [sub stringByAppendingPathComponent:@"AntigravitySwitcher.app"];
            if ([fm fileExistsAtPath:candidate]) {
                extractedApp = candidate;
                break;
            }
        }
    }
    if (![fm fileExistsAtPath:extractedApp]) {
        [fm removeItemAtPath:zipPath error:nil];
        [fm removeItemAtPath:extractDir error:nil];
        return @{@"success": @NO, @"error": [self locVi:@"Không tìm thấy AntigravitySwitcher.app trong file tải về." en:@"AntigravitySwitcher.app not found in downloaded archive."]};
    }

    NSString *destApp = @"/Applications/AntigravitySwitcher.app";
    [fm removeItemAtPath:destApp error:nil];
    NSError *cpErr = nil;
    if (![fm copyItemAtPath:extractedApp toPath:destApp error:&cpErr]) {
        [fm removeItemAtPath:zipPath error:nil];
        [fm removeItemAtPath:extractDir error:nil];
        return @{@"success": @NO, @"error": cpErr.localizedDescription ?: [self locVi:@"Không thể cài đặt vào /Applications." en:@"Failed to install to /Applications."]};
    }

    NSTask *xattr = [[NSTask alloc] init];
    xattr.launchPath = @"/usr/bin/xattr";
    xattr.arguments = @[@"-cr", destApp];
    @try { [xattr launch]; [xattr waitUntilExit]; } @catch (NSException *e) {}

    [fm removeItemAtPath:zipPath error:nil];
    [fm removeItemAtPath:extractDir error:nil];

    pid_t pid = getpid();
    NSString *cmd = [NSString stringWithFormat:@"nohup sh -c 'while kill -0 %d 2>/dev/null; do sleep 0.1; done; sleep 0.2; /usr/bin/open -n \"%@\"' >/dev/null 2>&1 &", pid, destApp];
    NSTask *relaunch = [[NSTask alloc] init];
    relaunch.launchPath = @"/bin/sh";
    relaunch.arguments = @[@"-c", cmd];
    @try { [relaunch launch]; } @catch (NSException *e) {}

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        exit(0);
    });

    return @{@"success": @YES};
}

- (NSDictionary *)checkGitHubUpdate {
    NSDictionary *settings = [self loadSettingsDict];
    NSString *slug = [self normalizeGitHubRepoSlug:settings[@"github_update_repo"] ?: @""];
    if (!slug.length) slug = @"toda93/ai-account-switcher";
    NSArray<NSString *> *parts = [slug componentsSeparatedByString:@"/"];
    if (parts.count != 2 || !parts[0].length || !parts[1].length) {
        return @{@"success": @NO};
    }

    // Respect user-configured throttle cache (minimum & default: 10 minutes)
    NSInteger ghIntervalMins = MAX(10, [settings[@"github_check_interval_minutes"] integerValue] ?: 10);
    NSTimeInterval minIntervalSec = ghIntervalMins * 60.0;
    if (self.ghUpdateCachedResult && self.ghUpdateLastCheckedAt &&
        [[self.ghUpdateCachedResult[@"repo"] ?: @"" lowercaseString] isEqualToString:[slug lowercaseString]] &&
        [[NSDate date] timeIntervalSinceDate:self.ghUpdateLastCheckedAt] < minIntervalSec) {
        return self.ghUpdateCachedResult;
    }

    NSString *apiUrlStr = [NSString stringWithFormat:@"https://api.github.com/repos/%@/releases/latest", slug];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:apiUrlStr]];
    [req setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    [req setValue:@"AntigravitySwitcher" forHTTPHeaderField:@"User-Agent"];
    if (self.ghUpdateETag.length > 0 &&
        [[self.ghUpdateCachedResult[@"repo"] ?: @"" lowercaseString] isEqualToString:[slug lowercaseString]]) {
        [req setValue:self.ghUpdateETag forHTTPHeaderField:@"If-None-Match"];
    }
    req.timeoutInterval = 15.0;

    NSString *httpErr = nil;
    NSDictionary *resp = [self syncHttpRequest:req error:&httpErr];
    self.ghUpdateLastCheckedAt = [NSDate date];
    if (!resp) {
        return self.ghUpdateCachedResult ?: @{@"success": @NO};
    }
    NSInteger status = [resp[@"status"] integerValue];
    if (status == 304) {
        // Not Modified — costs 0 GitHub API rate-limit quota
        return self.ghUpdateCachedResult ?: @{@"success": @YES, @"has_update": @NO, @"repo": slug};
    }
    if (status == 403 || status == 429 || status != 200) {
        return self.ghUpdateCachedResult ?: @{@"success": @NO};
    }

    NSDictionary *release = [resp[@"json"] isKindOfClass:[NSDictionary class]] ? resp[@"json"] : nil;
    if (!release) return @{@"success": @NO};

    NSString *tagName = [release[@"tag_name"] isKindOfClass:[NSString class]] ? release[@"tag_name"] : @"";
    NSString *latestVer = tagName;
    if ([latestVer hasPrefix:@"v"] || [latestVer hasPrefix:@"V"]) {
        latestVer = [latestVer substringFromIndex:1];
    }
    NSString *currentVer = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"1.0.0";
    BOOL hasUpdate = (latestVer.length > 0 && [currentVer compare:latestVer options:NSNumericSearch] == NSOrderedAscending);

    BOOL hasZip = NO;
    NSArray *assets = [release[@"assets"] isKindOfClass:[NSArray class]] ? release[@"assets"] : @[];
    for (NSDictionary *a in assets) {
        NSString *name = [a[@"name"] isKindOfClass:[NSString class]] ? [a[@"name"] lowercaseString] : @"";
        if ([name hasSuffix:@".zip"]) {
            hasZip = YES;
            break;
        }
    }

    NSString *htmlUrl = [release[@"html_url"] isKindOfClass:[NSString class]] ? release[@"html_url"] : @"";
    NSDictionary *result = @{
        @"success": @YES,
        @"has_update": @(hasUpdate && hasZip),
        @"current_version": currentVer,
        @"latest_version": latestVer,
        @"release_url": htmlUrl,
        @"repo": slug
    };
    NSString *newEtag = [resp[@"etag"] isKindOfClass:[NSString class]] ? resp[@"etag"] : @"";
    if (newEtag.length > 0) self.ghUpdateETag = newEtag;
    self.ghUpdateCachedResult = result;
    return result;
}

- (NSDictionary *)updateAppFromGitHub:(NSString *)repoSlug {
    NSMutableDictionary *settings = [self loadSettingsDict];
    NSString *slug = [self normalizeGitHubRepoSlug:repoSlug];
    if (!slug.length) {
        slug = [self normalizeGitHubRepoSlug:settings[@"github_update_repo"] ?: @""];
    }
    if (!slug.length) {
        slug = @"toda93/ai-account-switcher";
    }
    NSArray<NSString *> *parts = [slug componentsSeparatedByString:@"/"];
    if (parts.count != 2 || !parts[0].length || !parts[1].length || [slug rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].location != NSNotFound) {
        return @{@"success": @NO, @"error": [self locVi:@"Vui lòng nhập GitHub repo dạng owner/repo (ví dụ: toda93/ai-account-switcher) trong Cài đặt." en:@"Please enter a GitHub repo in owner/repo format (e.g. toda93/ai-account-switcher) in Settings."]};
    }

    settings[@"github_update_repo"] = slug;
    NSData *sData = [NSJSONSerialization dataWithJSONObject:settings options:NSJSONWritingPrettyPrinted error:nil];
    if (sData) [sData writeToFile:[self settingsFilePath] atomically:YES];

    NSString *apiUrlStr = [NSString stringWithFormat:@"https://api.github.com/repos/%@/releases/latest", slug];
    NSURL *apiUrl = [NSURL URLWithString:apiUrlStr];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:apiUrl];
    [req setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    [req setValue:@"AntigravitySwitcher" forHTTPHeaderField:@"User-Agent"];
    req.timeoutInterval = 20.0;

    NSString *httpErr = nil;
    NSDictionary *resp = [self syncHttpRequest:req error:&httpErr];
    if (!resp) {
        return @{@"success": @NO, @"error": httpErr ?: [self locVi:@"Không kết nối được tới GitHub." en:@"Could not connect to GitHub."]};
    }
    NSInteger status = [resp[@"status"] integerValue];
    if (status == 404) {
        return @{@"success": @NO, @"error": [self locVi:@"Chưa có GitHub Release nào trên repo này. Hãy tạo Release và đính kèm AntigravitySwitcher.zip (chạy make release)." en:@"No GitHub Release found for this repository. Create a Release and attach AntigravitySwitcher.zip (run make release)."]};
    }
    if (status < 200 || status >= 300) {
        return @{@"success": @NO, @"error": [NSString stringWithFormat:[self locVi:@"GitHub API lỗi (HTTP %ld)." en:@"GitHub API error (HTTP %ld)."], (long)status]};
    }

    NSDictionary *release = [resp[@"json"] isKindOfClass:[NSDictionary class]] ? resp[@"json"] : nil;
    NSString *tagName = [release[@"tag_name"] isKindOfClass:[NSString class]] ? release[@"tag_name"] : @"";
    NSString *latestVer = tagName;
    if ([latestVer hasPrefix:@"v"] || [latestVer hasPrefix:@"V"]) {
        latestVer = [latestVer substringFromIndex:1];
    }
    NSString *currentVer = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"1.0.0";

    if (latestVer.length > 0 && [currentVer compare:latestVer options:NSNumericSearch] != NSOrderedAscending) {
        return @{
            @"success": @YES,
            @"up_to_date": @YES,
            @"current_version": currentVer,
            @"latest_version": latestVer
        };
    }

    NSArray *assets = [release[@"assets"] isKindOfClass:[NSArray class]] ? release[@"assets"] : @[];
    NSDictionary *zipAsset = nil;
    for (NSDictionary *a in assets) {
        NSString *name = [a[@"name"] isKindOfClass:[NSString class]] ? [a[@"name"] lowercaseString] : @"";
        if ([name hasSuffix:@".zip"] && [name containsString:@"antigravityswitcher"]) {
            zipAsset = a;
            break;
        }
    }
    if (!zipAsset) {
        for (NSDictionary *a in assets) {
            NSString *name = [a[@"name"] isKindOfClass:[NSString class]] ? [a[@"name"] lowercaseString] : @"";
            if ([name hasSuffix:@".zip"]) {
                zipAsset = a;
                break;
            }
        }
    }
    NSString *downloadUrlStr = zipAsset[@"browser_download_url"];
    if (![downloadUrlStr isKindOfClass:[NSString class]] || !downloadUrlStr.length) {
        return @{@"success": @NO, @"error": [self locVi:@"Release chưa có file AntigravitySwitcher.zip. Hãy chạy make release và upload file zip lên GitHub Release." en:@"Release is missing AntigravitySwitcher.zip. Run make release and upload the zip asset to GitHub Release."]};
    }

    NSURL *dlUrl = [NSURL URLWithString:downloadUrlStr];
    NSMutableURLRequest *dlReq = [NSMutableURLRequest requestWithURL:dlUrl];
    [dlReq setValue:@"AntigravitySwitcher" forHTTPHeaderField:@"User-Agent"];
    dlReq.timeoutInterval = 60.0;

    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    __block NSData *zipData = nil;
    __block NSInteger dlStatus = 0;
    __block NSError *dlErr = nil;

    NSURLSession *session = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration ephemeralSessionConfiguration]];
    [[session dataTaskWithRequest:dlReq completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        zipData = data;
        dlStatus = [(NSHTTPURLResponse *)response statusCode];
        dlErr = error;
        dispatch_semaphore_signal(sem);
    }] resume];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(65 * NSEC_PER_SEC)));
    [session invalidateAndCancel];

    if (dlErr || dlStatus < 200 || dlStatus >= 300 || zipData.length < 1024) {
        return @{@"success": @NO, @"error": dlErr.localizedDescription ?: [NSString stringWithFormat:[self locVi:@"Tải bản cập nhật thất bại (HTTP %ld)." en:@"Update download failed (HTTP %ld)."], (long)dlStatus]};
    }

    NSDictionary *installRes = [self installAndRelaunchFromZipData:zipData];
    if ([installRes[@"success"] boolValue]) {
        return @{@"success": @YES, @"up_to_date": @NO, @"latest_version": latestVer};
    }
    return installRes;
}

- (NSDictionary *)updateAppFromLanPeer:(NSString *)host pin:(NSString *)pin {
    NSString *trimmedHost = [host stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *trimmedPin = [pin stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!trimmedHost.length || !trimmedPin.length) {
        return @{@"success": @NO, @"error": [self locVi:@"Vui lòng nhập IP và mã PIN của Máy 1." en:@"Please enter Machine 1 IP and PIN."]};
    }

    NSURL *url = [self buildPeerUrlWithHost:trimmedHost path:@"/api/app-bundle"];
    if (!url) return @{@"success": @NO, @"error": [self locVi:@"Địa chỉ máy chủ không hợp lệ." en:@"Invalid host."]};

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"GET";
    [req setValue:trimmedPin forHTTPHeaderField:@"X-Sync-Pin"];
    req.timeoutInterval = 30.0;

    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    __block NSData *zipData = nil;
    __block NSInteger status = 0;
    __block NSError *reqErr = nil;

    NSURLSession *session = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration ephemeralSessionConfiguration]];
    [[session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        zipData = data;
        status = [(NSHTTPURLResponse *)response statusCode];
        reqErr = error;
        dispatch_semaphore_signal(sem);
    }] resume];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(35 * NSEC_PER_SEC)));
    [session invalidateAndCancel];

    if (reqErr || status == 0) {
        return @{@"success": @NO, @"error": reqErr.localizedDescription ?: [self locVi:@"Kết nối thất bại." en:@"Connection failed."]};
    }
    if (status == 401) {
        return @{@"success": @NO, @"error": [self locVi:@"Mã PIN đồng bộ không đúng." en:@"Invalid Sync PIN."]};
    }
    if (status < 200 || status >= 300 || zipData.length < 1024) {
        return @{@"success": @NO, @"error": [NSString stringWithFormat:[self locVi:@"Tải thất bại (HTTP %ld)." en:@"Download failed (HTTP %ld)."], (long)status]};
    }

    // Remember peer
    NSMutableDictionary *settings = [self loadSettingsDict];
    settings[@"lan_peer_host"] = trimmedHost;
    NSData *sData = [NSJSONSerialization dataWithJSONObject:settings options:NSJSONWritingPrettyPrinted error:nil];
    if (sData) [sData writeToFile:[self settingsFilePath] atomically:YES];
    [self vaultSaveKey:@"lan_peer_pin" value:trimmedPin];

    return [self installAndRelaunchFromZipData:zipData];
}

#pragma mark - 2-Way Custom Skill Sync (~/.gemini/config/skills)

- (NSString *)customSkillsRootPath {
    return [NSHomeDirectory() stringByAppendingPathComponent:@".gemini/config/skills"];
}

- (NSString *)skillsMetaFilePath {
    return [self.appSupportDir stringByAppendingPathComponent:@"skills_meta.json"];
}

- (BOOL)isValidSkillName:(NSString *)name {
    if (![name isKindOfClass:[NSString class]] || !name.length) return NO;
    if ([name hasPrefix:@"."]) return NO;
    if ([name containsString:@"/"] || [name containsString:@"\\"] || [name containsString:@".."]) return NO;
    return YES;
}

- (BOOL)isValidRelativeSkillFilePath:(NSString *)relPath {
    if (![relPath isKindOfClass:[NSString class]] || !relPath.length) return NO;
    if ([relPath hasPrefix:@"/"] || [relPath containsString:@"\\"]) return NO;
    NSArray<NSString *> *parts = [relPath componentsSeparatedByString:@"/"];
    for (NSString *part in parts) {
        if (!part.length || [part isEqualToString:@"."] || [part isEqualToString:@".."]) return NO;
    }
    return YES;
}

- (NSMutableDictionary *)loadSkillsMetaLocked {
    NSString *path = [self skillsMetaFilePath];
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (data) {
        NSDictionary *obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if ([obj isKindOfClass:[NSDictionary class]]) {
            return [obj mutableCopy];
        }
    }
    return [NSMutableDictionary dictionary];
}

- (void)saveSkillsMetaLocked:(NSDictionary *)meta {
    NSData *data = [NSJSONSerialization dataWithJSONObject:meta options:NSJSONWritingPrettyPrinted error:nil];
    if (data) {
        [data writeToFile:[self skillsMetaFilePath] atomically:YES];
    }
}

- (NSString *)computeSkillContentHash:(NSDictionary<NSString *, NSString *> *)files {
    NSArray<NSString *> *sortedKeys = [[files allKeys] sortedArrayUsingSelector:@selector(compare:)];
    NSMutableData *combined = [NSMutableData data];
    for (NSString *relPath in sortedKeys) {
        NSData *kData = [relPath dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
        NSData *vData = [files[relPath] dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
        uint8_t sep = 0;
        [combined appendData:kData];
        [combined appendBytes:&sep length:1];
        [combined appendData:vData];
        [combined appendBytes:&sep length:1];
    }
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(combined.bytes, (CC_LONG)combined.length, hash);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", hash[i]];
    }
    return hex;
}

- (NSString *)extractFrontmatterVersionFromMarkdown:(NSString *)md {
    if (![md isKindOfClass:[NSString class]] || !md.length) return nil;
    NSString *normalized = [md stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    if (![normalized hasPrefix:@"---"]) return nil;
    NSArray<NSString *> *lines = [normalized componentsSeparatedByString:@"\n"];
    if (lines.count < 3) return nil;
    NSString *first = [lines[0] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (![first isEqualToString:@"---"]) return nil;

    for (NSUInteger i = 1; i < lines.count; i++) {
        NSString *line = lines[i];
        NSString *trimmed = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if ([trimmed isEqualToString:@"---"]) break;
        if ([[trimmed lowercaseString] hasPrefix:@"version:"]) {
            NSString *val = [[trimmed substringFromIndex:8] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if (val.length >= 2 && (([val hasPrefix:@"\""] && [val hasSuffix:@"\""]) || ([val hasPrefix:@"'"] && [val hasSuffix:@"'"]))) {
                val = [val substringWithRange:NSMakeRange(1, val.length - 2)];
            }
            val = [val stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if ([val hasPrefix:@"v"] || [val hasPrefix:@"V"]) {
                val = [val substringFromIndex:1];
            }
            return val.length > 0 ? val : nil;
        }
    }
    return nil;
}

- (NSDictionary *)scanLocalSkillsDict {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [self customSkillsRootPath];
    NSMutableDictionary *result = [NSMutableDictionary dictionary];

    BOOL isDir = NO;
    if (![fm fileExistsAtPath:root isDirectory:&isDir] || !isDir) {
        return result;
    }

    NSArray<NSString *> *entries = [fm contentsOfDirectoryAtPath:root error:nil];
    if (!entries.count) return result;

    @synchronized (self.storeLock) {
        NSMutableDictionary *meta = [self loadSkillsMetaLocked];
        BOOL metaChanged = NO;

        for (NSString *skillName in [entries sortedArrayUsingSelector:@selector(compare:)]) {
            if (![self isValidSkillName:skillName]) continue;
            NSString *skillDir = [root stringByAppendingPathComponent:skillName];
            BOOL entryIsDir = NO;
            if (![fm fileExistsAtPath:skillDir isDirectory:&entryIsDir] || !entryIsDir) continue;

            NSMutableDictionary<NSString *, NSString *> *files = [NSMutableDictionary dictionary];
            NSDirectoryEnumerator *enumerator = [fm enumeratorAtPath:skillDir];
            NSString *relPath = nil;
            while ((relPath = [enumerator nextObject])) {
                if ([[relPath lastPathComponent] isEqualToString:@".DS_Store"]) continue;
                if ([relPath hasPrefix:@"."]) continue;
                if (![self isValidRelativeSkillFilePath:relPath]) continue;
                NSString *fullPath = [skillDir stringByAppendingPathComponent:relPath];
                NSDictionary *attrs = [fm attributesOfItemAtPath:fullPath error:nil];
                if (![attrs[NSFileType] isEqualToString:NSFileTypeRegular]) continue;
                unsigned long long fSize = [attrs[NSFileSize] unsignedLongLongValue];
                if (fSize > 2 * 1024 * 1024) continue;
                NSData *fData = [NSData dataWithContentsOfFile:fullPath];
                if (!fData) continue;
                NSString *text = [[NSString alloc] initWithData:fData encoding:NSUTF8StringEncoding];
                if (!text) continue; // skip binary files
                files[relPath] = text;
            }

            if (files.count == 0) continue;
            NSString *hash = [self computeSkillContentHash:files];
            NSDictionary *prev = [meta[skillName] isKindOfClass:[NSDictionary class]] ? meta[skillName] : nil;

            NSInteger version = 1;
            NSString *updatedAt = [self iso8601Now];
            NSString *lastSyncedHash = @"";
            NSInteger lastSyncedVer = 0;

            if (prev) {
                version = MAX(1, [prev[@"version"] integerValue]);
                updatedAt = prev[@"updated_at"] ?: updatedAt;
                lastSyncedHash = [prev[@"last_synced_hash"] isKindOfClass:[NSString class]] ? prev[@"last_synced_hash"] : @"";
                lastSyncedVer = [prev[@"last_synced_version"] integerValue];
                if (![prev[@"content_hash"] isEqualToString:hash]) {
                    version += 1;
                    updatedAt = [self iso8601Now];
                    metaChanged = YES;
                }
            } else {
                metaChanged = YES;
            }

            meta[skillName] = @{
                @"version": @(version),
                @"content_hash": hash,
                @"updated_at": updatedAt,
                @"last_synced_hash": lastSyncedHash,
                @"last_synced_version": @(lastSyncedVer)
            };

            NSString *fmVersion = [self extractFrontmatterVersionFromMarkdown:files[@"SKILL.md"]];
            NSString *displayVersion = fmVersion.length > 0 ? fmVersion : [NSString stringWithFormat:@"%ld", (long)version];

            result[skillName] = @{
                @"name": skillName,
                @"version": @(version),
                @"display_version": displayVersion,
                @"content_hash": hash,
                @"updated_at": updatedAt,
                @"last_synced_hash": lastSyncedHash,
                @"last_synced_version": @(lastSyncedVer),
                @"files": files
            };
        }

        if (metaChanged) {
            [self saveSkillsMetaLocked:meta];
        }
    }

    return result;
}

- (BOOL)writeLocalSkill:(NSString *)skillName files:(NSDictionary *)files version:(NSInteger)version contentHash:(NSString *)hash markSynced:(BOOL)markSynced {
    if (![self isValidSkillName:skillName] || !files.count) return NO;
    for (NSString *relPath in files.allKeys) {
        if (![self isValidRelativeSkillFilePath:relPath]) return NO;
        if (![files[relPath] isKindOfClass:[NSString class]]) return NO;
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [self customSkillsRootPath];
    [fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:nil];

    NSString *skillDir = [root stringByAppendingPathComponent:skillName];
    [fm removeItemAtPath:skillDir error:nil];
    if (![fm createDirectoryAtPath:skillDir withIntermediateDirectories:YES attributes:nil error:nil]) {
        return NO;
    }

    for (NSString *relPath in files.allKeys) {
        NSString *fullPath = [skillDir stringByAppendingPathComponent:relPath];
        NSString *parent = [fullPath stringByDeletingLastPathComponent];
        [fm createDirectoryAtPath:parent withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *content = files[relPath];
        NSError *wErr = nil;
        if (![content writeToFile:fullPath atomically:YES encoding:NSUTF8StringEncoding error:&wErr]) {
            return NO;
        }
    }

    NSString *finalHash = hash.length ? hash : [self computeSkillContentHash:files];
    NSInteger finalVer = MAX(1, version);
    @synchronized (self.storeLock) {
        NSMutableDictionary *meta = [self loadSkillsMetaLocked];
        NSDictionary *prev = [meta[skillName] isKindOfClass:[NSDictionary class]] ? meta[skillName] : nil;
        NSString *lastSyncedHash = markSynced ? finalHash : (prev[@"last_synced_hash"] ?: @"");
        NSInteger lastSyncedVer = markSynced ? finalVer : [prev[@"last_synced_version"] integerValue];
        meta[skillName] = @{
            @"version": @(finalVer),
            @"content_hash": finalHash,
            @"updated_at": [self iso8601Now],
            @"last_synced_hash": lastSyncedHash,
            @"last_synced_version": @(lastSyncedVer)
        };
        [self saveSkillsMetaLocked:meta];
    }
    return YES;
}

- (void)markLocalSkillSynced:(NSString *)skillName version:(NSInteger)version contentHash:(NSString *)hash {
    if (![self isValidSkillName:skillName] || !hash.length) return;
    @synchronized (self.storeLock) {
        NSMutableDictionary *meta = [self loadSkillsMetaLocked];
        NSDictionary *prev = [meta[skillName] isKindOfClass:[NSDictionary class]] ? meta[skillName] : nil;
        NSInteger finalVer = MAX(1, version);
        meta[skillName] = @{
            @"version": @(finalVer),
            @"content_hash": hash,
            @"updated_at": prev[@"updated_at"] ?: [self iso8601Now],
            @"last_synced_hash": hash,
            @"last_synced_version": @(finalVer)
        };
        [self saveSkillsMetaLocked:meta];
    }
}

- (NSDictionary *)listLocalSkills {
    return @{@"success": @YES, @"skills": [self scanLocalSkillsDict]};
}

- (NSDictionary *)openSkillsFolder:(NSString *)skillName {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [self customSkillsRootPath];
    [fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *target = root;
    if ([self isValidSkillName:skillName]) {
        NSString *candidate = [root stringByAppendingPathComponent:skillName];
        if ([fm fileExistsAtPath:candidate]) {
            target = candidate;
        }
    }
    [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:target]];
    return @{@"success": @YES};
}

- (NSDictionary *)compareSkillsWithPeer:(NSString *)host pin:(NSString *)pin {
    NSString *trimmedHost = [host stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *trimmedPin = [pin stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!trimmedHost.length) {
        return @{@"success": @NO, @"error": [self locVi:@"Vui lòng nhập IP máy nguồn hoặc Cloudflare URL." en:@"Please enter the source machine IP or Cloudflare URL."]};
    }
    if (!trimmedPin.length) {
        return @{@"success": @NO, @"error": [self locVi:@"Vui lòng nhập mã PIN 6 chữ số." en:@"Please enter the 6-digit Sync PIN."]};
    }

    NSURL *url = [self buildPeerUrlWithHost:trimmedHost path:@"/api/skills"];
    if (!url) {
        return @{@"success": @NO, @"error": [self locVi:@"Định dạng IP hoặc URL không hợp lệ." en:@"Invalid IP or URL format."]};
    }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"GET";
    [req setValue:trimmedPin forHTTPHeaderField:@"X-Sync-Pin"];
    req.timeoutInterval = 20.0;

    NSString *httpErr = nil;
    NSDictionary *resp = [self syncHttpRequest:req error:&httpErr];
    if (!resp) {
        return @{@"success": @NO, @"error": httpErr ?: [self locVi:@"Không kết nối được tới máy kia." en:@"Could not connect to peer."]};
    }
    NSInteger status = [resp[@"status"] integerValue];
    NSDictionary *json = [resp[@"json"] isKindOfClass:[NSDictionary class]] ? resp[@"json"] : nil;
    if (status == 401) {
        return @{@"success": @NO, @"error": [self locVi:@"Mã PIN đồng bộ không đúng." en:@"Invalid Sync PIN."]};
    }
    if (status == 404) {
        return @{@"success": @NO, @"error": [self locVi:@"Máy kia chưa cập nhật bản hỗ trợ Skill Sync. Hãy cập nhật app trên máy kia." en:@"The peer machine is running an older version without Skill Sync support. Please update the app on the peer machine."]};
    }
    if (status < 200 || status >= 300 || ![json[@"success"] boolValue]) {
        return @{@"success": @NO, @"error": json[@"error"] ?: [NSString stringWithFormat:[self locVi:@"So sánh skill thất bại (HTTP %ld)." en:@"Skill compare failed (HTTP %ld)."], (long)status]};
    }

    // Remember peer host & PIN
    NSMutableDictionary *settings = [self loadSettingsDict];
    settings[@"lan_peer_host"] = trimmedHost;
    NSData *sData = [NSJSONSerialization dataWithJSONObject:settings options:NSJSONWritingPrettyPrinted error:nil];
    if (sData) [sData writeToFile:[self settingsFilePath] atomically:YES];
    [self vaultSaveKey:@"lan_peer_pin" value:trimmedPin];

    NSDictionary *remoteSkills = [json[@"skills"] isKindOfClass:[NSDictionary class]] ? json[@"skills"] : @{};
    NSString *remoteMachine = [json[@"machine_name"] isKindOfClass:[NSString class]] ? json[@"machine_name"] : trimmedHost;
    NSDictionary *localSkills = [self scanLocalSkillsDict];

    NSMutableSet<NSString *> *allNames = [NSMutableSet setWithArray:localSkills.allKeys];
    [allNames addObjectsFromArray:remoteSkills.allKeys];
    NSArray<NSString *> *sortedNames = [[allNames allObjects] sortedArrayUsingSelector:@selector(compare:)];

    NSMutableArray *autoPull = [NSMutableArray array];
    NSMutableArray *autoPush = [NSMutableArray array];
    NSMutableArray *same = [NSMutableArray array];
    NSMutableArray *conflicts = [NSMutableArray array];

    for (NSString *name in sortedNames) {
        NSDictionary *l = localSkills[name];
        NSDictionary *r = remoteSkills[name];
        if (!l && r) {
            [autoPull addObject:@{
                @"name": name,
                @"remote_version": r[@"version"] ?: @1,
                @"content_hash": r[@"content_hash"] ?: @"",
                @"files": r[@"files"] ?: @{}
            }];
        } else if (l && !r) {
            [autoPush addObject:@{
                @"name": name,
                @"local_version": l[@"version"] ?: @1,
                @"content_hash": l[@"content_hash"] ?: @"",
                @"files": l[@"files"] ?: @{}
            }];
        } else if (l && r) {
            NSString *lHash = l[@"content_hash"] ?: @"";
            NSString *rHash = r[@"content_hash"] ?: @"";
            NSInteger lVer = [l[@"version"] integerValue];
            NSInteger rVer = [r[@"version"] integerValue];
            if ([lHash isEqualToString:rHash]) {
                [same addObject:@{
                    @"name": name,
                    @"version": @(MAX(lVer, rVer)),
                    @"content_hash": lHash
                }];
            } else {
                NSString *lastSyncedHash = l[@"last_synced_hash"] ?: @"";
                if (lastSyncedHash.length > 0 && [lHash isEqualToString:lastSyncedHash] && ![rHash isEqualToString:lastSyncedHash]) {
                    [autoPull addObject:@{
                        @"name": name,
                        @"remote_version": r[@"version"] ?: @1,
                        @"content_hash": rHash,
                        @"files": r[@"files"] ?: @{}
                    }];
                } else if (lastSyncedHash.length > 0 && [rHash isEqualToString:lastSyncedHash] && ![lHash isEqualToString:lastSyncedHash]) {
                    [autoPush addObject:@{
                        @"name": name,
                        @"local_version": l[@"version"] ?: @1,
                        @"content_hash": lHash,
                        @"files": l[@"files"] ?: @{}
                    }];
                } else {
                    [conflicts addObject:@{
                        @"name": name,
                        @"local": l,
                        @"remote": r
                    }];
                }
            }
        }
    }

    return @{
        @"success": @YES,
        @"remote_machine": remoteMachine,
        @"local_machine": [NSProcessInfo processInfo].hostName ?: @"Local Mac",
        @"auto_pull": autoPull,
        @"auto_push": autoPush,
        @"same": same,
        @"conflicts": conflicts
    };
}

- (NSDictionary *)applySkillsSyncWithPeer:(NSString *)host pin:(NSString *)pin resolutions:(NSDictionary *)resolutions {
    NSDictionary *cmp = [self compareSkillsWithPeer:host pin:pin];
    if (![cmp[@"success"] boolValue]) {
        return cmp;
    }

    NSString *trimmedHost = [host stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *trimmedPin = [pin stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

    NSMutableArray *toWriteLocal = [NSMutableArray array];
    NSMutableArray *toMarkLocalSame = [NSMutableArray array];
    NSMutableArray *toPushRemote = [NSMutableArray array];
    NSMutableArray *toMarkRemoteSame = [NSMutableArray array];

    NSInteger pulledCount = 0;
    NSInteger pushedCount = 0;
    NSInteger sameCount = 0;
    NSInteger resolvedCount = 0;
    NSInteger skippedCount = 0;

    for (NSDictionary *item in cmp[@"auto_pull"]) {
        NSString *name = item[@"name"];
        NSInteger ver = MAX(1, [item[@"remote_version"] integerValue]);
        NSString *hash = item[@"content_hash"] ?: @"";
        NSDictionary *files = item[@"files"] ?: @{};
        [toWriteLocal addObject:@{@"name": name, @"version": @(ver), @"content_hash": hash, @"files": files}];
        [toMarkRemoteSame addObject:@{@"name": name, @"version": @(ver), @"content_hash": hash}];
        pulledCount++;
    }

    for (NSDictionary *item in cmp[@"auto_push"]) {
        NSString *name = item[@"name"];
        NSInteger ver = MAX(1, [item[@"local_version"] integerValue]);
        NSString *hash = item[@"content_hash"] ?: @"";
        NSDictionary *files = item[@"files"] ?: @{};
        [toPushRemote addObject:@{@"name": name, @"version": @(ver), @"content_hash": hash, @"files": files}];
        [toMarkLocalSame addObject:@{@"name": name, @"version": @(ver), @"content_hash": hash}];
        pushedCount++;
    }

    for (NSDictionary *item in cmp[@"same"]) {
        NSString *name = item[@"name"];
        NSInteger ver = MAX(1, [item[@"version"] integerValue]);
        NSString *hash = item[@"content_hash"] ?: @"";
        [toMarkLocalSame addObject:@{@"name": name, @"version": @(ver), @"content_hash": hash}];
        [toMarkRemoteSame addObject:@{@"name": name, @"version": @(ver), @"content_hash": hash}];
        sameCount++;
    }

    for (NSDictionary *c in cmp[@"conflicts"]) {
        NSString *name = c[@"name"];
        NSDictionary *l = c[@"local"];
        NSDictionary *r = c[@"remote"];
        NSString *choice = [resolutions[name] isKindOfClass:[NSString class]] ? resolutions[name] : @"skip";
        NSInteger mergedVer = MAX([l[@"version"] integerValue], [r[@"version"] integerValue]) + 1;

        if ([choice isEqualToString:@"use_local"]) {
            NSString *hash = l[@"content_hash"] ?: @"";
            [toPushRemote addObject:@{@"name": name, @"version": @(mergedVer), @"content_hash": hash, @"files": l[@"files"] ?: @{}}];
            [toMarkLocalSame addObject:@{@"name": name, @"version": @(mergedVer), @"content_hash": hash}];
            resolvedCount++;
        } else if ([choice isEqualToString:@"use_remote"]) {
            NSString *hash = r[@"content_hash"] ?: @"";
            [toWriteLocal addObject:@{@"name": name, @"version": @(mergedVer), @"content_hash": hash, @"files": r[@"files"] ?: @{}}];
            [toMarkRemoteSame addObject:@{@"name": name, @"version": @(mergedVer), @"content_hash": hash}];
            resolvedCount++;
        } else {
            skippedCount++;
        }
    }

    if (toPushRemote.count > 0 || toMarkRemoteSame.count > 0) {
        NSURL *url = [self buildPeerUrlWithHost:trimmedHost path:@"/api/skills/apply"];
        if (!url) return @{@"success": @NO, @"error": [self locVi:@"Địa chỉ máy chủ không hợp lệ." en:@"Invalid host."]};
        NSDictionary *payload = @{
            @"skills": toPushRemote,
            @"mark_same": toMarkRemoteSame
        };
        NSData *bodyData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
        req.HTTPMethod = @"POST";
        [req setValue:trimmedPin forHTTPHeaderField:@"X-Sync-Pin"];
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        req.HTTPBody = bodyData;
        req.timeoutInterval = 30.0;

        NSString *httpErr = nil;
        NSDictionary *resp = [self syncHttpRequest:req error:&httpErr];
        if (!resp) {
            return @{@"success": @NO, @"error": httpErr ?: [self locVi:@"Không thể gửi skills sang máy kia." en:@"Failed to push skills to peer."]};
        }
        NSInteger status = [resp[@"status"] integerValue];
        NSDictionary *json = [resp[@"json"] isKindOfClass:[NSDictionary class]] ? resp[@"json"] : nil;
        if (status < 200 || status >= 300 || ![json[@"success"] boolValue]) {
            return @{@"success": @NO, @"error": json[@"error"] ?: [NSString stringWithFormat:[self locVi:@"Áp dụng skill từ xa thất bại (HTTP %ld)." en:@"Remote apply failed (HTTP %ld)."], (long)status]};
        }
    }

    for (NSDictionary *sk in toWriteLocal) {
        [self writeLocalSkill:sk[@"name"] files:sk[@"files"] version:[sk[@"version"] integerValue] contentHash:sk[@"content_hash"] markSynced:YES];
    }
    for (NSDictionary *sk in toMarkLocalSame) {
        [self markLocalSkillSynced:sk[@"name"] version:[sk[@"version"] integerValue] contentHash:sk[@"content_hash"]];
    }

    return @{
        @"success": @YES,
        @"pulled": @(pulledCount),
        @"pushed": @(pushedCount),
        @"resolved": @(resolvedCount),
        @"same": @(sameCount),
        @"skipped": @(skippedCount)
    };
}

#pragma mark - ChatGPT (Codex Desktop /Applications/ChatGPT.app) Accounts & Skills

- (NSString *)chatGPTAuthFilePath {
    return [NSHomeDirectory() stringByAppendingPathComponent:@".codex/auth.json"];
}

- (NSString *)chatGPTAccountsFilePath {
    return [self.appSupportDir stringByAppendingPathComponent:@"chatgpt_accounts.json"];
}

- (NSString *)chatGPTSkillsRootPath {
    return [NSHomeDirectory() stringByAppendingPathComponent:@".codex/skills"];
}

- (NSString *)chatGPTSkillsMetaFilePath {
    return [self.appSupportDir stringByAppendingPathComponent:@"chatgpt_skills_meta.json"];
}

- (NSString *)chatGPTVaultKeyForAccountId:(NSString *)accountId {
    return [NSString stringWithFormat:@"chatgpt_%@", accountId ?: @""];
}

- (NSMutableDictionary *)loadChatGPTAccountsStoreLocked {
    NSData *data = [NSData dataWithContentsOfFile:[self chatGPTAccountsFilePath]];
    if (data) {
        NSDictionary *obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if ([obj isKindOfClass:[NSDictionary class]]) {
            NSMutableDictionary *mut = [obj mutableCopy];
            if (![mut[@"accounts"] isKindOfClass:[NSArray class]]) mut[@"accounts"] = [NSMutableArray array];
            else mut[@"accounts"] = [mut[@"accounts"] mutableCopy];
            return mut;
        }
    }
    return [@{@"accounts": [NSMutableArray array], @"current_account_id": [NSNull null]} mutableCopy];
}

- (void)saveChatGPTAccountsStoreLocked:(NSDictionary *)store {
    NSData *data = [NSJSONSerialization dataWithJSONObject:store options:NSJSONWritingPrettyPrinted error:nil];
    if (data) {
        [data writeToFile:[self chatGPTAccountsFilePath] atomically:YES];
    }
}

- (BOOL)isChatGPTRunning {
    for (NSRunningApplication *app in [[NSWorkspace sharedWorkspace] runningApplications]) {
        NSString *bundlePath = app.bundleURL.path ?: @"";
        NSString *bundleId = app.bundleIdentifier ?: @"";
        if ([bundlePath containsString:@"ChatGPT.app"] || [bundleId isEqualToString:@"com.openai.codex"] || [bundleId isEqualToString:@"com.openai.chat"]) {
            return YES;
        }
    }
    return NO;
}

- (BOOL)quitChatGPTIfRunning {
    NSTask *task = [[NSTask alloc] init];
    task.launchPath = @"/usr/bin/osascript";
    task.arguments = @[@"-e", @"if application \"ChatGPT\" is running then quit app \"ChatGPT\""];
    task.standardOutput = [NSPipe pipe];
    task.standardError = [NSPipe pipe];
    @try { [task launch]; [task waitUntilExit]; } @catch (NSException *e) {}

    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:6.0];
    while ([[NSDate date] compare:deadline] == NSOrderedAscending) {
        if (![self isChatGPTRunning]) return YES;
        [NSThread sleepForTimeInterval:0.25];
    }
    return ![self isChatGPTRunning];
}

- (NSDictionary *)relaunchChatGPT {
    NSString *target = @"/Applications/ChatGPT.app";
    if (![[NSFileManager defaultManager] fileExistsAtPath:target]) {
        return @{@"success": @NO, @"error": [self locVi:@"Không tìm thấy ChatGPT.app trong /Applications." en:@"ChatGPT.app not found in /Applications."]};
    }
    NSTask *task = [[NSTask alloc] init];
    task.launchPath = @"/usr/bin/open";
    task.arguments = @[target];
    @try {
        [task launch];
        [task waitUntilExit];
        return @{@"success": @(task.terminationStatus == 0)};
    } @catch (NSException *e) {
        return @{@"success": @NO, @"error": e.reason ?: [self locVi:@"Không thể mở ChatGPT." en:@"Failed to launch ChatGPT."]};
    }
}

- (NSDictionary *)parseChatGPTAuthJson:(NSString *)rawJson {
    if (!rawJson.length) return nil;
    NSData *data = [rawJson dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *obj = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![obj isKindOfClass:[NSDictionary class]]) return nil;
    NSDictionary *tokens = [obj[@"tokens"] isKindOfClass:[NSDictionary class]] ? obj[@"tokens"] : nil;
    NSString *idToken = tokens && [tokens[@"id_token"] isKindOfClass:[NSString class]] ? tokens[@"id_token"] : nil;
    NSString *refreshToken = tokens && [tokens[@"refresh_token"] isKindOfClass:[NSString class]] ? tokens[@"refresh_token"] : nil;
    NSString *apiKey = [obj[@"OPENAI_API_KEY"] isKindOfClass:[NSString class]] ? obj[@"OPENAI_API_KEY"] : nil;
    if (!refreshToken.length && !idToken.length && !apiKey.length) return nil;

    NSString *email = nil;
    NSString *name = nil;
    NSString *planType = nil;
    if (idToken.length) {
        NSArray *parts = [idToken componentsSeparatedByString:@"."];
        if (parts.count >= 2) {
            NSMutableString *b64 = [parts[1] mutableCopy];
            [b64 replaceOccurrencesOfString:@"-" withString:@"+" options:0 range:NSMakeRange(0, b64.length)];
            [b64 replaceOccurrencesOfString:@"_" withString:@"/" options:0 range:NSMakeRange(0, b64.length)];
            while (b64.length % 4 != 0) [b64 appendString:@"="];
            NSData *cData = [[NSData alloc] initWithBase64EncodedString:b64 options:0];
            NSDictionary *claims = cData ? [NSJSONSerialization JSONObjectWithData:cData options:0 error:nil] : nil;
            if ([claims isKindOfClass:[NSDictionary class]]) {
                if ([claims[@"email"] isKindOfClass:[NSString class]]) email = claims[@"email"];
                if ([claims[@"name"] isKindOfClass:[NSString class]]) name = claims[@"name"];
                NSDictionary *authClaim = [claims[@"https://api.openai.com/auth"] isKindOfClass:[NSDictionary class]] ? claims[@"https://api.openai.com/auth"] : nil;
                if (authClaim && [authClaim[@"chatgpt_plan_type"] isKindOfClass:[NSString class]]) {
                    planType = authClaim[@"chatgpt_plan_type"];
                }
            }
        }
    }
    NSString *fpSource = refreshToken.length ? refreshToken : (idToken.length ? idToken : apiKey);
    NSString *fp = [self tokenFingerprint:fpSource];
    if (!email.length) {
        email = [NSString stringWithFormat:@"chatgpt-%@", [fp substringToIndex:MIN((NSUInteger)8, fp.length)]];
    }
    return @{
        @"email": email,
        @"name": name ?: @"",
        @"plan_type": planType ?: @"",
        @"auth_mode": [obj[@"auth_mode"] isKindOfClass:[NSString class]] ? obj[@"auth_mode"] : @"chatgpt",
        @"last_refresh": [obj[@"last_refresh"] isKindOfClass:[NSString class]] ? obj[@"last_refresh"] : @"",
        @"fingerprint": fp
    };
}

- (NSString *)chatGPTWindowLabelForKey:(NSString *)fallbackKey seconds:(double)limitSec {
    if (limitSec >= 518400 && limitSec <= 691200) return @"Weekly Limit";
    if (limitSec >= 14400 && limitSec <= 21600) return @"5h Limit";
    if (limitSec > 0 && limitSec < 86400) {
        return [NSString stringWithFormat:@"%ldh Limit", (long)llround(limitSec / 3600.0)];
    }
    if (limitSec >= 86400) {
        return [NSString stringWithFormat:@"%ldd Limit", (long)llround(limitSec / 86400.0)];
    }
    return fallbackKey;
}

- (NSDictionary *)chatGPTQuotaItemFromWindow:(NSDictionary *)win fallbackLabel:(NSString *)fallbackLabel {
    if (![win isKindOfClass:[NSDictionary class]]) return nil;
    id usedObj = win[@"used_percent"];
    if (![usedObj isKindOfClass:[NSNumber class]]) return nil;
    double usedPct = [usedObj doubleValue];
    NSInteger remainingPct = (NSInteger)llround(MAX(0.0, MIN(100.0, 100.0 - usedPct)));

    double limitSec = [win[@"limit_window_seconds"] isKindOfClass:[NSNumber class]] ? [win[@"limit_window_seconds"] doubleValue] : 0;
    NSString *label = [self chatGPTWindowLabelForKey:fallbackLabel seconds:limitSec];

    NSString *resetAtIso = @"";
    NSISO8601DateFormatter *fmt = [[NSISO8601DateFormatter alloc] init];
    if ([win[@"reset_at"] isKindOfClass:[NSNumber class]]) {
        double ts = [win[@"reset_at"] doubleValue];
        if (ts > 0) resetAtIso = [fmt stringFromDate:[NSDate dateWithTimeIntervalSince1970:ts]];
    } else if ([win[@"reset_after_seconds"] isKindOfClass:[NSNumber class]]) {
        double afterSec = [win[@"reset_after_seconds"] doubleValue];
        if (afterSec > 0) resetAtIso = [fmt stringFromDate:[NSDate dateWithTimeIntervalSinceNow:afterSec]];
    }

    return @{
        @"model_name": label,
        @"percent_remaining": @(remainingPct),
        @"reset_at": resetAtIso
    };
}

- (NSDictionary *)fetchChatGPTUsageForAuthJson:(NSString *)rawJson {
    if (!rawJson.length) {
        return @{@"success": @NO, @"error": [self locVi:@"Không tìm thấy phiên ChatGPT." en:@"ChatGPT session not found."]};
    }
    NSData *data = [rawJson dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *obj = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    NSDictionary *tokens = [obj isKindOfClass:[NSDictionary class]] ? obj[@"tokens"] : nil;
    NSString *accessToken = [tokens isKindOfClass:[NSDictionary class]] && [tokens[@"access_token"] isKindOfClass:[NSString class]] ? tokens[@"access_token"] : @"";
    NSString *accountId = [tokens isKindOfClass:[NSDictionary class]] && [tokens[@"account_id"] isKindOfClass:[NSString class]] ? tokens[@"account_id"] : @"";
    if (!accessToken.length) {
        return @{@"success": @NO, @"error": [self locVi:@"Thiếu access_token trong phiên ChatGPT." en:@"Missing access_token in ChatGPT session."]};
    }

    NSURL *url = [NSURL URLWithString:@"https://chatgpt.com/backend-api/wham/usage"];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:12.0];
    req.HTTPMethod = @"GET";
    [req setValue:[NSString stringWithFormat:@"Bearer %@", accessToken] forHTTPHeaderField:@"Authorization"];
    if (accountId.length) {
        [req setValue:accountId forHTTPHeaderField:@"ChatGPT-Account-Id"];
    }
    [req setValue:@"codex-cli" forHTTPHeaderField:@"User-Agent"];
    [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];

    __block NSData *respData = nil;
    __block NSHTTPURLResponse *httpResp = nil;
    __block NSError *netErr = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        respData = d;
        if ([r isKindOfClass:[NSHTTPURLResponse class]]) httpResp = (NSHTTPURLResponse *)r;
        netErr = e;
        dispatch_semaphore_signal(sem);
    }];
    [task resume];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15.0 * NSEC_PER_SEC)));

    if (netErr) {
        return @{@"success": @NO, @"error": netErr.localizedDescription ?: [self locVi:@"Lỗi kết nối khi lấy quota ChatGPT." en:@"Network error while fetching ChatGPT quota."]};
    }
    if (!httpResp || httpResp.statusCode < 200 || httpResp.statusCode >= 300) {
        NSInteger code = httpResp ? httpResp.statusCode : 0;
        if (code == 401 || code == 403) {
            return @{@"success": @NO, @"error": [self locVi:@"Phiên ChatGPT đã hết hạn (401/403). Hãy đăng nhập lại và bấm '+ Lấy phiên hiện tại'." en:@"ChatGPT session expired (401/403). Please sign in again and click '+ Import current'."]};
        }
        return @{@"success": @NO, @"error": [self locVi:[NSString stringWithFormat:@"API quota ChatGPT trả lỗi HTTP %ld.", (long)code] en:[NSString stringWithFormat:@"ChatGPT quota API returned HTTP %ld.", (long)code]]};
    }

    NSDictionary *usage = respData ? [NSJSONSerialization JSONObjectWithData:respData options:0 error:nil] : nil;
    if (![usage isKindOfClass:[NSDictionary class]]) {
        return @{@"success": @NO, @"error": [self locVi:@"Dữ liệu quota ChatGPT không hợp lệ." en:@"Invalid ChatGPT quota response."]};
    }

    NSMutableArray *quotaItems = [NSMutableArray array];
    NSDictionary *rateLimit = [usage[@"rate_limit"] isKindOfClass:[NSDictionary class]] ? usage[@"rate_limit"] : nil;
    if (rateLimit) {
        NSDictionary *primary = [self chatGPTQuotaItemFromWindow:rateLimit[@"primary_window"] fallbackLabel:@"5h Limit"];
        if (primary) [quotaItems addObject:primary];
        NSDictionary *secondary = [self chatGPTQuotaItemFromWindow:rateLimit[@"secondary_window"] fallbackLabel:@"Weekly Limit"];
        if (secondary) [quotaItems addObject:secondary];
    }
    NSDictionary *crLimit = [usage[@"code_review_rate_limit"] isKindOfClass:[NSDictionary class]] ? usage[@"code_review_rate_limit"] : nil;
    if (crLimit) {
        NSDictionary *crPrimary = [self chatGPTQuotaItemFromWindow:crLimit[@"primary_window"] fallbackLabel:@"Code Review"];
        if (crPrimary) [quotaItems addObject:crPrimary];
    }

    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    result[@"success"] = @YES;
    result[@"quota"] = quotaItems;
    if ([usage[@"plan_type"] isKindOfClass:[NSString class]]) {
        result[@"plan_type"] = usage[@"plan_type"];
    }
    if (rateLimit && [rateLimit[@"limit_reached"] isKindOfClass:[NSNumber class]]) {
        result[@"limit_reached"] = rateLimit[@"limit_reached"];
    }
    return result;
}

- (NSDictionary *)listChatGPTAccounts {
    @synchronized (self.storeLock) {
        NSMutableDictionary *store = [self loadChatGPTAccountsStoreLocked];
        NSString *rawLive = [NSString stringWithContentsOfFile:[self chatGPTAuthFilePath] encoding:NSUTF8StringEncoding error:nil];
        NSDictionary *liveInfo = [self parseChatGPTAuthJson:rawLive];
        if (liveInfo) {
            NSString *liveFp = liveInfo[@"fingerprint"];
            NSString *liveEmail = [liveInfo[@"email"] lowercaseString];
            for (NSDictionary *acc in store[@"accounts"]) {
                if ([acc[@"token_fingerprint"] isEqualToString:liveFp] || [[acc[@"email"] lowercaseString] isEqualToString:liveEmail]) {
                    store[@"current_account_id"] = acc[@"id"];
                    // Self-heal legacy truncated Keychain items using chunked vault storage
                    NSString *key = [self chatGPTVaultKeyForAccountId:acc[@"id"]];
                    if (rawLive.length && ![self vaultLoadKey:key].length) {
                        [self vaultSaveKey:key value:rawLive];
                    }
                    [self saveChatGPTAccountsStoreLocked:store];
                    break;
                }
            }
        }
        return @{
            @"success": @YES,
            @"accounts": store[@"accounts"] ?: @[],
            @"current_account_id": store[@"current_account_id"] ?: [NSNull null],
            @"app_running": @([self isChatGPTRunning])
        };
    }
}

- (NSDictionary *)importCurrentChatGPTSession {
    NSString *authPath = [self chatGPTAuthFilePath];
    NSString *rawJson = [NSString stringWithContentsOfFile:authPath encoding:NSUTF8StringEncoding error:nil];
    if (!rawJson.length) {
        return @{@"success": @NO, @"error": [self locVi:@"Không tìm thấy phiên ChatGPT (~/.codex/auth.json)." en:@"No active ChatGPT session found (~/.codex/auth.json)."]};
    }
    NSDictionary *info = [self parseChatGPTAuthJson:rawJson];
    if (!info) {
        return @{@"success": @NO, @"error": [self locVi:@"Không đọc được thông tin phiên từ ~/.codex/auth.json." en:@"Could not parse ~/.codex/auth.json."]};
    }

    NSString *email = info[@"email"];
    NSString *fp = info[@"fingerprint"];
    @synchronized (self.storeLock) {
        NSMutableDictionary *store = [self loadChatGPTAccountsStoreLocked];
        NSMutableArray *accounts = store[@"accounts"];
        NSMutableDictionary *target = nil;
        for (NSUInteger i = 0; i < accounts.count; i++) {
            NSDictionary *acc = accounts[i];
            if ([[acc[@"email"] lowercaseString] isEqualToString:[email lowercaseString]] || [acc[@"token_fingerprint"] isEqualToString:fp]) {
                target = [acc mutableCopy];
                accounts[i] = target;
                break;
            }
        }
        if (!target) {
            target = [@{
                @"id": [[NSUUID UUID] UUIDString],
                @"email": email,
                @"created_at": [self iso8601Now],
                @"protected": @NO,
                @"label": [NSNull null]
            } mutableCopy];
            [accounts addObject:target];
        }
        target[@"email"] = email;
        target[@"name"] = info[@"name"] ?: @"";
        target[@"plan_type"] = info[@"plan_type"] ?: @"";
        target[@"auth_mode"] = info[@"auth_mode"] ?: @"chatgpt";
        target[@"last_refresh"] = info[@"last_refresh"] ?: @"";
        target[@"token_fingerprint"] = fp;
        target[@"source_machine"] = [self localMachineDisplayName];
        target[@"updated_at"] = [self iso8601Now];
        if ([store[@"deleted_accounts"] isKindOfClass:[NSDictionary class]]) {
            NSMutableDictionary *del = [store[@"deleted_accounts"] mutableCopy];
            [del removeObjectForKey:[email lowercaseString]];
            store[@"deleted_accounts"] = del;
        }
        if (![self vaultSaveKey:[self chatGPTVaultKeyForAccountId:target[@"id"]] value:rawJson]) {
            return @{@"success": @NO, @"error": [self locVi:@"Không thể lưu phiên ChatGPT vào macOS Keychain." en:@"Failed to save ChatGPT session to macOS Keychain."]};
        }
        store[@"current_account_id"] = target[@"id"];
        [self saveChatGPTAccountsStoreLocked:store];
        return @{@"success": @YES, @"account": target};
    }
}

- (NSDictionary *)prepareNewChatGPTLogin {
    // Save current live session safely BEFORE removing ~/.codex/auth.json,
    // so adding a second account never calls OpenAI's Sign Out / token_revoked endpoint.
    NSString *authPath = [self chatGPTAuthFilePath];
    NSString *liveRaw = [NSString stringWithContentsOfFile:authPath encoding:NSUTF8StringEncoding error:nil];
    if (liveRaw.length > 0 && [self parseChatGPTAuthJson:liveRaw]) {
        [self importCurrentChatGPTSession];
    }

    BOOL wasRunning = [self isChatGPTRunning];
    if (wasRunning && ![self quitChatGPTIfRunning]) {
        return @{@"success": @NO, @"error": [self locVi:@"Không thể thoát ChatGPT. Hãy đóng thủ công rồi thử lại." en:@"Could not quit ChatGPT. Please close it manually and retry."]};
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:authPath]) {
        NSError *rmErr = nil;
        if (![fm removeItemAtPath:authPath error:&rmErr]) {
            return @{@"success": @NO, @"error": rmErr.localizedDescription ?: [self locVi:@"Không thể tạm xóa ~/.codex/auth.json." en:@"Failed to remove ~/.codex/auth.json."]};
        }
    }

    NSDictionary *launchRes = [self relaunchChatGPT];
    if (![launchRes[@"success"] boolValue]) {
        return launchRes;
    }
    return @{@"success": @YES};
}

- (NSDictionary *)refreshChatGPTAccount:(NSString *)accountId {
    if (!accountId.length) {
        return @{@"success": @NO, @"error": [self locVi:@"Thiếu ID tài khoản ChatGPT." en:@"Missing ChatGPT account ID."]};
    }
    NSString *key = [self chatGPTVaultKeyForAccountId:accountId];
    NSString *rawJson = [self vaultLoadKey:key];

    // If this account is currently active in ~/.codex/auth.json, prefer the live file (and self-heal vault)
    NSString *liveRaw = [NSString stringWithContentsOfFile:[self chatGPTAuthFilePath] encoding:NSUTF8StringEncoding error:nil];
    NSDictionary *liveInfo = [self parseChatGPTAuthJson:liveRaw];
    NSString *accEmail = nil;
    @synchronized (self.storeLock) {
        NSDictionary *store = [self loadChatGPTAccountsStoreLocked];
        for (NSDictionary *acc in store[@"accounts"]) {
            if ([acc[@"id"] isEqualToString:accountId]) {
                accEmail = [acc[@"email"] lowercaseString];
                break;
            }
        }
    }
    if (liveInfo && accEmail.length && [[liveInfo[@"email"] lowercaseString] isEqualToString:accEmail]) {
        rawJson = liveRaw;
        [self vaultSaveKey:key value:liveRaw];
    }

    if (!rawJson.length) {
        return @{@"success": @NO, @"error": [self locVi:@"Phiên ChatGPT trong Keychain bị thiếu hoặc hỏng (do bản cũ). Hãy đăng nhập tài khoản này trong ChatGPT và bấm '+ Lấy phiên hiện tại'." en:@"ChatGPT session in Keychain is missing or corrupted (from an older version). Please sign in to this account in ChatGPT and click '+ Import current'."]};
    }

    NSDictionary *usageRes = [self fetchChatGPTUsageForAuthJson:rawJson];
    if (![usageRes[@"success"] boolValue]) {
        return usageRes;
    }

    NSDictionary *updatedAcc = nil;
    @synchronized (self.storeLock) {
        NSMutableDictionary *store = [self loadChatGPTAccountsStoreLocked];
        NSMutableArray *accounts = store[@"accounts"];
        for (NSUInteger i = 0; i < accounts.count; i++) {
            if ([accounts[i][@"id"] isEqualToString:accountId]) {
                NSMutableDictionary *mut = [accounts[i] mutableCopy];
                mut[@"quota"] = usageRes[@"quota"] ?: @[];
                mut[@"quota_updated_at"] = [self iso8601Now];
                if ([usageRes[@"plan_type"] isKindOfClass:[NSString class]] && [usageRes[@"plan_type"] length] > 0) {
                    mut[@"plan_type"] = usageRes[@"plan_type"];
                }
                if ([usageRes[@"limit_reached"] isKindOfClass:[NSNumber class]]) {
                    mut[@"limit_reached"] = usageRes[@"limit_reached"];
                }
                accounts[i] = mut;
                updatedAcc = mut;
                break;
            }
        }
        [self saveChatGPTAccountsStoreLocked:store];
    }
    return @{@"success": @YES, @"account": updatedAcc ?: @{}, @"quota": usageRes[@"quota"] ?: @[]};
}

- (NSDictionary *)refreshAllChatGPTAccounts {
    NSArray *ids = nil;
    @synchronized (self.storeLock) {
        NSDictionary *store = [self loadChatGPTAccountsStoreLocked];
        NSMutableArray *tmp = [NSMutableArray array];
        for (NSDictionary *acc in store[@"accounts"]) {
            if ([acc[@"id"] isKindOfClass:[NSString class]]) [tmp addObject:acc[@"id"]];
        }
        ids = tmp;
    }
    NSInteger okCount = 0;
    NSMutableArray *errors = [NSMutableArray array];
    for (NSString *aid in ids) {
        NSDictionary *res = [self refreshChatGPTAccount:aid];
        if ([res[@"success"] boolValue]) okCount++;
        else if (res[@"error"]) [errors addObject:res[@"error"]];
    }
    return @{
        @"success": @YES,
        @"refreshed_count": @(okCount),
        @"total_count": @(ids.count),
        @"errors": errors
    };
}

- (NSDictionary *)switchToChatGPTAccount:(NSString *)accountId {
    // Auto-preserve current live ChatGPT session before overwriting it
    NSString *authPath = [self chatGPTAuthFilePath];
    NSString *liveRaw = [NSString stringWithContentsOfFile:authPath encoding:NSUTF8StringEncoding error:nil];
    NSDictionary *liveInfo = [self parseChatGPTAuthJson:liveRaw];
    if (liveInfo && liveRaw.length) {
        NSString *liveFp = liveInfo[@"fingerprint"];
        NSString *matchedId = nil;
        @synchronized (self.storeLock) {
            NSDictionary *store = [self loadChatGPTAccountsStoreLocked];
            for (NSDictionary *acc in store[@"accounts"]) {
                if ([acc[@"token_fingerprint"] isEqualToString:liveFp] || [[acc[@"email"] lowercaseString] isEqualToString:[liveInfo[@"email"] lowercaseString]]) {
                    matchedId = acc[@"id"];
                    break;
                }
            }
        }
        if (matchedId.length > 0 && ![matchedId isEqualToString:accountId]) {
            [self vaultSaveKey:[self chatGPTVaultKeyForAccountId:matchedId] value:liveRaw];
        } else if (!matchedId.length) {
            [self importCurrentChatGPTSession];
        }
    }

    NSString *targetRaw = [self vaultLoadKey:[self chatGPTVaultKeyForAccountId:accountId]];
    if (!targetRaw.length) {
        return @{@"success": @NO, @"error": [self locVi:@"Không tìm thấy phiên ChatGPT trong Keychain (hoặc dữ liệu cũ bị cắt). Hãy đăng nhập lại tài khoản này trong ChatGPT rồi bấm '+ Lấy phiên hiện tại'." en:@"ChatGPT session not found in Keychain (or legacy data was truncated). Please sign in to this account in ChatGPT and click '+ Import current'."]};
    }

    BOOL wasRunning = [self isChatGPTRunning];
    if (wasRunning && ![self quitChatGPTIfRunning]) {
        return @{@"success": @NO, @"error": [self locVi:@"Không thể thoát ChatGPT. Hãy đóng thủ công rồi thử lại." en:@"Could not quit ChatGPT. Please close it manually and retry."]};
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:[authPath stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil];
    NSError *wErr = nil;
    if (![targetRaw writeToFile:authPath atomically:YES encoding:NSUTF8StringEncoding error:&wErr]) {
        return @{@"success": @NO, @"error": wErr.localizedDescription ?: [self locVi:@"Không thể ghi ~/.codex/auth.json." en:@"Failed to write ~/.codex/auth.json."]};
    }
    [fm setAttributes:@{NSFilePosixPermissions: @(0600)} ofItemAtPath:authPath error:nil];

    NSDictionary *updatedAcc = nil;
    @synchronized (self.storeLock) {
        NSMutableDictionary *store = [self loadChatGPTAccountsStoreLocked];
        NSMutableArray *accounts = store[@"accounts"];
        for (NSUInteger i = 0; i < accounts.count; i++) {
            if ([accounts[i][@"id"] isEqualToString:accountId]) {
                NSMutableDictionary *mut = [accounts[i] mutableCopy];
                mut[@"last_used_at"] = [self iso8601Now];
                accounts[i] = mut;
                updatedAcc = mut;
                break;
            }
        }
        store[@"current_account_id"] = accountId;
        [self saveChatGPTAccountsStoreLocked:store];
    }

    if (wasRunning) {
        [self relaunchChatGPT];
    }
    return @{@"success": @YES, @"account": updatedAcc ?: @{}};
}

- (NSDictionary *)deleteChatGPTAccount:(NSString *)accountId {
    @synchronized (self.storeLock) {
        NSMutableDictionary *store = [self loadChatGPTAccountsStoreLocked];
        NSMutableArray *accounts = store[@"accounts"];
        for (NSUInteger i = 0; i < accounts.count; i++) {
            if ([accounts[i][@"id"] isEqualToString:accountId]) {
                if ([accounts[i][@"protected"] boolValue]) {
                    return @{@"success": @NO, @"error": [self locVi:@"Tài khoản đang được bảo vệ. Hãy bỏ bảo vệ trước khi xóa." en:@"Account is protected. Unprotect it before deleting."]};
                }
                NSString *delEmail = [accounts[i][@"email"] isKindOfClass:[NSString class]] ? [accounts[i][@"email"] lowercaseString] : @"";
                if (delEmail.length > 0) {
                    NSMutableDictionary *delMap = [store[@"deleted_accounts"] isKindOfClass:[NSDictionary class]]
                        ? [store[@"deleted_accounts"] mutableCopy]
                        : [NSMutableDictionary dictionary];
                    delMap[delEmail] = [self iso8601Now];
                    store[@"deleted_accounts"] = delMap;
                }
                [accounts removeObjectAtIndex:i];
                id curId = store[@"current_account_id"];
                if ([curId isKindOfClass:[NSString class]] && [curId isEqualToString:accountId]) {
                    store[@"current_account_id"] = [NSNull null];
                }
                [self vaultDeleteKey:[self chatGPTVaultKeyForAccountId:accountId]];
                [self saveChatGPTAccountsStoreLocked:store];
                return @{@"success": @YES};
            }
        }
    }
    return @{@"success": @NO, @"error": [self locVi:@"Không tìm thấy tài khoản." en:@"Account not found."]};
}

- (NSDictionary *)updateChatGPTAccountMeta:(NSString *)accountId label:(NSString *)label isProtected:(BOOL)isProtected {
    @synchronized (self.storeLock) {
        NSMutableDictionary *store = [self loadChatGPTAccountsStoreLocked];
        NSMutableArray *accounts = store[@"accounts"];
        for (NSUInteger i = 0; i < accounts.count; i++) {
            if ([accounts[i][@"id"] isEqualToString:accountId]) {
                NSMutableDictionary *mut = [accounts[i] mutableCopy];
                NSString *cleanLabel = ([label isKindOfClass:[NSString class]])
                    ? [label stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
                    : @"";
                mut[@"label"] = cleanLabel.length > 0 ? cleanLabel : [NSNull null];
                mut[@"protected"] = @(isProtected);
                mut[@"updated_at"] = [self iso8601Now];
                accounts[i] = mut;
                [self saveChatGPTAccountsStoreLocked:store];
                return @{@"success": @YES, @"account": mut};
            }
        }
    }
    return @{@"success": @NO, @"error": [self locVi:@"Không tìm thấy tài khoản." en:@"Account not found."]};
}

- (NSDictionary *)mergeTwoWayChatGPTAccountsLocked:(NSMutableDictionary *)store
                                   incomingEntries:(NSArray *)incoming
                                   incomingDeleted:(NSDictionary *)inDeleted
                                     remoteMachine:(NSString *)remoteMachine {
    NSString *localMachine = [self localMachineDisplayName];
    NSString *peerLabel = remoteMachine.length > 0 ? remoteMachine : @"Peer Mac";

    NSMutableDictionary *mergedDeleted = [store[@"deleted_accounts"] isKindOfClass:[NSDictionary class]]
        ? [store[@"deleted_accounts"] mutableCopy]
        : [NSMutableDictionary dictionary];
    if ([inDeleted isKindOfClass:[NSDictionary class]]) {
        for (NSString *key in inDeleted.allKeys) {
            NSString *em = [key lowercaseString];
            NSString *ts = [inDeleted[key] isKindOfClass:[NSString class]] ? inDeleted[key] : @"";
            NSString *cur = [mergedDeleted[em] isKindOfClass:[NSString class]] ? mergedDeleted[em] : @"";
            if (ts.length > 0 && [ts compare:cur] == NSOrderedDescending) {
                mergedDeleted[em] = ts;
            }
        }
    }

    NSMutableDictionary<NSString *, NSMutableDictionary *> *accMap = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *rawMap = [NSMutableDictionary dictionary];
    NSArray *oldAccounts = [store[@"accounts"] isKindOfClass:[NSArray class]] ? store[@"accounts"] : @[];
    for (NSDictionary *acc in oldAccounts) {
        NSString *em = [acc[@"email"] isKindOfClass:[NSString class]] ? [acc[@"email"] lowercaseString] : @"";
        if (!em.length) continue;
        NSMutableDictionary *mut = [acc mutableCopy];
        if (![mut[@"source_machine"] isKindOfClass:[NSString class]] || ![mut[@"source_machine"] length]) {
            mut[@"source_machine"] = localMachine;
        }
        NSString *raw = [self vaultLoadKey:[self chatGPTVaultKeyForAccountId:mut[@"id"]]];
        if (raw.length > 0) {
            accMap[em] = mut;
            rawMap[em] = raw;
        }
    }

    NSInteger addedCount = 0;
    NSInteger updatedCount = 0;
    NSInteger removedCount = 0;

    if ([incoming isKindOfClass:[NSArray class]]) {
        for (NSDictionary *entry in incoming) {
            NSDictionary *inAcc = entry[@"account"];
            NSString *inRaw = entry[@"auth_json"];
            if (![inAcc isKindOfClass:[NSDictionary class]] || ![inRaw isKindOfClass:[NSString class]] || !inRaw.length) continue;
            NSString *email = inAcc[@"email"];
            if (![email isKindOfClass:[NSString class]] || !email.length) continue;
            NSString *emKey = [email lowercaseString];

            NSString *inTs = [self accountNewestTimestamp:inAcc];
            NSString *delTs = [mergedDeleted[emKey] isKindOfClass:[NSString class]] ? mergedDeleted[emKey] : @"";
            if (delTs.length > 0 && [delTs compare:inTs] == NSOrderedDescending) continue;

            NSMutableDictionary *inMut = [inAcc mutableCopy];
            if (![inMut[@"id"] isKindOfClass:[NSString class]] || ![inMut[@"id"] length]) {
                inMut[@"id"] = [[NSUUID UUID] UUIDString];
            }
            if (![inMut[@"source_machine"] isKindOfClass:[NSString class]] || ![inMut[@"source_machine"] length]) {
                inMut[@"source_machine"] = peerLabel;
            }

            NSMutableDictionary *existing = accMap[emKey];
            if (!existing) {
                accMap[emKey] = inMut;
                rawMap[emKey] = inRaw;
                addedCount++;
            } else {
                NSString *localTs = [self accountNewestTimestamp:existing];
                if ([inTs compare:localTs] == NSOrderedDescending) {
                    inMut[@"id"] = existing[@"id"];
                    if (![inMut[@"source_machine"] length] && [existing[@"source_machine"] length]) {
                        inMut[@"source_machine"] = existing[@"source_machine"];
                    }
                    accMap[emKey] = inMut;
                    rawMap[emKey] = inRaw;
                    updatedCount++;
                }
            }
        }
    }

    NSMutableSet *keepIds = [NSMutableSet set];
    NSMutableArray *finalAccounts = [NSMutableArray array];
    for (NSString *emKey in [[accMap allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        NSMutableDictionary *acc = accMap[emKey];
        NSString *accTs = [self accountNewestTimestamp:acc];
        NSString *delTs = [mergedDeleted[emKey] isKindOfClass:[NSString class]] ? mergedDeleted[emKey] : @"";
        if (delTs.length > 0 && [delTs compare:accTs] == NSOrderedDescending) {
            removedCount++;
            continue;
        }
        NSString *raw = rawMap[emKey];
        if (acc[@"id"] && raw.length) {
            [self vaultSaveKey:[self chatGPTVaultKeyForAccountId:acc[@"id"]] value:raw];
            [keepIds addObject:acc[@"id"]];
            [finalAccounts addObject:acc];
        }
    }
    for (NSDictionary *oldAcc in oldAccounts) {
        NSString *oid = oldAcc[@"id"];
        if (oid.length > 0 && ![keepIds containsObject:oid]) {
            [self vaultDeleteKey:[self chatGPTVaultKeyForAccountId:oid]];
        }
    }

    store[@"accounts"] = finalAccounts;
    store[@"deleted_accounts"] = mergedDeleted;
    NSString *curId = [store[@"current_account_id"] isKindOfClass:[NSString class]] ? store[@"current_account_id"] : nil;
    if (!curId || ![keepIds containsObject:curId]) {
        store[@"current_account_id"] = [NSNull null];
    }
    [self saveChatGPTAccountsStoreLocked:store];

    return @{@"added": @(addedCount), @"updated": @(updatedCount), @"removed": @(removedCount), @"total": @(finalAccounts.count)};
}

- (NSDictionary *)syncChatGPTFromLanPeer:(NSString *)host pin:(NSString *)pin {
    NSString *trimmedHost = [host stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *trimmedPin = [pin stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!trimmedHost.length) return @{@"success": @NO, @"error": [self locVi:@"Vui lòng nhập IP máy nguồn hoặc Cloudflare URL." en:@"Please enter the source machine IP or Cloudflare URL."]};
    if (!trimmedPin.length) return @{@"success": @NO, @"error": [self locVi:@"Vui lòng nhập mã PIN 6 chữ số." en:@"Please enter the 6-digit Sync PIN."]};
    NSURL *url = [self buildPeerUrlWithHost:trimmedHost path:@"/api/chatgpt/sync"];
    if (!url) return @{@"success": @NO, @"error": [self locVi:@"Định dạng IP hoặc URL không hợp lệ." en:@"Invalid IP or URL format."]};

    NSMutableArray *localExport = [NSMutableArray array];
    NSDictionary *localDeleted = @{};
    NSString *localMachine = [self localMachineDisplayName];
    @synchronized (self.storeLock) {
        NSDictionary *store = [self loadChatGPTAccountsStoreLocked];
        for (NSDictionary *acc in store[@"accounts"]) {
            NSString *raw = [self vaultLoadKey:[self chatGPTVaultKeyForAccountId:acc[@"id"]]];
            if (!raw.length) continue;
            NSMutableDictionary *accOut = [acc mutableCopy];
            if (![accOut[@"source_machine"] isKindOfClass:[NSString class]] || ![accOut[@"source_machine"] length]) {
                accOut[@"source_machine"] = localMachine;
            }
            [localExport addObject:@{@"account": accOut, @"auth_json": raw}];
        }
        localDeleted = [store[@"deleted_accounts"] isKindOfClass:[NSDictionary class]] ? store[@"deleted_accounts"] : @{};
    }

    NSDictionary *reqPayload = @{@"machine_name": localMachine, @"accounts": localExport, @"deleted_accounts": localDeleted};
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    [req setValue:trimmedPin forHTTPHeaderField:@"X-Sync-Pin"];
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:reqPayload options:0 error:nil];
    req.timeoutInterval = 20.0;

    NSString *httpErr = nil;
    NSDictionary *resp = [self syncHttpRequest:req error:&httpErr];
    if (!resp) return @{@"success": @NO, @"error": httpErr ?: [self locVi:@"Không kết nối được tới máy kia." en:@"Could not connect to peer."]};
    NSInteger status = [resp[@"status"] integerValue];
    NSDictionary *json = [resp[@"json"] isKindOfClass:[NSDictionary class]] ? resp[@"json"] : nil;
    if (status == 401) return @{@"success": @NO, @"error": [self locVi:@"Mã PIN đồng bộ không đúng." en:@"Invalid Sync PIN."]};
    if (status < 200 || status >= 300 || ![json[@"success"] boolValue]) {
        return @{@"success": @NO, @"error": json[@"error"] ?: [NSString stringWithFormat:[self locVi:@"Đồng bộ ChatGPT thất bại (HTTP %ld)." en:@"ChatGPT sync failed (HTTP %ld)."], (long)status]};
    }

    NSArray *incoming = [json[@"accounts"] isKindOfClass:[NSArray class]] ? json[@"accounts"] : @[];
    NSDictionary *remoteDeleted = [json[@"deleted_accounts"] isKindOfClass:[NSDictionary class]] ? json[@"deleted_accounts"] : @{};
    NSString *remoteMachine = [json[@"machine_name"] isKindOfClass:[NSString class]] ? json[@"machine_name"] : trimmedHost;
    NSInteger pushedCount = [json[@"pushed_to_peer"] integerValue];
    NSInteger pulledCount = 0;
    NSInteger syncedCount = 0;
    @synchronized (self.storeLock) {
        NSMutableDictionary *store = [self loadChatGPTAccountsStoreLocked];
        NSDictionary *stats = [self mergeTwoWayChatGPTAccountsLocked:store incomingEntries:incoming incomingDeleted:remoteDeleted remoteMachine:remoteMachine];
        pulledCount = [stats[@"added"] integerValue];
        syncedCount = [stats[@"total"] integerValue];
    }

    NSMutableDictionary *settings = [self loadSettingsDict];
    settings[@"lan_peer_host"] = trimmedHost;
    NSData *sData = [NSJSONSerialization dataWithJSONObject:settings options:NSJSONWritingPrettyPrinted error:nil];
    if (sData) [sData writeToFile:[self settingsFilePath] atomically:YES];
    [self vaultSaveKey:@"lan_peer_pin" value:trimmedPin];

    return @{@"success": @YES, @"synced_count": @(syncedCount), @"pushed_count": @(pushedCount), @"pulled_count": @(pulledCount)};
}

// ChatGPT Custom Skills (~/.codex/skills, skipping .system built-ins)

- (NSMutableDictionary *)loadChatGPTSkillsMetaLocked {
    NSData *data = [NSData dataWithContentsOfFile:[self chatGPTSkillsMetaFilePath]];
    if (data) {
        NSDictionary *obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if ([obj isKindOfClass:[NSDictionary class]]) return [obj mutableCopy];
    }
    return [NSMutableDictionary dictionary];
}

- (void)saveChatGPTSkillsMetaLocked:(NSDictionary *)meta {
    NSData *data = [NSJSONSerialization dataWithJSONObject:meta options:NSJSONWritingPrettyPrinted error:nil];
    if (data) [data writeToFile:[self chatGPTSkillsMetaFilePath] atomically:YES];
}

- (NSDictionary *)scanLocalChatGPTSkillsDict {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [self chatGPTSkillsRootPath];
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    BOOL isDir = NO;
    if (![fm fileExistsAtPath:root isDirectory:&isDir] || !isDir) return result;
    NSArray<NSString *> *entries = [fm contentsOfDirectoryAtPath:root error:nil];
    if (!entries.count) return result;

    @synchronized (self.storeLock) {
        NSMutableDictionary *meta = [self loadChatGPTSkillsMetaLocked];
        BOOL metaChanged = NO;
        for (NSString *skillName in [entries sortedArrayUsingSelector:@selector(compare:)]) {
            if (![self isValidSkillName:skillName]) continue; // skips .system, .DS_Store
            NSString *skillDir = [root stringByAppendingPathComponent:skillName];
            BOOL entryIsDir = NO;
            if (![fm fileExistsAtPath:skillDir isDirectory:&entryIsDir] || !entryIsDir) continue;
            NSMutableDictionary<NSString *, NSString *> *files = [NSMutableDictionary dictionary];
            NSDirectoryEnumerator *enumerator = [fm enumeratorAtPath:skillDir];
            NSString *relPath = nil;
            while ((relPath = [enumerator nextObject])) {
                if ([[relPath lastPathComponent] isEqualToString:@".DS_Store"] || [relPath hasPrefix:@"."]) continue;
                if (![self isValidRelativeSkillFilePath:relPath]) continue;
                NSString *fullPath = [skillDir stringByAppendingPathComponent:relPath];
                NSDictionary *attrs = [fm attributesOfItemAtPath:fullPath error:nil];
                if (![attrs[NSFileType] isEqualToString:NSFileTypeRegular]) continue;
                if ([attrs[NSFileSize] unsignedLongLongValue] > 2 * 1024 * 1024) continue;
                NSData *fData = [NSData dataWithContentsOfFile:fullPath];
                NSString *text = fData ? [[NSString alloc] initWithData:fData encoding:NSUTF8StringEncoding] : nil;
                if (text) files[relPath] = text;
            }
            if (!files.count) continue;
            NSString *hash = [self computeSkillContentHash:files];
            NSDictionary *prev = [meta[skillName] isKindOfClass:[NSDictionary class]] ? meta[skillName] : nil;
            NSInteger version = prev ? MAX(1, [prev[@"version"] integerValue]) : 1;
            NSString *updatedAt = prev[@"updated_at"] ?: [self iso8601Now];
            NSString *lastSyncedHash = [prev[@"last_synced_hash"] isKindOfClass:[NSString class]] ? prev[@"last_synced_hash"] : @"";
            NSInteger lastSyncedVer = [prev[@"last_synced_version"] integerValue];
            if (!prev) {
                metaChanged = YES;
            } else if (![prev[@"content_hash"] isEqualToString:hash]) {
                version += 1;
                updatedAt = [self iso8601Now];
                metaChanged = YES;
            }
            meta[skillName] = @{@"version": @(version), @"content_hash": hash, @"updated_at": updatedAt, @"last_synced_hash": lastSyncedHash, @"last_synced_version": @(lastSyncedVer)};
            NSString *fmVersion = [self extractFrontmatterVersionFromMarkdown:files[@"SKILL.md"]];
            NSString *displayVersion = fmVersion.length > 0 ? fmVersion : [NSString stringWithFormat:@"%ld", (long)version];
            result[skillName] = @{@"name": skillName, @"version": @(version), @"display_version": displayVersion, @"content_hash": hash, @"updated_at": updatedAt, @"last_synced_hash": lastSyncedHash, @"last_synced_version": @(lastSyncedVer), @"files": files};
        }
        if (metaChanged) [self saveChatGPTSkillsMetaLocked:meta];
    }
    return result;
}

- (BOOL)writeLocalChatGPTSkill:(NSString *)skillName files:(NSDictionary *)files version:(NSInteger)version contentHash:(NSString *)hash markSynced:(BOOL)markSynced {
    if (![self isValidSkillName:skillName] || !files.count) return NO;
    for (NSString *relPath in files.allKeys) {
        if (![self isValidRelativeSkillFilePath:relPath] || ![files[relPath] isKindOfClass:[NSString class]]) return NO;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [self chatGPTSkillsRootPath];
    [fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *skillDir = [root stringByAppendingPathComponent:skillName];
    [fm removeItemAtPath:skillDir error:nil];
    if (![fm createDirectoryAtPath:skillDir withIntermediateDirectories:YES attributes:nil error:nil]) return NO;
    for (NSString *relPath in files.allKeys) {
        NSString *fullPath = [skillDir stringByAppendingPathComponent:relPath];
        [fm createDirectoryAtPath:[fullPath stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil];
        if (![files[relPath] writeToFile:fullPath atomically:YES encoding:NSUTF8StringEncoding error:nil]) return NO;
    }
    NSString *finalHash = hash.length ? hash : [self computeSkillContentHash:files];
    NSInteger finalVer = MAX(1, version);
    @synchronized (self.storeLock) {
        NSMutableDictionary *meta = [self loadChatGPTSkillsMetaLocked];
        NSDictionary *prev = [meta[skillName] isKindOfClass:[NSDictionary class]] ? meta[skillName] : nil;
        meta[skillName] = @{
            @"version": @(finalVer),
            @"content_hash": finalHash,
            @"updated_at": [self iso8601Now],
            @"last_synced_hash": markSynced ? finalHash : (prev[@"last_synced_hash"] ?: @""),
            @"last_synced_version": @(markSynced ? finalVer : [prev[@"last_synced_version"] integerValue])
        };
        [self saveChatGPTSkillsMetaLocked:meta];
    }
    return YES;
}

- (void)markLocalChatGPTSkillSynced:(NSString *)skillName version:(NSInteger)version contentHash:(NSString *)hash {
    if (![self isValidSkillName:skillName] || !hash.length) return;
    @synchronized (self.storeLock) {
        NSMutableDictionary *meta = [self loadChatGPTSkillsMetaLocked];
        NSDictionary *prev = [meta[skillName] isKindOfClass:[NSDictionary class]] ? meta[skillName] : nil;
        NSInteger finalVer = MAX(1, version);
        meta[skillName] = @{@"version": @(finalVer), @"content_hash": hash, @"updated_at": prev[@"updated_at"] ?: [self iso8601Now], @"last_synced_hash": hash, @"last_synced_version": @(finalVer)};
        [self saveChatGPTSkillsMetaLocked:meta];
    }
}

- (NSDictionary *)listLocalChatGPTSkills {
    return @{@"success": @YES, @"skills": [self scanLocalChatGPTSkillsDict]};
}

- (NSDictionary *)openChatGPTSkillsFolder:(NSString *)skillName {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [self chatGPTSkillsRootPath];
    [fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *target = root;
    if ([self isValidSkillName:skillName]) {
        NSString *candidate = [root stringByAppendingPathComponent:skillName];
        if ([fm fileExistsAtPath:candidate]) target = candidate;
    }
    [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:target]];
    return @{@"success": @YES};
}

- (NSDictionary *)compareChatGPTSkillsWithPeer:(NSString *)host pin:(NSString *)pin {
    NSString *trimmedHost = [host stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *trimmedPin = [pin stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!trimmedHost.length) return @{@"success": @NO, @"error": [self locVi:@"Vui lòng nhập IP máy nguồn hoặc Cloudflare URL." en:@"Please enter the source machine IP or Cloudflare URL."]};
    if (!trimmedPin.length) return @{@"success": @NO, @"error": [self locVi:@"Vui lòng nhập mã PIN 6 chữ số." en:@"Please enter the 6-digit Sync PIN."]};
    NSURL *url = [self buildPeerUrlWithHost:trimmedHost path:@"/api/chatgpt/skills"];
    if (!url) return @{@"success": @NO, @"error": [self locVi:@"Định dạng IP hoặc URL không hợp lệ." en:@"Invalid IP or URL format."]};

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"GET";
    [req setValue:trimmedPin forHTTPHeaderField:@"X-Sync-Pin"];
    req.timeoutInterval = 20.0;

    NSString *httpErr = nil;
    NSDictionary *resp = [self syncHttpRequest:req error:&httpErr];
    if (!resp) return @{@"success": @NO, @"error": httpErr ?: [self locVi:@"Không kết nối được tới máy kia." en:@"Could not connect to peer."]};
    NSInteger status = [resp[@"status"] integerValue];
    NSDictionary *json = [resp[@"json"] isKindOfClass:[NSDictionary class]] ? resp[@"json"] : nil;
    if (status == 401) return @{@"success": @NO, @"error": [self locVi:@"Mã PIN đồng bộ không đúng." en:@"Invalid Sync PIN."]};
    if (status == 404) return @{@"success": @NO, @"error": [self locVi:@"Máy kia chưa cập nhật bản hỗ trợ ChatGPT Skill Sync." en:@"The peer machine is running an older version without ChatGPT Skill Sync."]};
    if (status < 200 || status >= 300 || ![json[@"success"] boolValue]) {
        return @{@"success": @NO, @"error": json[@"error"] ?: [NSString stringWithFormat:[self locVi:@"So sánh skill ChatGPT thất bại (HTTP %ld)." en:@"ChatGPT skill compare failed (HTTP %ld)."], (long)status]};
    }

    NSDictionary *remoteSkills = [json[@"skills"] isKindOfClass:[NSDictionary class]] ? json[@"skills"] : @{};
    NSString *remoteMachine = [json[@"machine_name"] isKindOfClass:[NSString class]] ? json[@"machine_name"] : trimmedHost;
    NSDictionary *localSkills = [self scanLocalChatGPTSkillsDict];

    NSMutableSet<NSString *> *allNames = [NSMutableSet setWithArray:localSkills.allKeys];
    [allNames addObjectsFromArray:remoteSkills.allKeys];
    NSMutableArray *autoPull = [NSMutableArray array];
    NSMutableArray *autoPush = [NSMutableArray array];
    NSMutableArray *same = [NSMutableArray array];
    NSMutableArray *conflicts = [NSMutableArray array];

    for (NSString *name in [[allNames allObjects] sortedArrayUsingSelector:@selector(compare:)]) {
        NSDictionary *l = localSkills[name];
        NSDictionary *r = remoteSkills[name];
        if (!l && r) {
            [autoPull addObject:@{@"name": name, @"remote_version": r[@"version"] ?: @1, @"content_hash": r[@"content_hash"] ?: @"", @"files": r[@"files"] ?: @{}}];
        } else if (l && !r) {
            [autoPush addObject:@{@"name": name, @"local_version": l[@"version"] ?: @1, @"content_hash": l[@"content_hash"] ?: @"", @"files": l[@"files"] ?: @{}}];
        } else if (l && r) {
            NSString *lHash = l[@"content_hash"] ?: @"";
            NSString *rHash = r[@"content_hash"] ?: @"";
            if ([lHash isEqualToString:rHash]) {
                [same addObject:@{@"name": name, @"version": @(MAX([l[@"version"] integerValue], [r[@"version"] integerValue])), @"content_hash": lHash}];
            } else {
                NSString *last = l[@"last_synced_hash"] ?: @"";
                if (last.length && [lHash isEqualToString:last] && ![rHash isEqualToString:last]) {
                    [autoPull addObject:@{@"name": name, @"remote_version": r[@"version"] ?: @1, @"content_hash": rHash, @"files": r[@"files"] ?: @{}}];
                } else if (last.length && [rHash isEqualToString:last] && ![lHash isEqualToString:last]) {
                    [autoPush addObject:@{@"name": name, @"local_version": l[@"version"] ?: @1, @"content_hash": lHash, @"files": l[@"files"] ?: @{}}];
                } else {
                    [conflicts addObject:@{@"name": name, @"local": l, @"remote": r}];
                }
            }
        }
    }
    return @{@"success": @YES, @"remote_machine": remoteMachine, @"local_machine": [self localMachineDisplayName], @"auto_pull": autoPull, @"auto_push": autoPush, @"same": same, @"conflicts": conflicts};
}

- (NSDictionary *)applyChatGPTSkillsSyncWithPeer:(NSString *)host pin:(NSString *)pin resolutions:(NSDictionary *)resolutions {
    NSDictionary *cmp = [self compareChatGPTSkillsWithPeer:host pin:pin];
    if (![cmp[@"success"] boolValue]) return cmp;
    NSString *trimmedHost = [host stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *trimmedPin = [pin stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

    NSMutableArray *toWriteLocal = [NSMutableArray array];
    NSMutableArray *toMarkLocalSame = [NSMutableArray array];
    NSMutableArray *toPushRemote = [NSMutableArray array];
    NSMutableArray *toMarkRemoteSame = [NSMutableArray array];
    NSInteger pulled = 0, pushed = 0, sameCount = 0, resolved = 0, skipped = 0;

    for (NSDictionary *item in cmp[@"auto_pull"]) {
        NSInteger ver = MAX(1, [item[@"remote_version"] integerValue]);
        [toWriteLocal addObject:@{@"name": item[@"name"], @"version": @(ver), @"content_hash": item[@"content_hash"] ?: @"", @"files": item[@"files"] ?: @{}}];
        [toMarkRemoteSame addObject:@{@"name": item[@"name"], @"version": @(ver), @"content_hash": item[@"content_hash"] ?: @""}];
        pulled++;
    }
    for (NSDictionary *item in cmp[@"auto_push"]) {
        NSInteger ver = MAX(1, [item[@"local_version"] integerValue]);
        [toPushRemote addObject:@{@"name": item[@"name"], @"version": @(ver), @"content_hash": item[@"content_hash"] ?: @"", @"files": item[@"files"] ?: @{}}];
        [toMarkLocalSame addObject:@{@"name": item[@"name"], @"version": @(ver), @"content_hash": item[@"content_hash"] ?: @""}];
        pushed++;
    }
    for (NSDictionary *item in cmp[@"same"]) {
        NSInteger ver = MAX(1, [item[@"version"] integerValue]);
        [toMarkLocalSame addObject:@{@"name": item[@"name"], @"version": @(ver), @"content_hash": item[@"content_hash"] ?: @""}];
        [toMarkRemoteSame addObject:@{@"name": item[@"name"], @"version": @(ver), @"content_hash": item[@"content_hash"] ?: @""}];
        sameCount++;
    }
    for (NSDictionary *c in cmp[@"conflicts"]) {
        NSString *name = c[@"name"];
        NSDictionary *l = c[@"local"];
        NSDictionary *r = c[@"remote"];
        NSString *choice = [resolutions[name] isKindOfClass:[NSString class]] ? resolutions[name] : @"skip";
        NSInteger mergedVer = MAX([l[@"version"] integerValue], [r[@"version"] integerValue]) + 1;
        if ([choice isEqualToString:@"use_local"]) {
            [toPushRemote addObject:@{@"name": name, @"version": @(mergedVer), @"content_hash": l[@"content_hash"] ?: @"", @"files": l[@"files"] ?: @{}}];
            [toMarkLocalSame addObject:@{@"name": name, @"version": @(mergedVer), @"content_hash": l[@"content_hash"] ?: @""}];
            resolved++;
        } else if ([choice isEqualToString:@"use_remote"]) {
            [toWriteLocal addObject:@{@"name": name, @"version": @(mergedVer), @"content_hash": r[@"content_hash"] ?: @"", @"files": r[@"files"] ?: @{}}];
            [toMarkRemoteSame addObject:@{@"name": name, @"version": @(mergedVer), @"content_hash": r[@"content_hash"] ?: @""}];
            resolved++;
        } else {
            skipped++;
        }
    }

    if (toPushRemote.count > 0 || toMarkRemoteSame.count > 0) {
        NSURL *url = [self buildPeerUrlWithHost:trimmedHost path:@"/api/chatgpt/skills/apply"];
        if (!url) return @{@"success": @NO, @"error": [self locVi:@"Địa chỉ máy chủ không hợp lệ." en:@"Invalid host."]};
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
        req.HTTPMethod = @"POST";
        [req setValue:trimmedPin forHTTPHeaderField:@"X-Sync-Pin"];
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        req.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"skills": toPushRemote, @"mark_same": toMarkRemoteSame} options:0 error:nil];
        req.timeoutInterval = 30.0;
        NSString *httpErr = nil;
        NSDictionary *resp = [self syncHttpRequest:req error:&httpErr];
        if (!resp) return @{@"success": @NO, @"error": httpErr ?: [self locVi:@"Không thể gửi skills ChatGPT sang máy kia." en:@"Failed to push ChatGPT skills to peer."]};
        NSInteger status = [resp[@"status"] integerValue];
        NSDictionary *json = [resp[@"json"] isKindOfClass:[NSDictionary class]] ? resp[@"json"] : nil;
        if (status < 200 || status >= 300 || ![json[@"success"] boolValue]) {
            return @{@"success": @NO, @"error": json[@"error"] ?: [NSString stringWithFormat:[self locVi:@"Áp dụng skill ChatGPT từ xa thất bại (HTTP %ld)." en:@"Remote ChatGPT skill apply failed (HTTP %ld)."], (long)status]};
        }
    }

    for (NSDictionary *sk in toWriteLocal) {
        [self writeLocalChatGPTSkill:sk[@"name"] files:sk[@"files"] version:[sk[@"version"] integerValue] contentHash:sk[@"content_hash"] markSynced:YES];
    }
    for (NSDictionary *sk in toMarkLocalSame) {
        [self markLocalChatGPTSkillSynced:sk[@"name"] version:[sk[@"version"] integerValue] contentHash:sk[@"content_hash"]];
    }

    return @{@"success": @YES, @"pulled": @(pulled), @"pushed": @(pushed), @"resolved": @(resolved), @"same": @(sameCount), @"skipped": @(skipped)};
}

@end
