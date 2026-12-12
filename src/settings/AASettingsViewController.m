#import "AASettingsViewController.h"
#import "AALocalization.h"
#import "AASettings.h"
#import "AASettingsDomainPickerViewController.h"
#import "../features/AAProfile.h"

typedef NS_ENUM(NSInteger, AASettingsSection) {
  AASettingsSectionRedirection = 0,
  AASettingsSectionVoice = 1,
  AASettingsSectionGeneral = 2,
  AASettingsSectionAbout = 3
};

@interface AASettingsViewController ()

@end

@implementation AASettingsViewController

- (instancetype)init {
  return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
  [super viewDidLoad];

  self.title = @"AltAmino XPerience";
  self.tableView.rowHeight = UITableViewAutomaticDimension;
  self.tableView.estimatedRowHeight = 44.0;
  self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
}

#pragma mark - table view data source

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
  return 4;
}

- (NSInteger)tableView:(UITableView *)tableView
    numberOfRowsInSection:(NSInteger)section {
  switch (section) {
  case AASettingsSectionRedirection:
    return 1;
  case AASettingsSectionGeneral:
    return 2;
  default:
    return 1;
  }
}

- (NSString *)tableView:(UITableView *)tableView
    titleForHeaderInSection:(NSInteger)section {
  switch (section) {
  case AASettingsSectionRedirection:
    return AALocalizedString(@"section.redirection");
  case AASettingsSectionVoice:
    return AALocalizedString(@"section.voice");
  case AASettingsSectionGeneral:
    return AALocalizedString(@"section.general");
  default:
    return AALocalizedString(@"section.about");
  }
}

- (NSString *)tableView:(UITableView *)tableView
    titleForFooterInSection:(NSInteger)section {
  if (section == AASettingsSectionRedirection) {
    return AALocalizedString(@"footer.redirection");
  }
  return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
  if (indexPath.section == AASettingsSectionRedirection) {
    if (indexPath.row == 0) {
      AASettingsTargetPreset preset = [AASettings shared].targetPreset;
      UITableViewCell *cell =
          [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1
                                 reuseIdentifier:nil];
      cell.textLabel.text = AALocalizedString(@"row.replacementDomain");
      cell.detailTextLabel.text = [AASettings shared].effectiveTargetDomain;
      cell.detailTextLabel.adjustsFontSizeToFitWidth = YES;
      cell.detailTextLabel.minimumScaleFactor = 0.8;
      cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
      cell.accessibilityValue = [AASettings titleForPreset:preset];

      return cell;
    }
  }

  if (indexPath.section == AASettingsSectionVoice) {
    AASettingsLiveKitPreset preset = [AASettings shared].liveKitPreset;
    UITableViewCell *cell =
        [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1
                               reuseIdentifier:nil];
    cell.textLabel.text = AALocalizedString(@"row.liveKitDomain");
    cell.detailTextLabel.text = [AASettings hostForLiveKitPreset:preset];
    cell.detailTextLabel.adjustsFontSizeToFitWidth = YES;
    cell.detailTextLabel.minimumScaleFactor = 0.8;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;

    return cell;
  }

  if (indexPath.section == AASettingsSectionGeneral && indexPath.row == 0) {
    UITableViewCell *cell =
        [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                               reuseIdentifier:nil];
    cell.textLabel.text = AALocalizedString(@"row.profileStudio");
    cell.imageView.image = [UIImage systemImageNamed:@"sparkles"];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;

    return cell;
  }

  if (indexPath.section == AASettingsSectionGeneral) {
    UITableViewCell *cell =
        [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                               reuseIdentifier:nil];
    cell.textLabel.text = AALocalizedString(@"row.resetSettings");
    cell.textLabel.textAlignment = NSTextAlignmentCenter;
    cell.textLabel.textColor = [UIColor systemRedColor];

    return cell;
  }

  UITableViewCell *cell =
      [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1
                             reuseIdentifier:nil];
  cell.textLabel.text = AALocalizedString(@"row.version");
  cell.detailTextLabel.text = AASettingsVersion;
  cell.selectionStyle = UITableViewCellSelectionStyleNone;

  return cell;
}

#pragma mark - table view delegate

- (void)tableView:(UITableView *)tableView
    didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
  [tableView deselectRowAtIndexPath:indexPath animated:YES];

  if (indexPath.section == AASettingsSectionRedirection) {
    if (indexPath.row == 0) {
      [self openDomainPicker];
    }
    return;
  }

  if (indexPath.section == AASettingsSectionVoice) {
    [self openLiveKitPicker];
    return;
  }

  if (indexPath.section == AASettingsSectionGeneral) {
    if (indexPath.row == 0) {
      AAOpenProfileStudio(self, 0);
    } else {
      [self confirmReset];
    }
  }
}

#pragma mark - actions

- (void)openDomainPicker {
  AASettingsDomainPickerViewController *picker =
      [[AASettingsDomainPickerViewController alloc] init];

  if (self.navigationController) {
    [self.navigationController pushViewController:picker animated:YES];
  } else {
    UINavigationController *navigation =
        [[UINavigationController alloc] initWithRootViewController:picker];
    navigation.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [self presentViewController:navigation animated:YES completion:nil];
  }
}

- (void)openLiveKitPicker {
  UIAlertController *alert = [UIAlertController
      alertControllerWithTitle:AALocalizedString(@"row.liveKitDomain")
                       message:nil
                preferredStyle:UIAlertControllerStyleActionSheet];

  AASettingsLiveKitPreset current = [AASettings shared].liveKitPreset;
  for (NSNumber *presetNumber in @[
           @(AASettingsLiveKitPresetKioraa),
           @(AASettingsLiveKitPresetAltamino),
         ]) {
    AASettingsLiveKitPreset preset = presetNumber.integerValue;
    NSString *host = [AASettings hostForLiveKitPreset:preset];
    NSString *title = preset == current ? [@"✓ " stringByAppendingString:host] : host;
    __weak AASettingsViewController *weakSelf = self;
    [alert addAction:[UIAlertAction
                         actionWithTitle:title
                                   style:UIAlertActionStyleDefault
                                 handler:^(UIAlertAction *action) {
                                   [[AASettings shared] setLiveKitPreset:preset];
                                   [weakSelf.tableView reloadData];
                                 }]];
  }
  [alert addAction:[UIAlertAction actionWithTitle:AALocalizedString(@"button.cancel")
                                            style:UIAlertActionStyleCancel
                                          handler:nil]];

  // Action sheets need a popover anchor on iPad.
  NSIndexPath *voiceIndexPath = [NSIndexPath indexPathForRow:0
                                                   inSection:AASettingsSectionVoice];
  alert.popoverPresentationController.sourceView = self.tableView;
  alert.popoverPresentationController.sourceRect =
      [self.tableView rectForRowAtIndexPath:voiceIndexPath];

  [self presentViewController:alert animated:YES completion:nil];
}

- (void)confirmReset {
  UIAlertController *alert = [UIAlertController
      alertControllerWithTitle:AALocalizedString(@"alert.reset.title")
                       message:AALocalizedString(@"alert.reset.message")
                preferredStyle:UIAlertControllerStyleAlert];

  __weak AASettingsViewController *weakSelf = self;
  [alert addAction:[UIAlertAction
                       actionWithTitle:AALocalizedString(@"button.cancel")
                                 style:UIAlertActionStyleCancel
                               handler:nil]];
  [alert addAction:[UIAlertAction
                       actionWithTitle:AALocalizedString(@"button.reset")
                                 style:UIAlertActionStyleDestructive
                               handler:^(UIAlertAction *action) {
                                 [[AASettings shared] resetToDefaults];
                                 [weakSelf.tableView reloadData];
                               }]];

  [self presentViewController:alert animated:YES completion:nil];
}

@end
