# Design system

Paths are from `ios/`.

Screens draw only with the design system (#87), never with a colour, size or
font of their own. It follows the approved design reference and Apple's HIG.

- **Colours** live in SharedKit (`Shared/DesignSystem/ShippedColor.swift`), so
  the shield and the widgets share them. Each has a light, dark and Increase
  Contrast value. Use them as `.foregroundStyle(.textPrimary)`,
  `.background(.brand)`, or `ShippedColor.brand.uiColor` in UIKit. Orange is
  `brand` as a fill with `onBrand` (black) type on it; orange type on the
  screen's background is `brandText`, which is darker in light mode. The
  flame's fire ramp (`ShippedColor.fire`, nine steps) and its glow
  (`fireGlow`) are the same in every appearance.
- **Type and radii** live in SharedKit too (`Shared/DesignSystem/`
  `Typography.swift` and `Radius.swift`), so the widgets set their numbers
  and round their corners as the app does: `.shippedFont(.display)`,
  `Radius.card`. The styles only widgets use (`numeralLarge`, `widgetLine`,
  `numeralUnit`, `widgetRow`, `widgetLabel`, `widgetDetail`, `ringNumber`,
  `axisLabel`) come from the Widgets and Lock Screen boards; every label in
  a widget is set in one of the styles. **Spacing and motion** live in the app
  (`Shipped/DesignSystem/Foundations/`): `Spacing.screen`,
  `.shippedAnimation(Motion.fill, value:)`.
  Every text style scales with Dynamic Type, and every animation has its
  Reduce Motion alternative. The title styles (`headline`,
  `screenTitle`, `title`, `title2`, `title3`) and button labels (`button`)
  keep their words whole: where
  a word is wider than its line, the text shrinks (to half its size at most)
  instead of breaking the word. A `lineLimit` set on the text, or on a
  container around it, turns that off.
  The numeral styles (`display`, `numeral`, `stat`) track their digits
  tightly, and tracking also follows the last digit, which then gets cut
  off at large sizes. Set a number in them with `Text(trackedNumber:)`,
  which leaves the last digit untracked. Words set in them, such as
  Settings' "5 days a week", go through it too, for their last letter.
- **A scrolling screen with no navigation bar** needs `.fadesUnderStatusBar(inset:)` on what scrolls, or its text runs over the clock and battery (#431).
  With a navigation bar, iOS keeps rows clear itself.

- **Parts** (`Shipped/DesignSystem/Components/`): the buttons
  (`.buttonStyle(.shippedPrimary)`, `StackedButtons`), `ShippedList` with
  `ValueRow` and `DetailRow`, `MessageCard`, `BigCount` and the fill
  behind it (`FillStageLayout`, which Today draws with, and
  `GoalFill.fraction`), `StreakCount`, `HistoryCell`, and the commit-grid
  mark (`GridMarkView`, or `GridMark.shieldIcon()` for the shield) from
  SharedKit. Each has previews in light, dark and the largest accessibility
  size, and `DesignSystemGallery` shows them all on one page in debug builds.
- **The dot field** (`Shipped/DesignSystem/DotField/`, #107): the
  onboarding's dots. See [DotField/README.md](DotField/README.md).
- `ShippedTests/DesignSystem/` checks every text colour against its
  backgrounds at 4.5:1, lays out every part at the largest text size, and
  renders numbers in the numeral styles to check no digit is cut off.
