#import "AALocalization.h"

static NSString *const kAASectionRedirection = @"section.redirection";
static NSString *const kAASectionVoice = @"section.voice";
static NSString *const kAASectionGeneral = @"section.general";
static NSString *const kAASectionAbout = @"section.about";
static NSString *const kAAFooterRedirection = @"footer.redirection";
static NSString *const kAAFooterDomainPicker = @"footer.domainPicker";
static NSString *const kAARowReplacementDomain = @"row.replacementDomain";
static NSString *const kAARowLiveKitDomain = @"row.liveKitDomain";
static NSString *const kAARowResetSettings = @"row.resetSettings";
static NSString *const kAARowProfileStudio = @"row.profileStudio";
static NSString *const kAARowVersion = @"row.version";
static NSString *const kAAAlertResetTitle = @"alert.reset.title";
static NSString *const kAAAlertResetMessage = @"alert.reset.message";
static NSString *const kAAAlertCustomDomainTitle = @"alert.customDomain.title";
static NSString *const kAAAlertCustomDomainMessage =
    @"alert.customDomain.message";
static NSString *const kAAAlertEmptyValueTitle = @"alert.emptyValue.title";
static NSString *const kAAAlertEmptyValueMessage = @"alert.emptyValue.message";
static NSString *const kAAButtonCancel = @"button.cancel";
static NSString *const kAAButtonSave = @"button.save";
static NSString *const kAAButtonReset = @"button.reset";
static NSString *const kAAButtonOk = @"button.ok";
static NSString *const kAANotSet = @"notSet";
static NSString *const kAAPresetStable = @"preset.stable";
static NSString *const kAAPresetBeta = @"preset.beta";
static NSString *const kAAPresetMirror = @"preset.mirror";
static NSString *const kAAPresetCustom = @"preset.custom";

#pragma mark - translations

static NSDictionary<NSString *, NSString *> *AAEnglishStrings(void) {
  static NSDictionary<NSString *, NSString *> *strings = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    strings = @{
      kAASectionRedirection : @"Redirection",
      kAASectionVoice : @"Voice",
      @"profile.team" : @"AltTeam",
      @"checkin.result" : @"Checked in · %ld\nAlready checked in · %ld\nFailed · %ld\nRemaining · %ld",
      @"checkin.failed" : @"Check-in failed. Check your connection and sign-in, then try again.",
      @"checkin.all" : @"Check in to all communities",
      @"checkin.short" : @"Check in to all",
      @"checkin.busy" : @"Checking in…",
      @"chat.editFailed" : @"Could not save your edit. Please try again.",
      @"chat.edit" : @"Edit message",
      @"chat.edited" : @"edited",
      kAASectionGeneral : @"General",
      kAASectionAbout : @"About",
      kAAFooterRedirection :
          @"The app's requests are sent to the selected server instead of "
          @"aminoapps.com. Restart the app to apply the change fully.",
      kAAFooterDomainPicker :
          @"The app's \"aminoapps.com\" domain is replaced with the selected "
          @"one. Changes apply to new requests — restart the app for the full "
          @"effect.",
      kAARowReplacementDomain : @"Replacement domain",
      kAARowLiveKitDomain : @"Voice server",
      kAARowResetSettings : @"Reset settings",
      kAARowProfileStudio : @"Profile Studio",
      kAARowVersion : @"Version",
      kAAAlertResetTitle : @"Reset settings?",
      kAAAlertResetMessage :
          @"The server settings will be restored to their default values.",
      kAAAlertCustomDomainTitle : @"Custom domain",
      kAAAlertCustomDomainMessage :
          @"Enter the domain the app's requests should be redirected to.",
      kAAAlertEmptyValueTitle : @"Empty value",
      kAAAlertEmptyValueMessage : @"The domain cannot be empty.",
      kAAButtonCancel : @"Cancel",
      kAAButtonSave : @"Save",
      kAAButtonReset : @"Reset",
      kAAButtonOk : @"OK",
      kAANotSet : @"not set",
      kAAPresetStable : @"Stable",
      kAAPresetBeta : @"Beta",
      kAAPresetMirror : @"Mirror",
      kAAPresetCustom : @"Custom domain",
    };
  });
  return strings;
}

static NSDictionary<NSString *, NSString *> *AARussianStrings(void) {
  static NSDictionary<NSString *, NSString *> *strings = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    strings = @{
      kAASectionRedirection : @"Перенаправление",
      kAASectionVoice : @"Голос",
      @"profile.team" : @"Команда AltAmino",
      @"checkin.result" : @"Отмечено · %ld\nУже отмечено · %ld\nОшибок · %ld\nОсталось · %ld",
      @"checkin.failed" : @"Не удалось отметиться. Проверьте подключение и вход в аккаунт.",
      @"checkin.all" : @"Отметиться во всех сообществах",
      @"checkin.short" : @"Отметиться везде",
      @"checkin.busy" : @"Отмечаемся…",
      @"chat.editFailed" : @"Не удалось сохранить изменения. Попробуйте ещё раз.",
      @"chat.edit" : @"Изменить сообщение",
      @"chat.edited" : @"изменено",
      kAASectionGeneral : @"Общие",
      kAASectionAbout : @"О твике",
      kAAFooterRedirection :
          @"Запросы приложения отправляются на выбранный сервер вместо "
          @"aminoapps.com. Для полного применения перезапустите приложение.",
      kAAFooterDomainPicker :
          @"Домен «aminoapps.com» приложения заменяется на выбранный. "
          @"Изменения применяются к новым запросам — для полного эффекта "
          @"перезапустите приложение.",
      kAARowReplacementDomain : @"Домен замены",
      kAARowLiveKitDomain : @"Голосовой сервер",
      kAARowResetSettings : @"Сбросить настройки",
      kAARowProfileStudio : @"Студия профиля",
      kAARowVersion : @"Версия",
      kAAAlertResetTitle : @"Сбросить настройки?",
      kAAAlertResetMessage :
          @"Настройки сервера вернутся к значениям по умолчанию.",
      kAAAlertCustomDomainTitle : @"Свой домен",
      kAAAlertCustomDomainMessage :
          @"Введите домен, на которое нужно перенаправлять запросы.",
      kAAAlertEmptyValueTitle : @"Пустое значение",
      kAAAlertEmptyValueMessage : @"Домен не может быть пустым.",
      kAAButtonCancel : @"Отмена",
      kAAButtonSave : @"Сохранить",
      kAAButtonReset : @"Сбросить",
      kAAButtonOk : @"Ок",
      kAANotSet : @"не задан",
      kAAPresetStable : @"Стабильный",
      kAAPresetBeta : @"Бета",
      kAAPresetMirror : @"Зеркало",
      kAAPresetCustom : @"Свой домен",
    };
  });
  return strings;
}

#pragma mark - language detection

// "ru-RU" -> "ru", "en_US" -> "en"
static NSString *AANormalizedLanguageCode(NSString *language) {
  if (language.length == 0) {
    return nil;
  }

  NSString *code = [[language componentsSeparatedByString:@"-"].firstObject
                       componentsSeparatedByString:@"_"]
                       .firstObject;
  return code.lowercaseString;
}

static NSString *AAApplicationLanguage(void) {
  NSBundle *bundle = [NSBundle mainBundle];

  for (NSString *candidate in bundle.preferredLocalizations) {
    NSString *code = AANormalizedLanguageCode(candidate);
    if ([code isEqualToString:@"ru"] || [code isEqualToString:@"en"]) {
      return code;
    }
  }

  return nil;
}

// App language first, system language second.
static NSString *AAResolvedLanguage(void) {
  static NSString *language = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    language = @"en";

    NSString *applicationLanguage = AAApplicationLanguage();
    if (applicationLanguage) {
      language = applicationLanguage;
      return;
    }

    for (NSString *candidate in [NSLocale preferredLanguages]) {
      NSString *code = AANormalizedLanguageCode(candidate);
      if ([code isEqualToString:@"ru"]) {
        language = @"ru";
        break;
      }
      if ([code isEqualToString:@"en"]) {
        language = @"en";
        break;
      }
    }
  });
  return language;
}

#pragma mark - api

NSString *AALocalizationLanguage(void) { return AAResolvedLanguage(); }

// Selected language, English fallback, then the key itself.
NSString *AALocalizedString(NSString *key) {
  if (key.length == 0) {
    return @"";
  }

  NSString *language = AAResolvedLanguage();

  if ([language isEqualToString:@"ru"]) {
    NSString *value = AARussianStrings()[key];
    if (value) {
      return value;
    }
  }

  NSString *fallback = AAEnglishStrings()[key];
  return fallback ?: key;
}
