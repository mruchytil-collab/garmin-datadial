# Data and Liturgy Dial — data-dense Garmin watch face

![Data and Liturgy Dial on a fēnix 6 Pro (simulator)](docs/screenshot-fenix6pro.png)

Layout modeled on the "Data Lover" face from the Connect IQ store. Original code and icons.

```
        ╭──── 24h day/night arc (accent = daylight, white tick = now) ────╮
                          ᛒ ✉  (phone connected, unread notifications)
                  ☀↑ 7:09a  ◐  4:16p ☀↓   (sunrise, moon phase, sunset)
              Tue, 1 Dec                ☁ Cloudy
                  10:07 ⁵⁷            37°F
                       ᵃ              Appleton
               ▟ 4        ♥ 66        65% ▭
            ▌Advent Wk 1             B/I  Ps I    liturgical day
            ▌St. Francis Xavier       tmrw                              (color bar = liturgical color)
                 1821                6580         steps ... step goal
        ╰──────────── step-goal progress arc ────────────╯
```

- Time follows the watch's 12/24h setting. Seconds show only while the watch is awake.
- Temperature follows the watch's °C/°F setting.
- Weather comes from Garmin's weather feed (synced through your phone).
- The town name comes from the watch's last known position. Every 30 minutes, a background task sends that position, rounded to about 10 m, through your phone to [Photon](https://photon.komoot.io), an OpenStreetMap reverse-geocoding service. Photon returns the nearest city, village or township within 10 km. If there's none, the face widens the search to 50, 250 and then 1000 km and uses the nearest town it finds. Prefixes like "Town of" are dropped. If the lookup fails, the line shows why in gray: *no GPS fix*, *no phone*, *lookup err N*, or *no town here* (nothing within 1000 km). The watch's "last known position" is often where you last did a GPS activity. Until the first answer arrives, or with no phone connection, the face shows the weather station's name instead. This needs the Background, Communications and Positioning permissions.
- Sunrise, sunset and moon phase are calculated on the watch.
- Floors appear only on watches with a barometer.
- AMOLED watches show a dim, shifting time-only screen in always-on mode, which protects against burn-in.
- Settings (Connect IQ phone app → face → Settings): accent color, "Accent follows liturgical color", and "Show optional memorials".

## Liturgical calendar

The box under the stats shows today's liturgical day, worked out on the watch with no phone needed:
- **Line 1:** season and week (e.g. *Advent Wk 1*, *Holy Week*), plus the Sunday/weekday lectionary cycles and the Liturgy of the Hours psalter week (*B/I  Ps I*).
- **Line 2:** the solemnity, feast or obligatory memorial (e.g. *Immaculate Conception*). On a plain weekday it shows the next celebration in gray and when it falls (*St. Francis Xavier … tmrw*, *… in 6d*).
- **Color bar:** the liturgical color (green, violet, white, red, rose).
- **Tags:** *HDO* on non-Sunday holy days of obligation, *Fast* on Ash Wednesday and Good Friday, *Abst.* on the other Fridays of Lent.

It uses the US calendar with the Province of Milwaukee rules that apply in the Diocese of Green Bay: Epiphany, Ascension and Corpus Christi are celebrated on Sunday. Diocesan-only feasts are not included. Optional memorials appear only with the **Show optional memorials** setting on. They show on weekdays with no higher celebration. In Lent, Dec 17–24 and the Christmas octave, they also include the memorials that become optional commemorations then. The US Day of Prayer for the Unborn (Jan 22) always shows.

`tools/liturgy.py` precomputes the calendar into `resources/liturgy/liturgy.xml`. It currently covers **2026–2036**; after that the box shows "Update face". To extend it, change `FIRST_YEAR`/`LAST_YEAR` and run `python3 tools/liturgy.py generate`. Use `python3 tools/liturgy.py show 2026-12-08` to check one day.

CI checks the calendar three ways:
- The generated files are up to date.
- Every day decodes correctly the way the watch decodes it.
- Every day agrees with [romcal](https://github.com/romcal/romcal), an open-source liturgical calendar library. A few days where romcal itself is wrong are listed with reasons in `tools/compare_romcal.py`.

## Build and install

1. Install the [Connect IQ SDK Manager](https://developer.garmin.com/connect-iq/sdk/), sign in, and download the latest SDK plus the device file for your watch.
2. Install VS Code and the **Monkey C** extension (by Garmin).
3. In VS Code run **Monkey C: Generate a Developer Key**. Do this once and keep the key private.
4. Open this folder, then run **Monkey C: Build for Device**, or press F5 to try it in the simulator.
5. Copy the resulting `.prg` file to the watch's `GARMIN/APPS/` folder over USB, then pick the face on the watch.

If your watch isn't in `manifest.xml`, add it in VS Code with **Monkey C: Edit Products**.

## Build pipeline (GitHub Actions)

`.github/workflows/build.yml` runs on every push. It compiles the face for the Fenix 6 Pro / Sapphire and exports the Connect IQ store package (`DataLiturgyDial.iq`). Download both from the run's **Artifacts**.

Pushing a version tag also creates a GitHub Release with both files attached:

```
git tag v1.0.0 && git push origin v1.0.0
```

The same tag run uploads `DataLiturgyDial.iq` to the Connect IQ store as a new version, numbered from the tag (`v1.2.3` → `1.2.3`). Store version numbers must keep increasing.

Garmin has no public upload API. `tools/ciq_upload.py` signs in like the developer dashboard does, so it can break if Garmin changes the site. If it fails, upload the release's `.iq` by hand: open the app in https://apps.garmin.com/developer/dashboard and choose **Upload new version**.

Every build also runs the face in Garmin's simulator, inside an Ubuntu 22.04 container because the simulator needs an older WebKit. It saves a screenshot to the run's artifacts. That build is pinned to Neenah, WI via `sim.jungle` so the sun times look realistic. To put that screenshot on the store listing, go to Actions → Build → Run workflow and tick **Replace the store screenshots**. The old screenshots are saved to the run's artifacts first.

The store description lives in `store/description.txt`. To update the listing, go to Actions → Build → Run workflow and set **Store description + cover image** to *preview* to see what would change, then *apply*. This sets the description and makes the cover image (500×500) from the simulator render. Every other listing field is copied from the current listing unchanged.

To test the store sign-in without uploading, go to Actions → Build → Run workflow and tick **Test the Garmin store sign-in**.

### One-time setup (Settings → Secrets and variables → Actions)

| Name | Kind | Value |
|------|------|-------|
| `CIQ_DEVELOPER_KEY` | secret | `base64 -w0 developer_key.der`. Every store update must be signed with the same key, so back it up. |
| `GARMIN_USERNAME` | secret | Garmin account email. Used only to download the SDK and device files. |
| `GARMIN_PASSWORD` | secret | Garmin account password. |
| `CIQ_STORE_APP_ID` | variable | The app's store UUID, from its store link `https://apps.garmin.com/apps/<id>`. |
| `CIQ_SDK_VERSION` | variable (optional) | Exact SDK version to pin, e.g. `8.2.1`. Defaults to the newest 8.x. |
| `CIQ_AGREEMENT_HASH` | variable (optional) | Accepts one specific version of the SDK license (`connect-iq-sdk-manager agreement view`). Without it, CI accepts the current license. |

If two-step verification is on for the Garmin account, the CI login and store upload can't complete, because nobody is there to enter the code. In that case use a separate Garmin account without 2FA for downloads, or build locally.
