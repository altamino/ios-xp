TARGET := iphone:clang:latest:13.0
INSTALL_TARGET_PROCESSES = Amino AltAmino Main Main-1


include $(THEOS)/makefiles/common.mk

TWEAK_NAME = aa-xp

aa-xp_FILES = src/Redirection.x src/fixes/ChatBubbleNilResourceURLFix.x src/fixes/FirebaseKeychainFixes.x src/fixes/ShareLinksFix.x src/fixes/ServersNdcMsgSigIsNotExist.x src/fixes/UIIncorrectColorFix.x src/fixes/UsersSearchFix.x src/fixes/ChatInputCursorFix.x src/fixes/AppAttestFastFail.x src/fixes/CommunityIconFix.x src/fixes/ProfileSaveFix.x src/fixes/VoiceChatNdcIdFix.x src/fixes/LiveChannelTypeFix.x src/features/AdKiller.x src/features/TrackKiller.x src/features/FeedLaunchCache.x src/features/LiveKitVoice.x src/features/AARequests.m src/features/ChatMetadata.x src/features/ChatDisplay.x src/features/ChatActions.x src/features/AltTeam.x src/features/BulkCheckIn.x src/settings/AALocalization.m src/settings/AASettings.m src/settings/AASettingsViewController.m src/settings/AASettingsDomainPickerViewController.m src/settings/AASettingsMenu.x
aa-xp_FILES += src/features/AAChatUI.m src/features/ChatComposer.x src/features/ChatPersonas.m src/features/ChatUploads.m src/features/ChatAttachments.m src/features/ChatViewer.m src/features/ChatReactions.m src/features/ChatMenu.m src/features/ChatRows.x
aa-xp_FILES += src/features/AAProfile.m src/features/ProfileEffects.m src/features/ProfileNames.x src/features/ProfileHeader.x src/features/ProfileMusic.m src/features/ProfileStudio.m src/features/ProfileEditRows.x src/features/FreeCoins.x src/fixes/OldServers.x src/fixes/StickerPacksFix.x src/features/YouTubePlayback.x
aa-xp_FILES += src/features/AltMark.m src/features/AltMarkDraw.m src/features/AltMarkRender.x src/features/AltBlocks.m src/features/AltBlocksHost.x src/features/AltEditorBar.x
aa-xp_FRAMEWORKS = UIKit Photos AVFoundation AVKit ImageIO QuartzCore CoreGraphics CoreText
aa-xp_WEAK_FRAMEWORKS = PhotosUI
aa-xp_CFLAGS = -fobjc-arc -Isrc/settings
aa-xp_LIBRARIES = z

include $(THEOS_MAKE_PATH)/tweak.mk
