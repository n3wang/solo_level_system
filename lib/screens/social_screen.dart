import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:solo_level_system/constants/app_ui_sizes.dart';
import 'package:solo_level_system/models/card_model.dart';
import 'package:solo_level_system/screens/friends_screen.dart';
import 'package:solo_level_system/widgets/character/character_stat_panel.dart';

/// Analytics "Social" tab: character stats and the friends hub.
class SocialScreen extends StatefulWidget {
  const SocialScreen({super.key});

  @override
  State<SocialScreen> createState() => _SocialScreenState();
}

class _SocialScreenState extends State<SocialScreen> {
  late final Future<void> _statsBoxesFuture;

  @override
  void initState() {
    super.initState();
    _statsBoxesFuture = _ensureBoxIsOpen<CardModel>('motivationItems');
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildCharacterStats(),
        const Expanded(child: FriendsScreen()),
      ],
    );
  }

  Widget _buildCharacterStats() {
    return FutureBuilder(
      future: _statsBoxesFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox.shrink();
        }
        if (snapshot.hasError) {
          return Center(child: Text('Error loading stats: ${snapshot.error}'));
        }

        return ValueListenableBuilder(
          valueListenable: Hive.box<CardModel>('motivationItems').listenable(),
          builder: (context, motivationBox, _) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(
                AppUiSizes.lg,
                0,
                AppUiSizes.lg,
                AppUiSizes.md,
              ),
              child: CharacterStatPanel(cards: motivationBox.values.toList()),
            );
          },
        );
      },
    );
  }

  Future<void> _ensureBoxIsOpen<T>(String boxName) async {
    if (!Hive.isBoxOpen(boxName)) {
      await Hive.openBox<T>(boxName);
    }
  }
}
