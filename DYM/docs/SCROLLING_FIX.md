# Scrolling audit and patch (DYM 0.3.0 source)

## What was already scrollable

- Creator and Levels pages use `DUI.scroll_page()`.
- Settings and New Level use `DUI.scroll_page()` with safe-area offsets.
- Long dialogs use `DUI.modal()`, which contains a `SwipeScroll`.
- The Visual Editor property sheet uses `SwipeScroll`.

## Changes in this patch

1. `SwipeScroll` now explicitly enables vertical auto-scrolling, disables horizontal scrolling,
   follows keyboard focus, clips its content, and uses a smaller touch deadzone. It continues to
   pass touch input through descendant controls and watches for controls added dynamically.
2. `DUI.scroll_page()` and `DUI.modal()` explicitly expand their scroll container to the available
   area rather than relying on implicit container sizing.
3. Online now uses a scroll container around its centered placeholder, so it remains accessible on
   short displays and with longer translations.
4. The Notes editor toolbar has its own bounded scroll area on narrow phones. The timeline and
   transport stay separate, so a vertical swipe over toolbar controls can scroll the toolbar without
   turning timeline note dragging into page scrolling.

## Manual Android checks still required

- Swipe Settings starting on a switch, option card, label, and slider. A vertical swipe should scroll;
  tapping and changing the controls should still work.
- Swipe the New Level page and the Levels list from text and card surfaces.
- Open long dialogs (level information, delete confirmation, sync, and editor guide) and scroll them.
- In the Visual Editor, scroll a long property sheet and verify sliders and text fields still work.
- On a narrow display, scroll the Notes editor toolbar. Confirm that note placement / dragging on the
  timeline is unchanged.
- Verify the Online placeholder remains centered when it fits and scrollable when it does not.

This patch is source-only. Godot parsing, Android touch behavior, and APK export were not run here.
