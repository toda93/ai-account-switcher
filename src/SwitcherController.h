//
//  SwitcherController.h
//  AntigravitySwitcher
//

#import <Foundation/Foundation.h>

typedef void (^SwitcherEventBlock)(NSString *eventName, NSDictionary *data);

@interface SwitcherController : NSObject

@property (nonatomic, copy) SwitcherEventBlock eventHandler;

+ (instancetype)sharedController;

// Accounts & Live Session
- (NSDictionary *)listAccounts;
- (NSDictionary *)importCurrentSession;
- (BOOL)autoImportIfNewSession;
- (NSDictionary *)refreshAccount:(NSString *)accountId;
- (NSDictionary *)refreshAllAccounts;
- (NSDictionary *)switchToAccount:(NSString *)accountId;
- (NSDictionary *)deleteAccount:(NSString *)accountId;
- (NSDictionary *)updateAccountMeta:(NSString *)accountId label:(NSString *)label isProtected:(BOOL)isProtected priority:(NSInteger)priority tierOverride:(NSString *)tierOverride;
- (NSDictionary *)relaunchAntigravity;
- (NSDictionary *)smartSwitch;

// Settings & System
- (NSDictionary *)getSettings;
- (NSDictionary *)saveSettings:(NSDictionary *)settings;
- (NSDictionary *)openExternalUrl:(NSString *)urlString;
- (NSDictionary *)openAppSupportFolder;

// LAN Sync
- (NSDictionary *)getLanSyncStatus;
- (NSDictionary *)setLanSyncEnabled:(BOOL)enabled port:(NSInteger)port regeneratePin:(BOOL)regeneratePin;
- (NSDictionary *)setCloudflareTunnelEnabled:(BOOL)enabled;
- (NSDictionary *)loginCloudflare;
- (void)restoreSavedSyncServices;
- (void)stopCloudflareTunnel;
- (NSDictionary *)syncFromLanPeer:(NSString *)host pin:(NSString *)pin;
- (NSDictionary *)updateAppFromLanPeer:(NSString *)host pin:(NSString *)pin;
- (NSDictionary *)checkGitHubUpdate;
- (NSDictionary *)updateAppFromGitHub:(NSString *)repoSlug;

// 2-Way Custom Skill Sync
- (NSDictionary *)listLocalSkills;
- (NSDictionary *)openSkillsFolder:(NSString *)skillName;
- (NSDictionary *)compareSkillsWithPeer:(NSString *)host pin:(NSString *)pin;
- (NSDictionary *)applySkillsSyncWithPeer:(NSString *)host pin:(NSString *)pin resolutions:(NSDictionary *)resolutions;

// ChatGPT (Codex Desktop) Accounts & Skills
- (NSDictionary *)listChatGPTAccounts;
- (NSDictionary *)importCurrentChatGPTSession;
- (NSDictionary *)prepareNewChatGPTLogin;
- (NSDictionary *)refreshChatGPTAccount:(NSString *)accountId;
- (NSDictionary *)refreshAllChatGPTAccounts;
- (NSDictionary *)switchToChatGPTAccount:(NSString *)accountId;
- (NSDictionary *)deleteChatGPTAccount:(NSString *)accountId;
- (NSDictionary *)updateChatGPTAccountMeta:(NSString *)accountId label:(NSString *)label isProtected:(BOOL)isProtected;
- (NSDictionary *)relaunchChatGPT;
- (NSDictionary *)syncChatGPTFromLanPeer:(NSString *)host pin:(NSString *)pin;
- (NSDictionary *)listLocalChatGPTSkills;
- (NSDictionary *)openChatGPTSkillsFolder:(NSString *)skillName;
- (NSDictionary *)compareChatGPTSkillsWithPeer:(NSString *)host pin:(NSString *)pin;
- (NSDictionary *)applyChatGPTSkillsSyncWithPeer:(NSString *)host pin:(NSString *)pin resolutions:(NSDictionary *)resolutions;

@end
