# 198. Show tooltips that Roga draws, in its ink

Accepted on 2026-12-17.

## Context

Roga's tooltips were the system's: about 200 of them, from SwiftUI's `help` and AppKit's `toolTip`. They wait about a second before they show, they're small and pale in a window full of gray, and each is one plain string. So about 20 write a shortcut into their words in parentheses, as in `Stage All (⌘ S)`, and several run over more than one line, with nothing to tell the first line from the rest.

The system's tooltips can't be changed much. AppKit shows them through a private class, which SwiftUI's `help` uses too, so changing how they look or how long they wait would mean patching that class. That could break with any version of macOS, and it would still get only a string, with no frame for the view and no styling. The `NSInitialToolTipDelay` default shortens the wait and changes nothing else.

## Decision

**Roga draws its own tooltips**, from a module of its own, `TooltipUI`, and moves its views to them one part of the window at a time, starting with the title row.

**A tooltip is in the ink of a dialog's main button**: near-black (`#1A1A1A`) with white words in light mode, and near-white (`#ECECEC`) with near-black words in dark mode, so that it stands out from the grays around it in either. Its words are regular 12-point. A shortcut after the title is at 60% of the words' color, and lines under the title at 78%, so that the title leads without being heavier, and bold words in it still stand out. It has a 7-point radius, the radius of the 26-point buttons, which are the controls nearest its height. There are 5 points of padding above the words, 6 below and 8 at the sides. Words wrap at 280 points, and a short tooltip is only as wide as its words. Its shadow is black at 20%, with a 3-point blur, 1.5 points down.

**It goes 6 points under the view it explains, lined up with the view's leading edge**, so that it covers none of the view, and the pointer, which points up and to the left, covers none of it. A view can ask for another side, over it, left of it or right of it, and to be centered on that side rather than lined up with its start. Beside a view, its start is the view's top. Without room on the side it asks for, it goes on the opposite one, and it stays 4 points inside the screen's edges.

**It shows sooner and goes at once.** The pointer rests on a view for 0.4 seconds before its tooltip shows. While one shows, or within half a second of one going, the next view's tooltip shows at once, so that moving along a row of buttons reads each one without waiting again. A tooltip that waited fades in over 0.12 seconds, and one that shows at once doesn't fade, nor does any under Reduce Motion. It goes at once when the pointer leaves, as a system tooltip does. A press, a key or a scroll takes it away until the pointer leaves the view, and so does Roga going to the background. Nothing shows while a mouse button is down or Roga isn't in front.

**What a tooltip says** is a `Tooltip`: a title, a shortcut and lines under it. Its text shows as it's written. Markdown, for **bold** words, is read only from a tooltip made with `Tooltip(markdown:)`, because branch names and paths often have underscores and asterisks in them. A `help` string can move over as it is: its first line is the title and the rest are the lines under it.

**VoiceOver reads the same words**, as the view's help. `View.tooltip` sets them with `accessibilityHint`, which macOS gives as a view's help just as it does `help`. A hint the view sets after the tooltip wins, as it won over `help`, so views that say what they do with a hint of their own still do. The words are worked out as the view's body is, as `help`'s were, since VoiceOver needs them before the pointer arrives.

## How it works

- `TooltipController` shows one tooltip at a time in one borderless window, made the first time a tooltip shows and kept for the next. The window is a child of the view's window, so it moves with it and sits above a card or a sheet the view is on, and it ignores the mouse, so that it can't take the pointer from the view.
- `View.tooltip(_:edge:alignment:)` costs one hover handler on the view, as `help` costs a tooltip area. SwiftUI tracks every hover handler in a window through one tracking area on its hosting view, whether 10 views have one or 200, so the modifier adds no AppKit views at rest. Only while the pointer is over the view does a small AppKit view sit behind it, to say where the view is on the screen as the tooltip shows. If the view's words change while its tooltip shows, the tooltip takes the new words.
- `TooltipPlacement` says where it goes: a `TooltipEdge`, which is `.bottom` unless the view asks for `.top`, `.leading` or `.trailing`, and a `TooltipAlignment`, which is `.start` unless the view asks for `.center`.
- `TooltipArea` does the same for an AppKit view, for all of it or for the part under the pointer, such as a badge that a row draws rather than having a view for it.
- The controller watches for presses, keys and scrolls only while a tooltip waits or shows. Its timer runs in the run loop's common modes, so it fires while a menu or a drag holds the main thread.

## Consequences

- The title row uses Roga's tooltips: the repository's name, the agents' counts, the branch's name, Fetch, the pull and push counts, the operation log, New Branch, the words that offer to undo, and the control for unfinished work, as well as Back and the other buttons on the card that checks out a branch. Their words haven't changed.
- The choices in the push menu keep `help`, because macOS shows a menu item's tooltip itself. Menus, Roga's own `RefMenu` rows included, are left for later: a tooltip there needs a window above the menu's.
- Every other view keeps the system's tooltip until its part of the window moves over, so for a while Roga has both.
- Later steps: give the shortcuts written into words a `Tooltip.shortcut`, so that they show dimmer after the title, and move the diff's hunk buttons, the conflict bar and history's drawn badges and shield to `TooltipArea`.
