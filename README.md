# Sidevaldi

A Windows theme and UI mod for Vivaldi Stable, tested on 8.3.4191.69. One customizable two-color gradient spans the address bar, vertical tabs and panel rail.

Sidevaldi takes inspiration from [VivArcDi](https://github.com/valsar6/VivArcDi) and focuses on the interface, without adding extra browser features.

![Vivaldi homepage with Sidevaldi’s left sidebar](docs/screenshots/left-sidebar.png)

[Install](#install-or-remove) · [Collapse the sidebar](#collapse-the-sidebar) · [Customize the gradient](#two-color-gradient) · [Update](#updating)

## Collapse the sidebar

Click **Collapse tab sidebar** at the bottom right of the tab bar to switch to a 42 px strip of favicons. Hover over a favicon to see the tab title. Click **Expand tab sidebar** at the bottom to restore your previous width. Sidevaldi remembers your choice across restarts and when you switch sides.

![Vivaldi homepage with the collapsed sidebar, six pinned tabs above the divider and four controls at the bottom](docs/screenshots/collapsed-sidebar.png)

Grouped pins stay at the top in their original order. They scroll sideways in a single row when expanded and vertically in a single column when collapsed. The column uses up to 45% of the tab area so regular tabs stay within reach. Use the mouse wheel over the pins to scroll them.

The four 28 px buttons change layout with the sidebar.

| Expanded, left to right | Collapsed, top to bottom |
| --- | --- |
| Workspaces → Tabs (↓) → New Tab (+) → Collapse at the right edge | New Tab (+) → Tabs (↓) → Workspaces → Expand |

## Switch sidebar sides

Choose **Settings → Tabs → Tab Bar Position → Left** or **Right**. The layout switches immediately.

![Vivaldi Tabs settings showing the Left and Right tab bar positions](docs/screenshots/settings-tab-position.png)

![Vivaldi homepage with Sidevaldi’s right sidebar, the panel hidden and the lower left corner flush](docs/screenshots/right-sidebar.png)

- Six grouped pins fit at the default width with 4 px gaps. Inactive pins are transparent with a thin outline that brightens on hover. Turning off the pinned group keeps Vivaldi’s vertical pins above the regular list.
- Regular tabs appear in reverse order with 1 px gaps and 14 px favicons. Expanded tabs have 24 px pills and 12 px titles. Collapsed tabs have 26 px pills. Accordion stacks move together and retain their internal order.
- To close several regular tabs with the sidebar expanded, keep the pointer over **×** and click again as each new tab moves into place.
- Drop a link on the highlighted center of a regular tab to open it there. Drag between tabs, above the newest tab or below the oldest tab to see a line where the new tab will appear.
- Back, Forward and Reload sit immediately before the centered address field. A second New Tab button sits immediately after it.

The installer sets a 224 px tab bar and enables Vivaldi’s compact spacing, which also affects other toolbars. Drag the inner edge of the expanded tab bar to resize it. The minimum expanded width is 136 px so all four buttons fit. You can change the spacing in **Settings → Appearance**.

The panel rail keeps its own position. Press **F4** to toggle it. The page has rounded top corners and a thin line along the top toolbar. Each side gets a line and a rounded bottom corner only when tabs or a visible panel sit beside it. The bottom edge stays flush.

| Tab bar | Panel hidden | Panel on the left | Panel on the right |
| --- | --- | --- | --- |
| Left | Bottom right square | Bottom right square | All corners rounded |
| Right | Bottom left square | All corners rounded | Bottom left square |

## Two-color gradient

Select **Sidevaldi** in **Settings → Themes**, then open **Editor → Colors**. Both colors update live.

- **Accent** starts at the top corner above the tabs. It follows the sidebar when you switch sides.
- **Background** sets the opposite corner and the background of menus and panels.
- To change the end color independently, open **Editor → Background → Type → Color → Custom Color**. This window color overrides **Background** for the gradient. Choose **No color** to use **Background** again.
- For a flat window, set both ends to the same color. For exact colors, leave **Limit Accent Color Saturation** at **100%** and turn off **Prefer System Color** and **Get Accent Color from Webpage**.

![Sidevaldi theme editor with Background and Accent pickers](docs/screenshots/settings-theme-colors.png)

The default gradient runs from slate `#2c323d` to charcoal `#1f2126`. The two colors blend directly in Oklab without adding black. For the ocean-to-indigo look below, set **Accent** to `#1c3e47` and **Background** to `#2a243e`.

![Vivaldi homepage framed by Sidevaldi’s custom teal-to-indigo gradient](docs/screenshots/custom-gradient.png)

## Install or remove

Download the latest `sidevaldi-v*.zip` from [Releases](https://github.com/Aexylus/sidevaldi/releases/latest) and extract it to a permanent location. Alternatively, run `git clone https://github.com/Aexylus/sidevaldi.git`.

Exit Vivaldi completely. Open Windows PowerShell 5.1 (`powershell`, built into Windows) or PowerShell 7+ (`pwsh`) in the extracted or cloned `sidevaldi` folder containing `install.ps1`.

**Install**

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

- `theme/sidevaldi-theme.json` supplies the editable preset.
- `css/sidevaldi.css` styles the frame, tabs and native controls. The address stays centered while you edit. Click the unfocused address field or press **Ctrl+L** or **F8** to select the full URL. Click again to place the caret, or drag to select part of the URL.
- `js/sidevaldi-reverse-tabs.js` reverses regular rows visually and maps link drops to native tab positions. Pinned tabs stay first in both layouts. Accordion stacks move as groups. Vivaldi controls tab reordering, keyboard navigation and second-level stacks.
- `install.ps1` enables CSS mods, sets the CSS folder and selects Status Info Overlay. It enables **Show Full Address** and **Select Address on Activation** in Vivaldi. Tabs default to the left unless already on the right. Panel preferences stay untouched. To add the VPN button back, use Vivaldi’s toolbar editor.
- `uninstall.ps1` removes the marked script and added preset, restores the CSS flag and restores settings that still match the installed values. Original window files and the settings record are kept under `User Data\Sidevaldi` during installation. Window backups remain after removal.

## Updating

After a **Vivaldi update**, exit Vivaldi completely and rerun `.\install.ps1` to patch the new version’s `window.html` and install the tab script.

For a **Sidevaldi update**, close Vivaldi and download the latest `sidevaldi-v*.zip` from [Releases](https://github.com/Aexylus/sidevaldi/releases/latest). Extract it and copy the contents of its `sidevaldi` folder over your existing installation folder. If you cloned the repository, run `git pull` instead. Rerun `.\install.ps1` with the same installation or profile options you supplied originally.

Reinstalling reapplies the layout and selects Sidevaldi again. It keeps right-side tabs and your preset edits. If **Accent** and **Background** still match the old defaults (`#667eaa` and `#202124`), the installer updates both and raises the old 75% saturation limit to 100%. Changing either color protects the pair. A custom window color stays in place.

To discard **all edits to the Sidevaldi preset** and restore the bundled theme, run the installer with `-ResetTheme`.

```powershell
.\install.ps1 -ResetTheme
```

The script loads at the application level. The CSS directory, preset, layout and settings backup are specific to the selected profile. Profiles sharing one User Data directory retain the shared script and CSS flag until the last Sidevaldi profile is uninstalled.

## License

Sidevaldi is available under the [MIT License](LICENSE).
