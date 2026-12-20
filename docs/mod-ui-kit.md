# Mod settings UI (experimental)

Use the factory returned by `api.ui()` inside a mod-owned settings panel. A
factory creates nodes; it does not install overlays or take over TITLE,
navigation or the vanilla notification system. Add each node to the panel
once. Freeing the panel releases its controls and timers.

```gdscript
var ui = api.ui()
var status = ui.make_notice()
panel.add_child(status)
panel.add_child(ui.make_footer_action("Check", func():
    ui.show_notice(status, "Settings checked", 2.0)))
```

The footer action uses the manager's CONFIG-style footer, activation sound
and normal Godot button navigation. Translate captions before passing them
to the kit. For live locale changes, use `set_caption`. The caller sets
focus neighbours and layout where automatic container navigation is not
sufficient.

A notice is a nonmodal inline label: it wraps to the available width,
doesn't receive pointer events and won't take focus. After parenting, call
`show_notice(label, text, seconds)`; zero duration keeps the message,
replacing it cancels its old timeout, and `dismiss_notice(label)` hides it
immediately. These operations return false for an unsuitable notice or
duration. This is local feedback, not a global announcement or a substitute
for a confirmation when user data is at risk.

Use `make_confirmation(title, caption, accepted, canceled)` for a decision.
Parent the returned Godot ConfirmationDialog, localize its OK and Cancel
buttons when needed and open it with `popup_centered()`. It initially
focuses Cancel. The caller decides whether to reuse or free the dialog.
