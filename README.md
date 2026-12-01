# Data and Liturgy Dial — data-dense Garmin watch face

Layout modeled on the "Data Lover" face from the Connect IQ store. Original code and icons.

```
        ╭──── 24h day/night arc (accent = daylight, white tick = now) ────╮
                              ᛒ  (phone connected)
                    ☀↑ 6:39a     ☀↓ 6:59p
                  Fri, 23 Mar   Partly Cloudy
                  6:04 ⁵⁷           12°C
                       ᵃ            Olathe
               ▟ 0      ♥ 154     50% ▭
                  0  ▕▁▃▆█▅▃▂▁▏  5000        steps | HR chart (min-max) | goal
        ╰──────────── step-goal progress arc ────────────╯
```

- Time follows the watch's 12/24h setting. Seconds show only while the watch is awake.
- Temperature follows the watch's °C/°F setting.
- Weather and location come from Garmin's weather feed (synced through your phone).
- Sunrise and sunset are calculated on the watch from the weather location or your last GPS fix.
- Floors appear only on watches with a barometer.
- AMOLED watches (Venu, Epix, FR265/965) show a dim, shifting time-only screen in always-on mode, which protects against burn-in.
- Settings (Connect IQ phone app → face → Settings): accent color, heart-rate chart span (30 min to 4 h).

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
