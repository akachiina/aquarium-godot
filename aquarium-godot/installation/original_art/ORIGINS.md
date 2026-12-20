# Original installer assets

The installer uses the following assets from the original AQUARIUM game to reproduce its visual style.

All original game assets belong to their respective copyright holders, COVER Corp. and ENTERGRAM. They are not covered by this project's MIT license.

| File | Source (in the installed game) | Editing | Purpose | Bytes |
|---|---|---|---|---|
| `logo.png` | `system/title_logo.png` | cropped to its opaque box | Mark on the welcome screen | 81084 |
| `lang.png` | `system/lang.png` | unchanged | Language pills (chosen / other), as CONFIG draws them | 10799 |
| `bullet.png` | `system-en/configmenu01.png` | the anchor bullet of the CONFIG headings, cropped | Section headings | 986 |
| `pill_big.png` | `system/checkwindowbutton.png` | grey and pink YES pills, labels painted out, stacked | Main action (Install), normal and focus | 2088 |
| `pill_action.png` | `system-en/configtabbarbutton.png` | white and pink "Restore default settings" pills, labels painted out, stacked | Actions (Choose folder, Cancel, Skip), normal and focus | 937 |
| `pill_system.png` | `system/systembarbutton.png` | the EXIT tab, as it is (its label is in the art) | EXIT on the system bar | 989 |
| `field.png` | `system-en/configmenubutton.png` | the text field frame, cropped | Game folder field | 1317 |
| `checkbox.png` | `system/checkwindowbutton.png` | the two check boxes, side by side | Welcome scene option | 628 |
| `checkwindow.png` | `system-en/checkwindow01.png` | message and option text painted out | Confirmation and error window | 5887 |
| `cursor.ogg` | `system/systemse_cursor.ogg` | unchanged | Cursor move sound | 7919 |
| `select.ogg` | `system/systemse_select.ogg` | unchanged | Selection sound | 11562 |
| `cancel.ogg` | `system/systemse_cancel.ogg` | unchanged | Cancel sound | 14222 |

## MOD MENU reuse

The MOD MENU reuses the existing `bullet.png`, `pill_big.png` and
`pill_action.png` adapters for section headings and controls. It also uses
the existing procedural INSTALL MENU background and uses licensed display
fonts documented in [fonts/LICENSES.md](../fonts/LICENSES.md). This adds no
new original game files or derivative bitmaps. The TITLE still reads its
logo and original button atlases from the user's installed game; MOD is a
new dynamic label, not a relabelled or redistributed atlas page. Optional
mod icons come from each mod package, not from the game.

### MOD label on TITLE

`mod_title_off.png` and `mod_title_on.png` are new artwork, not crops or
retouched copies of game files. The PC installation's `system/title_button.spm`
and `system/titlebutton_off.png` / `system/titlebutton_on.png` were measured
for placement, alpha falloff, the two lines of text and the pink/blue colours.
The new plates use the already licensed Fredoka and Gen Jyuu Gothic families,
a white antialiased rim and a blurred halo; they are reproducible with
`python3 tools/make_mod_title_art.py` (Pillow). The same TITLE sprite slide,
quantized white hover pulse and native system sounds apply. In the visible
layout the original sprites are only translated vertically; hiding MOD
restores the original bounds and focus order.
