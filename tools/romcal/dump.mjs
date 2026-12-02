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
const pick = (o, ...names) => names.map((n) => o?.[n]).find((v) => v !== undefined);
for (let y = first; y <= last; y++) {
  const cal = await romcal.generateCalendar(y);
  for (const [date, days] of Object.entries(cal)) {
    const d = days[0];
    out[date] = {
      key: pick(d, 'id', 'key'),
      name: d.name,
      rank: d.rank,
      colors: pick(d, 'colors', 'liturgicalColors'),
      seasons: d.seasons,
      week: d.calendar?.weekOfSeason,
      sunday: d.cycles?.sundayCycle,
      weekday: d.cycles?.weekdayCycle,
      psalter: d.cycles?.psalterWeek,
      obligation: d.isHolyDayOfObligation,
      others: days.slice(1).map((o) => `${pick(o, 'id', 'key')}:${o.rank}`),
    };
  }
}
const first_day = Object.values(await romcal.generateCalendar(first))[0][0];
out._fields = Object.keys(first_day);
process.stdout.write(JSON.stringify(out, null, 1));
