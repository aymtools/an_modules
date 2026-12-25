// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// 默认的页面路由生成器，使用 [MaterialPageRoute] 包装模块页面内容。
///
/// 若业务层需要自定义转场动画或避免直接依赖 `material.dart`，
/// 可通过设置 `ModuleContainer.pageRouteGenerator` 进行全局替换。
PageRoute<dynamic> defaultPageRouteGenerator(
    RouteSettings settings, Widget content) {
  return MaterialPageRoute(
    settings: settings,
    builder: (_) => content,
  );
}
