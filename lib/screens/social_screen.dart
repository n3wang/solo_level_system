import 'package:flutter/material.dart';
import 'package:solo_level_system/screens/friends_screen.dart';
import 'package:solo_level_system/screens/guilds_screen.dart';
import 'package:solo_level_system/services/app_nav.dart';
import 'package:solo_level_system/services/auth_service.dart';

enum _SocialView { friends, guilds }

/// Analytics "Social" tab: 1:1 friends and guilds side by side.
class SocialScreen extends StatefulWidget {
  const SocialScreen({super.key});

  @override
  State<SocialScreen> createState() => _SocialScreenState();
}

class _SocialScreenState extends State<SocialScreen> {
  _SocialView _view = _SocialView.friends;

  void _selectView(_SocialView next) {
    setState(() => _view = next);
    if (next == _SocialView.friends &&
        !AccountSession.instance.loggedIn.value) {
      AppNav.openSettingsAccount();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AccountSession.instance.loggedIn,
      builder: (context, loggedIn, _) {
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: SegmentedButton<_SocialView>(
                      segments: const [
                        ButtonSegment(
                          value: _SocialView.friends,
                          icon: Icon(Icons.people_outline),
                          label: Text('Friends'),
                        ),
                        ButtonSegment(
                          value: _SocialView.guilds,
                          icon: Icon(Icons.shield_outlined),
                          label: Text('Guilds'),
                        ),
                      ],
                      selected: {_view},
                      onSelectionChanged: (s) => _selectView(s.first),
                    ),
                  ),
                  if (_view == _SocialView.friends && loggedIn) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Add friend',
                      onPressed: () => FriendsScreen.open(context),
                      icon: const Icon(Icons.person_add_alt_1),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: _view == _SocialView.friends
                  ? const FriendsScreen()
                  : const GuildsScreen(),
            ),
          ],
        );
      },
    );
  }
}
