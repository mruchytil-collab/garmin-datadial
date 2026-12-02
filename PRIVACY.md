# Privacy policy: Data and Liturgy Dial

Data and Liturgy Dial is a Garmin watch face. It collects no personal data for its developer, has no accounts, and contains no analytics or ads.

## What leaves the watch

To show the name of your town, the watch face takes the watch's last known position, rounded to about 10 meters, about every 30 minutes. Through the Garmin Connect app on your phone, it sends that position to [Photon](https://photon.komoot.io), a public place-name service run by Komoot that uses OpenStreetMap data. Photon replies with the nearest town name, which the watch face keeps on the watch.

- Only the latitude and longitude are sent: no name, account, device ID or other data.
- Photon's handling of requests is covered by Komoot's privacy policy: https://www.komoot.com/privacy
- If your phone isn't connected, nothing is sent, and the watch face shows the weather station's name instead.

## What stays on the watch

Everything else, including steps, heart rate, floors, battery, weather and the liturgical calendar, is read and calculated on the watch. None of it is sent anywhere by this watch face. The weather itself comes from Garmin's own weather service, the same as for Garmin's built-in watch faces.

## Contact

Questions: open an issue at https://github.com/mruchytil-collab/garmin-datadial/issues
