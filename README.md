# Sidevaldi

A charcoal Windows theme and UI mod for Vivaldi Stable, tested on 8.3.4191.69. One gradient spans the address bar, vertical tabs and native panel rail.

## Switch sidebar sides

Choose **Settings → Tabs → Tab Bar Position → Left** or **Right**. The layout switches immediately.

- Grouped pins stay in one row at the top, in Vivaldi’s original order. Six fit at the default width. Use the mouse wheel over the pins or scroll sideways to reach the rest. Turning off the pinned group keeps Vivaldi’s vertical pins above the regular list.
- Regular tabs appear in reverse order with 24 px pills, 1 px gaps, 12 px titles and 14 px favicons. Accordion stacks move together and retain their internal order.
- The bottom row has three 28 px buttons, **Workspaces → Tabs (down arrow) → New Tab (+)**. Back, Forward and Reload sit immediately before the centered address field. A second New Tab button sits immediately after it.

The installer sets a 224 px tab bar and enables Vivaldi’s compact spacing, which also affects other toolbars. Drag the inner edge of the tab bar to resize it. You can change the spacing in **Settings → Appearance**.

The panel rail keeps its own position. Press **F4** to toggle it. The page stays flush with the window and has a thin inset outline. Both top corners are always rounded in the normal browser layout.

| Tab bar | Panel hidden or on the left | Panel on the right |
| --- | --- | --- |
| Left | All corners except bottom right | All four corners |
| Right | All four corners | All corners except bottom left |

## Change the gradient

Select **Sidevaldi** in **Settings → Themes**, then open **Editor**.

- In **Colors**, set **Background** for the base and **Accent** for the glow above the tabs. The glow follows the sidebar and fades diagonally toward a slightly deeper shade. **Foreground** affects text and the brightness of the glow. **Highlight** affects focus.
- For a separate window color, open **Background → Type → Color → Custom Color**. This is the Window color in the theme data. It takes precedence over the base color. Choose **No color** to follow the base again.
- Changes apply live. The preset starts with no window override, no background image and no page-derived accent. Switching themes also updates the gradient while the layout stays in place.

## Install or remove

Exit Vivaldi completely. Open Windows PowerShell 5.1 (`powershell`, built into Windows) or PowerShell 7+ (`pwsh`) in this folder.

**Install or refresh after a Vivaldi update**

```powershell
.\install.ps1
```

**Uninstall**

```powershell
.\uninstall.ps1
```

If Windows PowerShell blocks scripts, you can run a trusted local copy with `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1`. For removal, substitute `.\uninstall.ps1`. This applies only to that process.

Both scripts check Windows uninstall entries and App Paths for the current user and machine, then the standard Local AppData and Program Files locations, then PATH. If several installations exist, the script lists them and asks you to select one. Use the same options for install and removal.

| Option | Value |
| --- | --- |
| `-VivaldiPath` | Installation root, Application directory, or full path to vivaldi.exe |
| `-Application` | Application directory, as an alternative to `-VivaldiPath` |
| `-UserData` | Directory containing Local State and the profile folders. Overrides automatic detection. |
| `-Profile` | Existing profile folder name, such as `Default` (the default) or `Profile 1`. Open the profile once before installing. |

For standalone installs, a sibling `User Data` folder or a `stp.viv` marker in the installation root or Application folder selects the installation’s own `User Data`. Otherwise the scripts use `%LOCALAPPDATA%\Vivaldi\User Data`.

```powershell
.\install.ps1 -VivaldiPath 'D:\Apps\Vivaldi' -Profile 'Profile 1'
.\uninstall.ps1 -VivaldiPath 'D:\Apps\Vivaldi' -Profile 'Profile 1'
.\install.ps1 -Application 'D:\Apps\Vivaldi\Application' -UserData 'E:\Browser Data'
```

Keep this folder in place because Vivaldi reads the CSS directly from it. The scripts need write access to the selected application and data directories.

- `theme/sidevaldi-theme.json` supplies the editable preset. Reinstalling keeps edits to that preset and selects it again.
- `css/sidevaldi.css` styles the frame, tabs and native controls. Focus the address field to see and edit the full URL.
- `js/sidevaldi-reverse-tabs.js` mirrors regular rows visually. Pinned tabs stay first in both layouts. Accordion stacks move as groups. Vivaldi controls dragging, tab indices, keyboard navigation and second-level stacks.
- `install.ps1` enables CSS mods, sets the CSS folder and selects Status Info Overlay. Tabs default to the left unless already on the right. Panel preferences stay untouched. To add the VPN button back, use Vivaldi’s toolbar editor.
- `uninstall.ps1` removes the marked script and added preset, restores the CSS flag and restores settings that still match the installed values. Original window files and the settings record are kept under `User Data\Sidevaldi` during installation. Window backups remain after removal.

Vivaldi updates can replace the version-specific `window.html` and script. The script loads at the application level. The CSS directory, preset, layout and settings backup are specific to the selected profile. Profiles sharing one User Data directory retain the shared script and CSS flag until the last Sidevaldi profile is uninstalled.
