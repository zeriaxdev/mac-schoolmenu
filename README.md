# mac-schoolmenu

macOS menu-bar app for Finnish school and canteen lunch menus. Icon-only in the menu bar; click
for today and tomorrow inline, with the rest of the week in submenus.

No menu is bundled — the first launch opens the picker.

## Sources

- **Jamix** — searchable directory of every public Jamix kitchen and menu type. You can also paste
  a link straight from the Jamix web UI (`.../apps/menu/?anro=<customer>&k=<kitchen>&mt=<menuType>`).
- **wilma-foodmenu** — point it at any [wilma-foodmenu](https://github.com/zeriaxdev/wilma-foodmenu)
  instance (default `http://localhost:3000`) and pick from its `/menus` provider list. That covers
  every non-Jamix school that project supports.

Switch any time via **Vaihda ruokalista…** (⌘,). The choice is stored in `UserDefaults`.

## Build & run

```sh
./build.sh
open build/MacSchoolMenu.app
```

Add it to **System Settings → General → Login Items** to start it automatically.

## Check

```sh
./build/MacSchoolMenu.app/Contents/MacOS/MacSchoolMenu --selftest
```

## Notes

- Three Swift files, no dependencies, no package manager. Requires macOS 13+ and Xcode CLT.
- The menu is refetched when opened, cached for 30 minutes.
- Diet codes get a tooltip (`G` → gluteeniton) and portion size is shown in grams. Jamix's public
  API exposes no calorie data.
- UI strings are Finnish, matching the data.

## Licence

MIT
