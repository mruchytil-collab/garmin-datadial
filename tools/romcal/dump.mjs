// Dump romcal's US calendar (one entry per day) as JSON for comparison with tools/liturgy.py.
// Usage: node dump.mjs FIRST_YEAR LAST_YEAR > reference.json
import { Romcal } from 'romcal';
import { UnitedStates_En } from '@romcal/calendar.united-states';

const [first, last] = process.argv.slice(2).map(Number);
const romcal = new Romcal({
  localizedCalendar: UnitedStates_En,
  // Province of Milwaukee (Diocese of Green Bay): all three transferred to Sunday.
  epiphanyOnSunday: true,
  ascensionOnSunday: true,
  corpusChristiOnSunday: true,
});
const out = {};
for (let y = first; y <= last; y++) {
  const cal = await romcal.generateCalendar(y);
  for (const [date, days] of Object.entries(cal)) {
    const d = days[0];
    out[date] = {
      key: d.key,
      name: d.name,
      rank: d.rank,
      colors: d.liturgicalColors,
      seasons: d.seasons,
      week: d.calendar?.weekOfSeason,
      sunday: d.cycles?.sundayCycle,
      weekday: d.cycles?.weekdayCycle,
      obligation: d.isHolyDayOfObligation,
      others: days.slice(1).map((o) => `${o.key}:${o.rank}`),
    };
  }
}
process.stdout.write(JSON.stringify(out, null, 1));
