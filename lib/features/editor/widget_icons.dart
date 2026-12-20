import 'package:flutter/material.dart';

import '../../core/codec/material_icons.dart';
import '../../core/model/loom_node.dart';
import '../../core/schema/widget_schema.dart';

const _extra = <String, IconData>{
  'crop_square': Icons.crop_square,
  'view_column': Icons.view_column,
  'view_agenda': Icons.view_agenda,
  'open_with': Icons.open_with,
  'padding': Icons.padding,
  'filter_center_focus': Icons.filter_center_focus,
  'format_align_center': Icons.format_align_center,
  'unfold_more': Icons.unfold_more,
  'unfold_less': Icons.unfold_less,
  'space_bar': Icons.space_bar,
  'wrap_text': Icons.wrap_text,
  'horizontal_rule': Icons.horizontal_rule,
  'format_color_text': Icons.format_color_text,
  'crop_free': Icons.crop_free,
  'smart_button': Icons.smart_button,
  'check_box_outline_blank': Icons.check_box_outline_blank,
  'touch_app': Icons.touch_app,
  'threed_rotation': Icons.threed_rotation,
  'check_box': Icons.check_box,
  'toggle_on': Icons.toggle_on,
  'arrow_drop_down_circle': Icons.arrow_drop_down_circle,
  'web_asset': Icons.web_asset,
  'web': Icons.web,
  'pan_tool': Icons.pan_tool,
  'ads_click': Icons.ads_click,
  'opacity': Icons.opacity,
  'keyboard': Icons.keyboard,
  'center_focus_strong': Icons.center_focus_strong,
  'view_carousel': Icons.view_carousel,
  'view_list': Icons.view_list,
  'photo': Icons.photo,
  // Widgets of widget_schema_extra.dart.
  'more_vert': Icons.more_vert,
  'chat_bubble_outline': Icons.chat_bubble_outline,
  'donut_large': Icons.donut_large,
  'linear_scale': Icons.linear_scale,
  'notifications': Icons.notifications,
  'label': Icons.label,
  'expand_more': Icons.expand_more,
  'checklist': Icons.checklist,
  'rounded_corner': Icons.rounded_corner,
  'account_circle': Icons.account_circle,
  'rotate_right': Icons.rotate_right,
  'zoom_out_map': Icons.zoom_out_map,
  'fit_screen': Icons.fit_screen,
  'text_fields': Icons.text_fields,
  'zoom_in': Icons.zoom_in,
  'mouse': Icons.mouse,
  'star_rate': Icons.star_rate,
  'exposure': Icons.exposure,
  'pin': Icons.pin,
  'favorite': Icons.favorite,
  'radio_button_checked': Icons.radio_button_checked,
  'tab': Icons.tab,
  'timer': Icons.timer,
  'flip': Icons.flip,
  'gradient': Icons.gradient,
  'bar_chart': Icons.bar_chart,
  'draw': Icons.draw,
  'inbox': Icons.inbox,
  'public': Icons.public,
  'play_circle': Icons.play_circle,
  'qr_code_scanner': Icons.qr_code_scanner,
  'map': Icons.map,
};

IconData iconNamed(String name) => materialIcons[name] ?? _extra[name] ?? Icons.widgets_outlined;

IconData iconForNode(LoomNode n) {
  switch (n.kind) {
    case LoomNodeKind.helperCall:
      return Icons.functions;
    case LoomNodeKind.conditional:
      return Icons.call_split;
    case LoomNodeKind.loop:
      return Icons.repeat;
    case LoomNodeKind.opaque:
      return Icons.code;
    case LoomNodeKind.customWidget:
      return Icons.extension;
    case LoomNodeKind.widget:
      final spec = specFor(n.type) ?? specFor(n.baseType);
      return spec == null ? Icons.widgets_outlined : iconNamed(spec.icon);
  }
}
