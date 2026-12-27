# Live shelf

Asked for on 2026-12-27, after a "Connections" dashboard for the Mac: build what fits.

- **Live cards.** Each card says whether the Mac can be reached, by which way and how fast
  ("Local · 4 ms"); otherwise when it was last seen. Checked when the shelf appears and once a
  minute while it shows, by opening and closing a TCP connection. Nothing is sent.
- **About the Mac.** Size and year, battery, free disk space. Known from the last connection; the
  battery is hidden after an hour, when it no longer says anything. Needs the new Mac app.
- **Quick actions.** Lock Screen and Sleep, each after a question, because neither can be undone from
  here. The Mac lists the actions it takes in `status.actions`: older Macs end a connection on a
  message they don't know.
- **Connection info** over a stream: way, delay, data rate with a graph, frames per second, size.
- **Themes:** Sky, Dusk, Forest, Graphite.
- **The Mac's own viewer window** gets the same shelf instead of a sidebar.

Not built: waking a Mac (iOS needs a multicast entitlement from Apple, and it doesn't work through
Tailscale), devices other than Macs, anything unrelated to using a Mac.
