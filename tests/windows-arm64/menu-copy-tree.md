# Ordinary NSMenu / NSMenuItem copy tree

Public classes conform to NSCopying, and submenu management exposes distinct menu membership and parent links:
- https://developer.apple.com/documentation/appkit/nsmenu
- https://developer.apple.com/documentation/appkit/nsmenuitem
- https://developer.apple.com/documentation/appkit/nsmenuitem/submenu
- https://developer.apple.com/documentation/appkit/nsmenuitem/parentitem
- https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/MenuList/Articles/HowMenusWork.html
- https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/MenuList/Articles/ViewsInMenuItems.html

Before: menu copy copied only immediate items and discarded every submenu as well as important public menu/item settings (hidden/alternate states, attributed titles, tooltips, indentation, images, menu configuration). After: copy ordinary acyclic hierarchy recursively with independent menu/item instances and ownership links; preserve implemented supported menu and item metadata, explicit appearance override (not a resolved inherited value), action/target and represented object reference, and separators. Application model objects and retained immutable/image/font references are shared as metadata rather than cloned. Independent source or copied menu mutations do not rewrite the other hierarchy.

Guest `menu-copy-tree.m`: AppKit MRC, expected exit 0 marker `MENU COPY TREE OK`; distinct public tests for nested copies, copied parent chain, copied explicit/inherited appearance, item state/text/images/keys, direct detached item copy, independent mutation and surviving source removal. Pure Objective-C public object model; there is no separate C host surrogate. No application/window/tracking/input/action execution, or guest execution in cloud.

Limitations: ordinary acyclic menu trees and implemented metadata. Apple describes custom menu views being copied by archiving/unarchiving; that capability remains unsupported and a custom attached view is not assigned to two items. Invalid cycles and custom subclass-specific copy state beyond normal initializers/properties, native display or exact Apple delegate-copy policy are outside scope.
