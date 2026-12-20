import 'package:flutter/widgets.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

/// The app's icon set: Tabler outline icons (one thin, rounded stroke).
///
/// New UI icons come from here (or straight from [TablerIcons] for one-offs),
/// never mixed with Material's filled/outlined icons. See DESIGN.md › Icons.
abstract final class LoomIcons {
  // Rail / workspaces.
  static const IconData build = TablerIcons.layout_dashboard;
  static const IconData storyboard = TablerIcons.route;
  static const IconData debug = TablerIcons.player_play;
  static const IconData data = TablerIcons.database;
  static const IconData code = TablerIcons.file_code;
  static const IconData versions = TablerIcons.git_branch;
  static const IconData appSettings = TablerIcons.device_mobile_cog;
  static const IconData ai = TablerIcons.sparkles;
  static const IconData settings = TablerIcons.settings;

  // Side panels: views of the Construir panel and inspector categories.
  static const IconData pages = TablerIcons.files;
  static const IconData tree = TablerIcons.sitemap;
  static const IconData add = TablerIcons.plus;
  static const IconData search = TablerIcons.search;
  static const IconData layoutTab = TablerIcons.layout;
  static const IconData style = TablerIcons.paint;
  static const IconData visibility = TablerIcons.eye;
  static const IconData actions = TablerIcons.bolt;
  static const IconData advanced = TablerIcons.adjustments;

  // Folders of pages and components (Páginas) and of the project's files.
  static const IconData folder = TablerIcons.folder;
  static const IconData folderOpen = TablerIcons.folder_open;
  static const IconData newFolder = TablerIcons.folder_plus;

  /// The page the app opens on.
  static const IconData startPage = TablerIcons.home;
}
