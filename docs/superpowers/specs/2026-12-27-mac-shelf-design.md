# Mac shelf: a new look for the iPhone and iPad app

Approved 2026-12-27.

## Intent

The app should open on a shelf of your Macs instead of a list of windows: glass cards on a blue
wave background, and a card that grows into that Mac's panel when tapped. The reference is a
screen recording of a Screens-like app.

## Goals

- **Shelf.** The app opens on "My Macs", a grid of the paired Macs. Each card has a drawing of the
  Mac, its name, its route and a ⋯ menu with Forget. Settings (⚙) is top left, pairing (+) top right.
- **Panel.** Tapping a card grows it into a sheet and starts connecting in the background. Rows:
  Whole Screen, Windows, Apps. Below them the route: Automatic, Local, Tailscale.
- **Windows.** The existing overview (thumbnails, search) on the new background with glass cards.
- **Route.** Automatic keeps today's order (local network first, then Tailscale). Local and
  Tailscale use only those addresses. The choice is remembered per Mac.
- **Mac model.** The Mac reports its hardware model so the right drawing is shown (MacBook, mini,
  Studio, iMac). A Mac that doesn't report one gets a generic drawing.
- Light and dark mode. Liquid Glass on iOS 26 and later, material on iOS 18.

## Non-goals

- SSH, Tern, OMP, or any terminal.
- A tab bar.
- Changes to the stream screen, or to how Remote Code looks.
- Apple's product images: the background and the Macs are drawn in code.

## Constraints

- iOS 18 deployment target; Swift 6 strict concurrency.
- The protocol change is optional in both directions: old and new versions keep working together.
- `DisplayRootView` and `DisplayStyle.standard` stay as Remote Code uses them.
- Every new string is translated into the nine languages in `scripts/l10n`.
- The demo Mac still works, and onboarding still shows when no Mac is paired.

## Approaches

1. **Shelf and panel (chosen).** The full idea of the reference. Someone with a single Mac needs
   two more taps to reach their windows; accepted, because the shelf is what makes the design.
2. **Open on the last Mac, shelf behind a back button.** Fewer taps, but the shelf is rarely seen.
3. **New colours and cards only.** Smallest change, without the shelf or the panel.

## Left to the builder

Exact colours, card proportions, the drawings, and how the panel's rows lead to the overview.
