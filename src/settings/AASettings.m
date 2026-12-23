#import "AASettings.h"
#import "AALocalization.h"

NSString *const AASettingsTargetPresetKey = @"aa_xp_target_preset";
NSString *const AASettingsCustomTargetDomainKey = @"aa_xp_custom_domain";
NSString *const AASettingsLiveKitPresetKey = @"aa_xp_livekit_preset";

NSString *const AASettingsOriginalDomain = @"aminoapps.com";
NSString *const AASettingsVersion = @"1.0.0";

// Keys from legacy builds: domain as a single value, LiveKit as a free-form URL.
static NSString *const AASettingsLegacyTargetDomainKey = @"aa_xp_target_domain";
static NSString *const AASettingsLegacyLiveKitURLKey = @"aa_xp_livekit_url";

@interface AASettings ()

@property(nonatomic, assign) AASettingsTargetPreset presetValue;
@property(nonatomic, copy) NSString *customDomainValue;
@property(nonatomic, assign) AASettingsLiveKitPreset liveKitPresetValue;

- (AASettingsTargetPreset)effectivePreset;

@end

@implementation AASettings
+ (AASettings *)shared {
  static AASettings *shared = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    shared = [[AASettings alloc] init];
  });
  return shared;
}

- (instancetype)init {
  if (self = [super init]) {
    [[NSNotificationCenter defaultCenter]
        addObserver:self
           selector:@selector(userDefaultsDidChange:)
               name:NSUserDefaultsDidChangeNotification
             object:nil];
    [self migrateLegacyValues];
    [self reload];
  }
  return self;
}

- (void)dealloc {
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - presets

+ (NSString *)titleForPreset:(AASettingsTargetPreset)preset {
  switch (preset) {
  case AASettingsTargetPresetStable:
    return AALocalizedString(@"preset.stable");
  case AASettingsTargetPresetBeta:
    return AALocalizedString(@"preset.beta");
  case AASettingsTargetPresetMirror:
    return AALocalizedString(@"preset.mirror");
  default:
    return AALocalizedString(@"preset.custom");
  }
}

+ (NSString *)serviceHostForPreset:(AASettingsTargetPreset)preset {
  switch (preset) {
  case AASettingsTargetPresetStable:
    return @"service.altamino.top";
  case AASettingsTargetPresetBeta:
    return @"dev-service.altamino.top";
  case AASettingsTargetPresetMirror:
    return @"service.mirror.altamino.top";
  default:
    return nil;
  }
}

+ (NSString *)baseDomainForPreset:(AASettingsTargetPreset)preset {
  switch (preset) {
  case AASettingsTargetPresetStable:
    return @"altamino.top";
  case AASettingsTargetPresetBeta:
    return @"altamino.top";
  case AASettingsTargetPresetMirror:
    return @"mirror.altamino.top";
  default:
    return nil;
  }
}

+ (NSString *)hostForLiveKitPreset:(AASettingsLiveKitPreset)preset {
  switch (preset) {
  case AASettingsLiveKitPresetAltamino:
    return @"rtc.altamino.top";
  default:
    return @"rtc.kioraa.xyz";
  }
}

+ (NSString *)urlForLiveKitPreset:(AASettingsLiveKitPreset)preset {
  return [@"wss://" stringByAppendingString:[AASettings hostForLiveKitPreset:preset]];
}

#pragma mark - reading and writing settings

- (void)migrateLegacyValues {
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

  NSString *legacyLiveKitURL = [defaults stringForKey:AASettingsLegacyLiveKitURLKey];
  if (legacyLiveKitURL) {
    if ([legacyLiveKitURL containsString:@"altamino"]) {
      [defaults setInteger:AASettingsLiveKitPresetAltamino
                    forKey:AASettingsLiveKitPresetKey];
    }
    [defaults removeObjectForKey:AASettingsLegacyLiveKitURLKey];
  }

  NSString *legacy = [defaults stringForKey:AASettingsLegacyTargetDomainKey];
  if (!legacy) {
    return;
  }

  if ([legacy isEqualToString:@"altamino.top"]) {
    [defaults removeObjectForKey:AASettingsLegacyTargetDomainKey];
    return;
  }

  NSString *normalized = [self normalizedDomain:legacy fallback:nil];
  if (normalized) {
    [defaults setObject:normalized forKey:AASettingsCustomTargetDomainKey];
    [defaults setInteger:AASettingsTargetPresetCustom
                  forKey:AASettingsTargetPresetKey];
  }
  [defaults removeObjectForKey:AASettingsLegacyTargetDomainKey];
}

- (void)reload {
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

  NSInteger preset = [defaults integerForKey:AASettingsTargetPresetKey];
  if (preset < AASettingsTargetPresetStable ||
      preset > AASettingsTargetPresetCustom) {
    preset = AASettingsTargetPresetStable;
  }

  NSString *custom = [self
      normalizedDomain:[defaults stringForKey:AASettingsCustomTargetDomainKey]
              fallback:nil];
  NSInteger liveKitPreset = [defaults integerForKey:AASettingsLiveKitPresetKey];
  if (liveKitPreset < AASettingsLiveKitPresetKioraa ||
      liveKitPreset > AASettingsLiveKitPresetAltamino) {
    liveKitPreset = AASettingsLiveKitPresetKioraa;
  }

  @synchronized(self) {
    self.presetValue = (AASettingsTargetPreset)preset;
    self.customDomainValue = custom;
    self.liveKitPresetValue = (AASettingsLiveKitPreset)liveKitPreset;
  }
}

- (void)userDefaultsDidChange:(NSNotification *)notification {
  [self reload];
}

+ (NSString *)originalDomain {
  return AASettingsOriginalDomain;
}

- (AASettingsTargetPreset)targetPreset {
  @synchronized(self) {
    return self.presetValue;
  }
}

- (void)setTargetPreset:(AASettingsTargetPreset)preset {
  [[NSUserDefaults standardUserDefaults] setInteger:preset
                                             forKey:AASettingsTargetPresetKey];
  [self reload];
}

- (NSString *)customTargetDomain {
  @synchronized(self) {
    return self.customDomainValue ?: @"";
  }
}

- (void)setCustomTargetDomain:(NSString *)domain {
  NSString *normalized = [self normalizedDomain:domain fallback:nil];
  if (!normalized) {
    return;
  }

  [[NSUserDefaults standardUserDefaults]
      setObject:normalized
         forKey:AASettingsCustomTargetDomainKey];
  [self reload];
}

- (AASettingsTargetPreset)effectivePreset {
  AASettingsTargetPreset preset = self.targetPreset;
  if (preset == AASettingsTargetPresetCustom &&
      self.customTargetDomain.length == 0) {
    return AASettingsTargetPresetStable;
  }
  return preset;
}

- (NSString *)effectiveTargetDomain {
  AASettingsTargetPreset preset = self.effectivePreset;
  if (preset == AASettingsTargetPresetCustom) {
    return self.customTargetDomain;
  }
  return [AASettings serviceHostForPreset:preset] ?:
         [AASettings baseDomainForPreset:preset] ?: @"";
}

- (NSString *)effectiveBaseDomain {
  AASettingsTargetPreset preset = self.effectivePreset;
  if (preset == AASettingsTargetPresetCustom) {
    return self.customTargetDomain;
  }
  return [AASettings baseDomainForPreset:preset] ?: @"";
}

- (AASettingsLiveKitPreset)liveKitPreset {
  @synchronized(self) {
    return self.liveKitPresetValue;
  }
}

- (void)setLiveKitPreset:(AASettingsLiveKitPreset)preset {
  if (preset != AASettingsLiveKitPresetKioraa &&
      preset != AASettingsLiveKitPresetAltamino) {
    preset = AASettingsLiveKitPresetKioraa;
  }
  [[NSUserDefaults standardUserDefaults] setInteger:preset
                                             forKey:AASettingsLiveKitPresetKey];
  [self reload];
}

- (NSString *)liveKitURL {
  return [AASettings urlForLiveKitPreset:self.liveKitPreset];
}

- (void)resetToDefaults {
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults removeObjectForKey:AASettingsTargetPresetKey];
  [defaults removeObjectForKey:AASettingsCustomTargetDomainKey];
  [defaults removeObjectForKey:AASettingsLegacyTargetDomainKey];
  [defaults removeObjectForKey:AASettingsLiveKitPresetKey];
  [defaults removeObjectForKey:AASettingsLegacyLiveKitURLKey];
  [self reload];
}

#pragma mark - helpers

- (NSString *)normalizedDomain:(NSString *)domain
                      fallback:(NSString *)fallback {
  if (!domain) {
    return fallback;
  }

  NSString *result = [domain
      stringByTrimmingCharactersInSet:[NSCharacterSet
                                          whitespaceAndNewlineCharacterSet]];

  NSRange schemeRange = [result rangeOfString:@"://"];
  if (schemeRange.location != NSNotFound) {
    result = [result substringFromIndex:NSMaxRange(schemeRange)];
  }

  NSRange pathRange = [result rangeOfString:@"/"];
  if (pathRange.location != NSNotFound) {
    result = [result substringToIndex:pathRange.location];
  }

  result = [result lowercaseString];

  if (result.length == 0) {
    return fallback;
  }

  return result;
}

#pragma mark - redirection

// The original help pages don't exist on AltAmino; open its help desk instead.
- (nullable NSString *)supportURLStringFor:(NSString *)string {
  NSString *original = [AASettings originalDomain];
  if ([string rangeOfString:original options:NSCaseInsensitiveSearch].location == NSNotFound) {
    return nil; // nearly every address the app makes
  }
  NSURLComponents *url = [NSURLComponents componentsWithString:string];
  NSString *host = url.host.lowercaseString;
  BOOL support = [host isEqualToString:[@"support." stringByAppendingString:original]];
  BOOL help = ([host isEqualToString:original] || [host isEqualToString:[@"www." stringByAppendingString:original]]) &&
      ([url.path isEqualToString:@"/help.html"] || [url.path isEqualToString:@"/feedback.html"]);
  if (!support && !help) {
    return nil;
  }
  BOOL ticket = [url.path hasSuffix:@"/requests/new"] || [url.path isEqualToString:@"/feedback.html"];
  return ticket ? @"https://support.altamino.top/index.php?a=add" : @"https://support.altamino.top/";
}

- (NSString *)redirectedURLString:(NSString *)string {
  if (!string) {
    return string;
  }

  AASettingsTargetPreset preset = self.targetPreset;
  NSString *original = [AASettings originalDomain];
  NSString *serviceHost = [AASettings serviceHostForPreset:preset];
  NSString *baseDomain = nil;

  if (preset == AASettingsTargetPresetCustom) {
    NSString *custom = self.customTargetDomain;
    if (custom.length == 0) {
      return string;
    }
    baseDomain = custom;
  } else {
    baseDomain = [AASettings baseDomainForPreset:preset];
  }

  if (baseDomain.length == 0) {
    return string;
  }

  if ([original isEqualToString:baseDomain] &&
      (serviceHost.length == 0 || [serviceHost isEqualToString:original])) {
    return string;
  }

  if (preset != AASettingsTargetPresetCustom) {
    NSString *support = [self supportURLStringFor:string];
    if (support) {
      return support;
    }
  }

  NSMutableString *result = [string mutableCopy];

  // service.aminoapps.com -> preset service host
  if (serviceHost.length > 0) {
    NSString *originalService = [@"service." stringByAppendingString:original];
    [result replaceOccurrencesOfString:originalService
                            withString:serviceHost
                               options:NSCaseInsensitiveSearch
                                 range:NSMakeRange(0, result.length)];
  }

  // other app hosts (api, pm1, af1, ...) -> base domain
  [result replaceOccurrencesOfString:original
                          withString:baseDomain
                             options:NSCaseInsensitiveSearch
                               range:NSMakeRange(0, result.length)];

  return result;
}

@end
