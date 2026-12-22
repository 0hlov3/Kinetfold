# Beta acceptance checklist

Work through this list on a real iPhone before a build goes to testers. Copy it into the
release pull request (or a note for the build) and tick each item; write down the
device, the iOS version, and anything that fails.

**Build:** version `____` (build `____`), commit `____`
**Device:** `____`, iOS `____`

How to install a Release build from Xcode: **Product** → **Scheme** → **Edit Scheme…**
→ **Run** → **Build Configuration: Release**, choose the iPhone as the destination, and
run. Set it back to Debug afterwards (the scheme is shared and committed). A TestFlight
build is installed from the TestFlight app.

## 1. Fresh installation

- [ ] Delete Kinetfold from the device, install the build, and open it. It starts on
      Today with an empty state, and there are no sample workouts or plans.
- [ ] Create a workout of each kind (running, cycling, strength, custom).
- [ ] Create a weekly plan and a two-week plan with two workouts on one day, a rest day,
      and a start time. The calendar shows them.
- [ ] Change one day by hand (move, reorder, skip, cancel, edit for this day).

## 2. Persistence after restarting

- [ ] Force-quit the app (swipe it away in the app switcher) and open it again. All
      workouts, plans, and changed days are there, in the same order.
- [ ] Restart the iPhone and open the app. Everything is still there.
- [ ] Edit a plan, cancel the edit, and restart the app. Nothing changed.

## 3. Updating an existing installation

- [ ] With data from section 1 on the device, install the new build over the previous
      one (from Xcode over the Xcode build, or the TestFlight build over the
      development build). Everything is still there.
- [ ] For a build that changes the schema or a payload format: install the previous
      TestFlight build, add data, then update to the new build from TestFlight. All
      data is there and still editable. (Not applicable to 0.1.0 (1).)

## 4. Day changes

- [ ] Leave the app open on Today across midnight (or set the device's date and time
      manually and return to the app). Today shows the new day, and yesterday's
      unfinished workouts show as missed.
- [ ] Change the device's time zone in Settings and return to the app. Scheduled days
      do not move.

## 5. Portrait and landscape

- [ ] Rotate to landscape on Today, the calendar (week and month), a plan, the plan
      editor, and a workout editor. Nothing is cut off, overlaps, or loses its scroll
      position or unsaved input.
- [ ] Rotate back to portrait with a sheet open (for example the plan editor). The
      sheet and its input stay.

## 6. Localization

- [ ] English: set the iPhone (or **Settings** → **Kinetfold** → **Language**) to English.
      No German text, no untranslated keys.
- [ ] German: the same in German. Dates, weekdays, times (24-hour), and units are
      German; no English text.
- [ ] A region with Sunday as the first day (United States) and one with Monday
      (Germany): the calendar's weeks start on the region's first day; existing plans
      keep their own week start.

## 7. Appearance and accessibility

- [ ] Light and dark mode on every tab and in the editors. Activity colors and status
      symbols stay readable.
- [ ] The largest accessibility text size (**Settings** → **Accessibility** →
      **Display & Text Size** → **Larger Text**). Every screen still works; text wraps
      instead of being cut off where it matters.
- [ ] VoiceOver: on Today, the calendar, and the plan editor, every control has a
      sensible label; moving, skipping, and cancelling work through the actions rotor
      without swipes.
- [ ] Reduce Motion and Bold Text on: nothing breaks.

## 8. Real-device behavior

- [ ] Launch time feels immediate; scrolling the calendar and a long plan is smooth.
- [ ] The Home Screen icon looks right in Default, Dark, and Tinted (long-press the
      Home Screen → **Edit** → **Customize**).
- [ ] The app works in Airplane Mode (it never uses the network).
- [ ] Low Power Mode and backgrounding for a few hours: the app returns to the right
      day and state.
- [ ] No crash reports for the build in TestFlight or **Settings** → **Privacy &
      Security** → **Analytics & Improvements** → **Analytics Data**.

## Result

- [ ] All items pass, or each failure has an issue and a decision to ship anyway.
