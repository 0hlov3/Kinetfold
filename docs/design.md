# Design

Kinetfold should look and behave like an app Apple could have shipped: native
components, native navigation, and system styling. This document records the
conventions the existing screens follow, so new screens (History, workout execution)
match them. It describes what is built, not a design system: there are no custom themes,
tokens, or component libraries, and there should not be.

## Principles

- **Native first.** Use the standard SwiftUI component for the job before building
  anything custom. A custom view needs a reason the standard one cannot meet.
- **Content, not chrome.** Screens are lists of the user's data with system
  backgrounds. No decorative images, gradients, cards, or custom backgrounds.
- **Every state is designed.** Empty, no results, unreadable data, and errors each have
  a deliberate presentation.

## Components

- **Screens are `List` or `Form`** in the default inset grouped style, divided into
  `Section`s with short headers and, where they explain something, footers.
- **Values are `LabeledContent`** rows: a label on the leading side and the value on the
  trailing side. At accessibility text sizes the system stacks them.
- **Rows with a title and details** put the title in `.body` and the details in
  `.subheadline` with `.secondary` style, separated by " · ".
- **Empty and no-result states use `ContentUnavailableView`**, with an SF Symbol, a
  title, a short description, and, where it helps, an action.
- **Destructive actions are confirmed** with `confirmationDialog`; errors appear in an
  `alert` with text the user can act on.
- **Validation problems appear in the form**, next to the field, in a `.footnote` with
  `.red` style. Text that is not a valid number is reported as soon as it is typed; a
  missing required value only after the user tries to save.

## Navigation

- Four tabs in a native `TabView`: Today, Calendar, Workouts, History. Each tab has its
  own `NavigationStack`. Training plans live one level below the calendar (the
  "Training Plans" toolbar button), because the calendar is where the schedule they
  produce is seen.
- **Push for viewing, sheet for editing.** Details are pushed onto the stack. Editors
  are sheets with Cancel (`.cancellationAction`) and Save or Done
  (`.confirmationAction`), and an inline title. Nested editors (a step, an exercise)
  are sheets of their own; a repeat block, which holds steps, is pushed inside the
  editor sheet.
- Leaving an editor with unsaved changes asks whether to discard them; swiping the
  sheet down is blocked while there are changes.
- Secondary actions go into a `Menu` (`ellipsis`) in the toolbar, into
  `swipeActions`, and into a `contextMenu`. A gesture is never the only way to do
  something: each swipe or drag also exists as a menu item or a VoiceOver action.
- Tab roots and detail screens use large titles; editors and screens inside them use
  inline titles.

## Liquid Glass

The app takes Liquid Glass from the system and adds none of its own. The tab bar,
navigation bars, toolbar buttons, menus, and sheets get the material automatically on
iOS 26 and later. Do not apply `glassEffect` or custom materials to content, and do not
put backgrounds behind lists that would fight with the glass. Content scrolls under
the floating tab bar and can be scrolled fully above it (a UI test checks this on the
workout detail screen).

## Typography

Only system text styles (`.body`, `.subheadline`, `.footnote`, `.headline`), never fixed
point sizes, so every text follows Dynamic Type. Emphasis comes from the text style and
the `.secondary` foreground style, not from custom weights or colors.

## Color

- **Semantic colors only**: `.primary`, `.secondary`, the system background of lists and
  forms, `.red` for problems and destructive actions, `.orange` for warnings such as an
  unreadable workout. They adapt to light mode, dark mode, and Increase Contrast.
- **The accent color is the system default** (blue). It marks interactive elements:
  buttons, links, the selected tab.
- **Swipe actions** use `.blue` (Duplicate, Restore) and `.orange` (Archive), as Mail
  does; red comes from the destructive role.

### Activity colors

Each activity has a color, defined once in
`Kinetfold/Features/Shared/ActivityKind+Appearance.swift` together with its SF Symbol:

| Activity | Color | Symbol |
| --- | --- | --- |
| Running | `Color.green` | `figure.run` |
| Cycling | `Color.blue` | `figure.outdoor.cycle` |
| Strength | `Color.orange` | `figure.strengthtraining.traditional` |
| Custom activity | `Color.purple` | `figure.mixed.cardio` |

- **Color never stands alone.** It tints the activity's icon, and the activity's name
  is always shown as text next to it. Someone who cannot tell green from orange loses
  nothing.
- **Use it for activity indicators only**: the icon in a workout row, in a scheduled
  workout row (Today, the calendar, plan screens), and the dots in the month view; later
  in History. Do not use it for
  backgrounds, text, or buttons, and do not change the accent color.
- **Presentation only.** `ActivityKind` in `Models/` knows nothing about SwiftUI, and
  colors are never stored.
- **Contrast.** The colors are adaptive system colors. In dark mode all four have at
  least 4.6:1 against the row background. In light mode, green and orange are only
  about 2.2:1 against white (blue and purple about 4:1). That is acceptable because the
  icon only repeats what the text says; it is not acceptable for anything that carries
  information on its own. With Increase Contrast, iOS uses darker variants.
- A workout whose content cannot be read shows a `questionmark.circle` in `.secondary`.

### Scheduled workouts and status

A scheduled workout row (`ScheduledWorkoutRow`, shared by Today and the calendar)
shows the title in `.body`, then "time · activity · summary" in `.subheadline`
`.secondary`, then the status. The status is always a symbol together with a word, in
`.secondary`, so it never relies on color and never competes with the activity colors:

| Status | Symbol |
| --- | --- |
| Planned | `circle` |
| Completed | `checkmark.circle` |
| In progress | `play.circle` |
| Skipped | `forward.end` |
| Missed | `exclamationmark.circle` |
| Cancelled | `xmark.circle` |
| Rest day | `moon.zzz` |

Rows are listed in the day's order (`orderInDay`), never re-sorted by time. A **rest
day** (planned rest, `moon.zzz`) and a **free day** (nothing scheduled) are different
states with different texts; Today shows the next workout in both. Cancelled
occurrences are not shown on Today, and in the calendar only when "Show Cancelled
Workouts" is on.

### Calendar and plans

- **Week view first.** A list of the seven days of the week, in the region's weekday
  order, each a section with its rows; it carries all the information in text. The
  month view is `UICalendarView` (wrapped in `UIViewRepresentable`) with up to three
  activity-colored dots per day, or `moon.zzz` for a rest day, and the selected day's
  list below it.
- **The month view's dots are not read by VoiceOver** (`UICalendarView` does not expose
  decorations). Choosing a day announces what is planned, and the day's list below
  says the same in words; the week view is the accessible overview.
- **A day and a pattern are edited in different places.** Actions on a calendar row or
  a workout's detail screen change that day only, and say so ("Edit for This Day",
  "Only this workout moves"). The plan's own screens change the pattern; the detail
  screen links to the plan.
- **Row actions without gestures.** Calendar rows swipe to skip (leading, orange) and
  cancel (trailing, destructive). The same actions, and moving up and down within the
  day, are VoiceOver actions and context menu items, and every action is also in the
  detail screen's menu. Cancelling asks first, because it is final; skipping is undone
  with "Undo Skip".
- **Plan changes show their effect first.** The editor's preview, ending, and
  archiving list how many workouts are scheduled, updated, or removed, which stay
  because the user changed them, and which cannot be scheduled.
- **A plan's week start belongs to the plan.** New plans take the region's first
  weekday; changing the region later never shifts an existing plan.

## SF Symbols

Icons are SF Symbols, sized by the surrounding text style. Activities use the
`figure.*` family above; the tab bar uses one symbol per tab (`AppTab.systemImage`).
Symbols in buttons and menus always come with a text label; icon-only toolbar buttons
have an accessibility label.

## Branding

The brand mark is a folded **K** in a blue-to-green gradient. It exists in exactly two
places: the app icon and the repository's documentation. It is not part of the app's
interface.

- **App icon**: `Kinetfold/Resources/Assets.xcassets/AppIcon.appiconset`, a single
  1024 × 1024 icon in three appearances, as iOS 18 and later expect:
  - *Any* (`AppIcon.png`): the emblem on a dark navy background, opaque sRGB.
  - *Dark* (`AppIcon-Dark.png`): the emblem alone on a transparent background; the
    system draws the dark background.
  - *Tinted* (`AppIcon-Tinted.png`): the same shape in grayscale; the system applies
    the user's tint.

  Do not round the corners or add a shadow: iOS applies its own mask. Replace all three
  files together, at 1024 × 1024, and keep `Contents.json` as Xcode writes it.
- **Logo**: `docs/branding/Kinetfold-Logo.svg` is the editable source;
  `docs/branding/Kinetfold-Logo.png` is a 1024 × 1024 transparent rendering for places
  that cannot show SVG. Use them in documentation only.
- **The brand colors are not interface colors.** Screens keep the system accent color
  and the activity colors above; the gradient never tints buttons, text, or
  backgrounds, and there is no launch-screen logo or in-app wordmark.

## Light and dark appearance

Every screen works in both without special cases, because only semantic and system
colors are used. Check new screens in both (the screenshot test takes both, see
[development](development.md)).

## Dynamic Type and accessibility

- Every screen must work at the largest accessibility size
  (`AccessibilityXXXL`). Layouts adapt there instead of shrinking text:
  - Library rows drop the activity icon, because the text names the activity.
  - Editor text fields align leading instead of trailing.
  - Duration fields stack minutes and seconds vertically.
  - Segmented pickers become menus.
  - Scheduled workout rows drop the activity icon; Today's date is abbreviated.
  - The calendar's Week/Month picker becomes a menu.
  - Empty states scroll when they are taller than the screen, so their actions stay
    reachable above the tab bar (a UI test checks this on Today).
- Long values in single-line fields may truncate there, as in system apps.
- Every control has a VoiceOver label. Rows combine their texts into one element and
  offer reordering and deletion as VoiceOver actions (`rowActions`).
- Hit targets are standard controls or full-width rows; an icon-only button in a row
  gets at least 44 × 44 pt (the week navigation chevrons).
- `AccessibilityAuditUITests` runs Xcode's accessibility audit on the calendar and plan
  screens for element descriptions, hit regions, and traits. It excludes contrast and
  Dynamic Type, which flag the system styles this design uses on purpose, and it does
  not cover Today, the library, or the editors; check those at the largest text size in
  screenshots and with VoiceOver.
- Number fields use a numeric keyboard with a Done button to dismiss it.

## Localization

- English and German. Every user-facing string is in `Localizable.xcstrings` with a
  German translation; counts use plural variations.
- Numbers, durations, distances, weights, and paces are formatted for the user's locale
  (`WorkoutFormat`), and numbers are typed with the locale's decimal separator. Units
  are metric.
- German text runs about a third longer. Keep labels short, prefer layouts that wrap,
  and check German screens at large text sizes. Prefer the training terms German
  athletes use over literal translations.
- User content (workout and exercise names) is never translated.
