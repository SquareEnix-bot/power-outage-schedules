# Home-screen / Today View widget

WidgetKit extension `LutskOutagesWidget` for the **leftmost widgets screen**
(Today View — swipe right from the first Home Screen page).

## Add on Simulator / device

1. Run the Lutsk app once (so it writes a snapshot for your address).
2. Go to the Home Screen → swipe to the **Today View** (left of the first page).
3. Scroll to the bottom → **Edit** → **Add Widget** → **Луцьк — відключення**.
4. Or long-press Home Screen → **+** → search **Луцьк**.

## Data

App Group `group.ua.energy.volyn.lutskOutages` holds a JSON snapshot
(status, queue, countdown, intervals). The app refreshes it when the schedule
updates (~15 min / on open).

## Signing note

App Groups need an Apple Developer Team for physical devices. Simulator builds
with `--no-codesign` still compile the `.appex`; widget install on a signed
device requires enabling the App Group on the team portal.
