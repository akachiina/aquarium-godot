# Composing story edits (API 0.6 and 0.7)

A normal GDScript mod can register story edits during `activate(api)`. This
does not replace a chapter on disk. The title's original story and saves are
separate from the composed campaign launched in MOD MENU. A modified
EXTRA can also be launched there when a package edits the EXTRA entry
and it is unlocked in the original game. Use
`register_campaign` for a wholly independent campaign.

## Authoring operations

`api.register_story_operation(local_id: String, spec: Dictionary) -> bool`
registers a proposed edit, not a guarantee that the combination can run.
Always check its result. Local IDs are lowercase ASCII identifiers; the
operation's public ID is `manifest.id/local_id`. Keep this ID stable.
Use the SDK anchor tool on a local installation to find canonical stock
beat IDs. Use JP numeric beat IDs for stock line anchors; the known JP/EN
line alignment is applied for English. Native choice IDs and authored
operation IDs are taken as written. Both base graphs are validated. Do not copy the original dialogue, chapter or art into your mod.

Every edit names a `chapter`. Except for `replace_scene`, give an `anchor`
beat in that chapter. Destinations are beat IDs, not array indices in a JP
or EN import. An optional `title` names the operation for players. In the
following table, `nodes` uses the same authored-node data as campaigns;
its internal edges use **zero-based indices in that body**, while node
`id` values identify persistent beats. An authored node can subsequently
be referenced by `author.mod/operation:0010` (node ID 10).

| `kind` | Operands and effect |
|---|---|
| `insert_before` | `nodes`; incoming edges enter the body before the anchor. A `return` resumes at the anchor. |
| `insert_after` | `nodes`; requires one outgoing successor. A `return` resumes the continuation, including compatible later insertions. |
| `append_choice` | `caption`, `resume_option` (zero-based **original** choice slot), `nodes`. Adds an option; after the detour, `return` takes the designated stock edge. |
| `replace_choice` | `options: [{text, target}, …]`; replace an existing choice's option list with 2–8 valid destinations. |
| `remove_choice` | `target`; remove the entire choice prompt, continuing at the specified beat. To remove one answer rather than the prompt, supply the desired list with `replace_choice`. |
| `redirect` | `target`; redirect a line/pass successor, a choice edge (zero-based `option`), or a branch edge (`edge: "yes"` or `"no"`). |
| `condition` | After a line/pass, or to replace a named conditional gate, specify `yes` and `no` destinations. Test a previously selected `choice` beat and `option`, **or** compare the mod's state `key` with `value`. |
| `replace_scene` | `nodes`; replace an entire chapter. Use for genuinely structural replacements, not for inserting one choice. A transfer names a chapter available in the composition’s source campaign; both native languages are checked. |

An edit may give `requires: ["other.mod/op"]` for another operation. A
foreign operation also needs its owner in your manifest dependencies.
Requiring an operation is stronger than requesting package order: removing
that operation invalidates the dependent composition. Use plain data in a
specification, not callbacks; mods remain ordinary GDScript and can use
Godot APIs outside the graph compiler. These edits check graph structure,
not the literary consistency of independently authored stories.

## Ordering and resolving conflicts

List mandatory packages in `dependencies` with `id`, inclusive
`min_version` and optional exclusive `before_version`. `load_before` and
`load_after` are arrays of package IDs: they add edges **when present**;
they do not install or require the target. Ready packages are ordered by
higher integer `priority` (−1000…1000), then ascending ID. A cycle cannot
be resolved by priority. Load order orders compatible additions; it never
grants a destructive edit authority over another.

The compiler validates targets, required operations, reachable authored
nodes and changed edges, not just duplicate names. A redirect that makes
another edit unreachable can therefore block an otherwise disjoint pair.
This is intentionally conservative: the API does not attempt to merge
overlapping writes to a choice just because the authors describe them as
compatible. Presentation-only mods and language overlays do not claim a
structural edit.

For incompatible edits the player may select one candidate, keep the
original there, turn off an individual operation or disable a mod. A
choice suppresses directly competing operations; it keeps edits that
are still mutually compatible. A separate remaining conflict blocks play.
The selected composition must still pass dependency and graph validation.
User choices persist with an operation fingerprint. Replacing a
participant with a structurally changed operation requires revalidation;
a choice is not bound merely to an old display title.

A third-party compatibility mod declares both authors as dependencies and
registers a resolution in its own entry script:

```gdscript
func activate(api) -> bool:
    return api.register_story_resolution("shared_route", [
        "org.example.observer/route", "org.example.navigator/route"
    ], "org.example.navigator/route")
```

A resolution selects a full candidate ID or `"vanilla"` for this **exact
set** of candidates. A newly conflicting participant is not silently
covered by the old patch. Multiple patches prescribing different outcomes
do not pick a winner through load order. A player's explicit, still-valid
choice takes precedence. Patches may also register ordinary operations
and dependencies; there is no privileged compatibility-loader API.
The STORY panel lists compatible packages as explicit selectable patches,
including when several patches disagree. An explicit patch choice records
its outcome as well as the conflict fingerprint. If either changes, the
stored choice cannot silently select a different route.

Optional art replacements may use
`api.register_visual_override(id, relative_png, priority)`. Higher
priority wins; ready ties use the resolved load order. An invalid offer
falls through to the next one. A skin already provided by the selected
interface locale or a legacy override is left in place. Losing optional
art proposals never abort a package or determine narrative authority.

## Translating composed content

A translation mod can register synthetic or translated story strings with
`register_locale` without shipping either story mod's assets. Its key for
an appended option is `author.mod/operation:option`; replacement lists use
`:option.1`, `:option.2`, etc., numbered from **one** within that author's
list, not its position after composition. Authored lines use
`author.mod/operation:NNNN`; authored choices use `:NNNN.1`, `:NNNN.2`,
etc. Missing keys retain the author's fallback. A catalog translates one
locale as a unit; this does not merge two registrations of the same locale.

## Saves and examples

Changes affecting the effective campaign structure can prevent
restoration. Do not force-load or overwrite a protected save: reinstall
the required packages, re-enable them and restore the same effective
composition. Cosmetic text alone is not a structural change. Indices in a compiled
array are not save identity: effective edges refer to stable beat IDs.
An order change that leaves the graph identical does not invalidate it. Do not
reuse a public operation or authored beat ID for unrelated content.
The save system's independent migration and state rules are documented
in [mod-save-compatibility.md](mod-save-compatibility.md).

Use the [SDK starter](../tools/mod_sdk/README.md) to author each
contribution in a separate namespace and verify it in a disposable profile.

### Targeting a published independent campaign (API 0.7)

A campaign author publishes a stable campaign ID, chapter keys and numbered beat
IDs. A different package must declare the provider in its manifest dependencies
(with a supported version range). Optional load-order hints alone are not
dependencies. Do not copy the campaign graph, patch its private script or rely on
a chapter's array offsets.

Call `register_story_operation` with the usual operation and add
`"campaign": "org.example.observer/voyage"`. Within that scope, `chapter: "deck"`
and `anchor: "deck:0001"` identify the authored choice; targets such as
`deck:0003` refer to authored beats in the same campaign. An operation on an
original chapter omits the campaign field. The new field does not redirect
START or replace the unmodified independent campaign.

If two authors replace this choice and also an original-story choice,
resolve the two conflicts separately. The public API exposes `story_campaign_ids(provider)`,
`story_campaign_info(campaign)` (title, entry, chapter keys) and
`story_anchor_ids(campaign, chapter)`. These return identifiers or display
metadata, not the provider's mutable graph. A short and fully-qualified
anchor have the same conflict identity. An unrelated campaign never inherits
a conflict or resolution from this campaign.
A package must not guess unpublished anchors or silently fall back to stock
when its authored destination is unavailable.

In the STORY tab, select the campaign before choosing its base or expanded
start. Separate Continue buttons pick the newest manual, Auto or Quick
record for the corresponding campaign-base or expansion. It does not silently fall back to a
different campaign or an older record if the newest one is unavailable.
Use a dated Load row to pick an older record explicitly. Protected records
remain visible; reinstall compatible dependencies to restore them, including
their saved story language. Suspend remains part of the app's resume flow.
