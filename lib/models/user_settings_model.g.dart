// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'user_settings_model.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class UserSettingsModelAdapter extends TypeAdapter<UserSettingsModel> {
  @override
  final int typeId = 1;

  @override
  UserSettingsModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return UserSettingsModel(
      theme: fields[0] as String,
      primaryColor: fields[1] as String,
      colorPalette: fields[21] as String,
      defaultWorkMinutes: fields[2] as int,
      defaultBreakMinutes: fields[3] as int,
      autoStartBreaks: fields[4] as bool,
      autoStartWork: fields[5] as bool,
      enableNotifications: fields[6] as bool,
      enableSounds: fields[7] as bool,
      notificationSound: fields[8] as String,
      audioQuality: fields[9] as String,
      audioFormat: fields[10] as String,
      defaultAudioPath: fields[11] as String,
      enableNoiseReduction: fields[12] as bool,
      playAudioDuringWork: fields[19] as bool,
      playAudioDuringBreaks: fields[20] as bool,
      language: fields[13] as String,
      dateFormat: fields[14] as String,
      timeFormat: fields[15] as String,
      enableAnalytics: fields[16] as bool,
      autoBackup: fields[17] as bool,
      backupPath: fields[18] as String,
      developmentDataEnabled: fields[22] as bool,
      autoOpenJournalAfterFocus: fields[23] as bool,
      cardAcquisitionMode: fields[24] as String,
      sessionCompletionCardCount: fields[25] as int,
      cardAcquireTiming: fields[26] as String,
      rogueChallengeList: (fields[27] as List?)?.cast<String>(),
      colorBackgroundBySessionMode: fields[28] as bool,
      hotkeyStartPause: fields[29] as String? ?? '',
      hotkeyStop: fields[30] as String? ?? '',
      hotkeyTogglePopover: fields[31] as String? ?? '',
      publicProfileEnabled: fields[32] as bool? ?? false,
      shareNonProjectSessions: fields[33] as bool? ?? false,
      shareJournalText: fields[34] as bool? ?? false,
      publicHandle: fields[35] as String? ?? '',
      keepAwakeDuringSession: fields[36] as bool? ?? true,
      focusmateApiKey: fields[37] as String? ?? '',
      focusmateDisplayName: fields[38] as String? ?? '',
      focusmateLinkState: fields[39] as String? ?? '',
      journalCampaignMode: fields[40] as bool? ?? false,
      journalScrollMode: fields[41] as bool? ?? false,
      journalTaskMode: fields[42] as bool? ?? false,
      journalFriendsVisibility: fields[43] as bool? ?? false,
      workoutRestSeconds: (fields[44] as num?)?.toInt() ?? 60,
      workoutAutoStartRest: fields[45] as bool? ?? true,
      workoutVibrateOnRestEnd: fields[46] as bool? ?? true,
      workoutLetterSetLabels: fields[47] as bool? ?? false,
      workoutWeightStep: (fields[48] as num?)?.toDouble() ?? 2.5,
      workoutWeightUnit: fields[49] as String? ?? 'kg',
    );
  }

  @override
  void write(BinaryWriter writer, UserSettingsModel obj) {
    writer
      ..writeByte(50)
      ..writeByte(0)
      ..write(obj.theme)
      ..writeByte(1)
      ..write(obj.primaryColor)
      ..writeByte(21)
      ..write(obj.colorPalette)
      ..writeByte(2)
      ..write(obj.defaultWorkMinutes)
      ..writeByte(3)
      ..write(obj.defaultBreakMinutes)
      ..writeByte(4)
      ..write(obj.autoStartBreaks)
      ..writeByte(5)
      ..write(obj.autoStartWork)
      ..writeByte(6)
      ..write(obj.enableNotifications)
      ..writeByte(7)
      ..write(obj.enableSounds)
      ..writeByte(8)
      ..write(obj.notificationSound)
      ..writeByte(9)
      ..write(obj.audioQuality)
      ..writeByte(10)
      ..write(obj.audioFormat)
      ..writeByte(11)
      ..write(obj.defaultAudioPath)
      ..writeByte(12)
      ..write(obj.enableNoiseReduction)
      ..writeByte(19)
      ..write(obj.playAudioDuringWork)
      ..writeByte(20)
      ..write(obj.playAudioDuringBreaks)
      ..writeByte(13)
      ..write(obj.language)
      ..writeByte(14)
      ..write(obj.dateFormat)
      ..writeByte(15)
      ..write(obj.timeFormat)
      ..writeByte(16)
      ..write(obj.enableAnalytics)
      ..writeByte(17)
      ..write(obj.autoBackup)
      ..writeByte(18)
      ..write(obj.backupPath)
      ..writeByte(22)
      ..write(obj.developmentDataEnabled)
      ..writeByte(23)
      ..write(obj.autoOpenJournalAfterFocus)
      ..writeByte(24)
      ..write(obj.cardAcquisitionMode)
      ..writeByte(25)
      ..write(obj.sessionCompletionCardCount)
      ..writeByte(26)
      ..write(obj.cardAcquireTiming)
      ..writeByte(27)
      ..write(obj.rogueChallengeList)
      ..writeByte(28)
      ..write(obj.colorBackgroundBySessionMode)
      ..writeByte(29)
      ..write(obj.hotkeyStartPause)
      ..writeByte(30)
      ..write(obj.hotkeyStop)
      ..writeByte(31)
      ..write(obj.hotkeyTogglePopover)
      ..writeByte(32)
      ..write(obj.publicProfileEnabled)
      ..writeByte(33)
      ..write(obj.shareNonProjectSessions)
      ..writeByte(34)
      ..write(obj.shareJournalText)
      ..writeByte(35)
      ..write(obj.publicHandle)
      ..writeByte(36)
      ..write(obj.keepAwakeDuringSession)
      ..writeByte(37)
      ..write(obj.focusmateApiKey)
      ..writeByte(38)
      ..write(obj.focusmateDisplayName)
      ..writeByte(39)
      ..write(obj.focusmateLinkState)
      ..writeByte(40)
      ..write(obj.journalCampaignMode)
      ..writeByte(41)
      ..write(obj.journalScrollMode)
      ..writeByte(42)
      ..write(obj.journalTaskMode)
      ..writeByte(43)
      ..write(obj.journalFriendsVisibility)
      ..writeByte(44)
      ..write(obj.workoutRestSeconds)
      ..writeByte(45)
      ..write(obj.workoutAutoStartRest)
      ..writeByte(46)
      ..write(obj.workoutVibrateOnRestEnd)
      ..writeByte(47)
      ..write(obj.workoutLetterSetLabels)
      ..writeByte(48)
      ..write(obj.workoutWeightStep)
      ..writeByte(49)
      ..write(obj.workoutWeightUnit);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserSettingsModelAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
