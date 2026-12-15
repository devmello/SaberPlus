import 'package:material_ui/material_ui.dart';
import 'package:stow/stow.dart';

/// A text field for a [String] setting, saved as you type, and showing
/// the setting's new value when something else changes it.
class SettingsTextField extends StatefulWidget {
  const new({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.pref,
    this.keyboardType,
    this.obscureText = false,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Stow<dynamic, String, dynamic> pref;
  final TextInputType? keyboardType;
  final bool obscureText;

  @override
  State<SettingsTextField> createState() => _SettingsTextFieldState();
}

class _SettingsTextFieldState extends State<SettingsTextField> {
  late final controller = TextEditingController(text: widget.pref.value);

  void _prefChanged() {
    if (controller.text != widget.pref.value) {
      controller.text = widget.pref.value;
    }
  }

  @override
  void initState() {
    super.initState();
    widget.pref.addListener(_prefChanged);
    if (!widget.pref.loaded) {
      widget.pref.waitUntilRead().then((_) {
        if (mounted && controller.text.isEmpty) {
          controller.text = widget.pref.value;
        }
      });
    }
  }

  @override
  void dispose() {
    widget.pref.removeListener(_prefChanged);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const .symmetric(vertical: 4, horizontal: 16),
      leading: Icon(widget.icon),
      title: Padding(
        padding: const .only(bottom: 4),
        child: TextField(
          controller: controller,
          onChanged: (value) => widget.pref.value = value,
          keyboardType: widget.keyboardType,
          obscureText: widget.obscureText,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(labelText: widget.title),
        ),
      ),
      subtitle: Text(widget.subtitle, style: const TextStyle(fontSize: 13)),
    );
  }
}
