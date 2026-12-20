# Campaign save compatibility

A campaign save records the owning mod and campaign ID plus a format-2 replay
revision. The revision covers the compiled graph: chapter entrypoints, node IDs
and order, choice edges and order, transfers, conditions, insertion anchors and
the compiled presentation cues. Keep IDs and option order stable if releasing a
copy update. A change to the graph or its cues requires an incompatible
revision even if the player has not visited the changed path.

Dialogue, speaker display labels, option labels and translations can change
without invalidating a format-2 save. The restored backlog and reconstructed
save card use the current copy. This does not mean that every potentially
compatible graph refactor is accepted: changes to structure are deliberately
conservative, and actual replay still validates the saved beat and answers. Variants fingerprint the mod's
recipes, not every original chapter; their original anchors are also checked
against the installed game before replay.

Older preview 0.2/0.3 saves did not record a replay revision. They are accepted
only if their exact legacy fingerprint still matches the installed campaign.
To upgrade an older save before installing a copy update, load it with its
matching mod version and save again. The game never upgrades or rewrites slots
just by inspecting them.

If the campaign is missing, its metadata is malformed, or its revision no
longer matches, the port refuses restoration without partially applying the
snapshot. Incompatible slots stay protected. Original campaigns still write
the vanilla snapshot format. A translation of the original story remains
optional and can fall back to the original Japanese with the same graph.

### Named campaign state

Campaign and inserted-graph nodes may store private, per-playthrough variables.
`set_state` takes `key`, `value` and `next`; `if_state` takes `key`,
`value`, `yes` and `no`. Keys are lowercase ASCII identifiers (up to 64
characters). Values are Boolean, integer or string (up to 256 characters).
An unset key is distinct from false and zero. Tests use exact type and value.
For example, `{"id":17,"type":"set_state","key":"token","value":true,"next":2}`
can precede `{"id":18,"type":"if_state","key":"token","value":true,"yes":3,"no":4}`.
Edges are zero-based array indices, not the stable numeric node IDs.

The runner commits assignments along the chosen path. Previewing another
choice cannot change them. A backlog jump restores the state of the target;
restoring a save reconstructs its variables from chapter and choice history
and rejects mismatches before changing the live runner. State belongs to this
campaign run; it is not global mod settings or a facility for storing arbitrary
Godot objects. Changing the state program changes the replay revision.

### Storage paths

The same requirement guard applies to manual slots, the Quick/Auto banks and
Suspend. Inaccessible slots keep their positions during bank rotation. An
existing unreadable Suspend is neither overwritten nor silently skipped in
favour of Autoload. A failed resume leaves its bytes in place; a successful
resume only consumes the snapshot it actually loaded. A campaign may start
on a choice and save there before the first line of dialogue.


### Campaign expansions (0.7 candidate)

A base campaign and its effective expansion are separate launch and resume
targets. Expanded saves use a stable namespace derived from the source
campaign ID, with a revision incorporating the provider's structural
contract and the effective extension graph. Cosmetic edits preserve that
revision. Removing or changing required content leaves the save visible and
protected; restore the matching packages and resolution before loading.
No partial migration to the base campaign is attempted. Existing 0.6
compositions keep their namespace and fingerprint algorithm.

A STORY decision is preflighted before publishing it. The preference is
written atomically before the new graph is available to playback, previews
or save cards. If the write fails, the previous published graph stays
available. Continue chooses the newest record of that scope; it won't
silently pick a different or older record when the newest is protected.
Use the dated load list to choose an older compatible record explicitly.
