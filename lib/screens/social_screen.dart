import 'package:flutter/material.dart';
import 'package:solo_level_system/screens/friends_screen.dart';
import 'package:solo_level_system/screens/guilds_screen.dart';

enum _SocialView { friends, guilds }

/// Analytics "Social" tab: 1:1 friends and guilds side by side.
class SocialScreen extends StatefulWidget {
  const SocialScreen({super.key});

  @override
  State<SocialScreen> createState() => _SocialScreenState();
}

class _SocialScreenState extends State<SocialScreen> {
  _SocialView _view = _SocialView.friends;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: SizedBox(
            width: double.infinity,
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
              onSelectionChanged: (s) => setState(() => _view = s.first),
            ),
          ),
        ),
        Expanded(
          child: _view == _SocialView.friends
              ? const FriendsScreen()
              : const GuildsScreen(),
        ),
      ],
    );
  }
}
