import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.SensorHistory;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;
import Toybox.Weather;

// Layout (round screens), top to bottom:
//   24h day/night arc ............ top edge (accent = daylight, white tick = now)
//   bluetooth icon ............... when phone connected
//   sunrise / sunset times
//   date | weather condition
//   BIG TIME  sec / am-pm | temperature + location
//   floors | heart rate | battery
//   steps | heart-rate chart (min-max) | step goal
//   step-goal progress arc ....... bottom edge
class DataDialView extends WatchUi.WatchFace {

    private var ACCENTS = [
        Graphics.COLOR_ORANGE, Graphics.COLOR_RED, Graphics.COLOR_GREEN,
        Graphics.COLOR_BLUE, Graphics.COLOR_YELLOW, Graphics.COLOR_PURPLE
    ];

    private var CONDITIONS = [
        "Clear", "Partly Cloudy", "Mostly Cloudy", "Rain", "Snow", "Windy",
        "Thunderstorms", "Wintry Mix", "Fog", "Hazy", "Hail", "Sct Showers",
        "Sct T-Storms", "Precip", "Light Rain", "Heavy Rain", "Light Snow",
        "Heavy Snow", "Lt Rain/Snow", "Hvy Rain/Snow", "Cloudy", "Rain/Snow",
        "Partly Clear", "Mostly Clear", "Light Showers", "Showers",
        "Heavy Showers", "Chc Showers", "Chc T-Storms", "Mist", "Dust",
        "Drizzle", "Tornado", "Smoke", "Ice", "Sand", "Squall", "Sandstorm",
        "Volcanic Ash", "Haze", "Fair", "Hurricane", "Tropical Storm",
        "Chc Snow", "Chc Rain/Snow", "Chc Rain", "Chc Snow", "Chc Rain/Snow",
        "Flurries", "Freezing Rain", "Sleet", "Ice/Snow", "Thin Clouds", ""
    ];

    private var _w = 0;
    private var _h = 0;
    private var _cx = 0;
    private var _cy = 0;

    private var _awake = true;
    private var _burnIn = false;
    private var _accent = Graphics.COLOR_ORANGE;
    private var _chartMinutes = 60;

    // Cached data, refreshed once per minute (cheap to draw, expensive to fetch).
    private var _lastMinute = -1;
    private var _hrValues = [];
    private var _tempC = null;
    private var _condition = null;
    private var _place = null;
    private var _lat = null;
    private var _lon = null;
    private var _sunDay = -1;
    private var _sun = null;        // [riseMin, setMin] or null

    function initialize() {
        WatchFace.initialize();
        loadSettings();
        var ds = System.getDeviceSettings();
        _burnIn = (ds has :requiresBurnInProtection) && ds.requiresBurnInProtection;
        var loc = Application.Storage.getValue("loc");
        if (loc instanceof Array && loc.size() == 2) {
            _lat = loc[0];
            _lon = loc[1];
        }
    }

    function loadSettings() {
        var a = Application.Properties.getValue("AccentColor");
        if (a instanceof Number && a >= 0 && a < ACCENTS.size()) {
            _accent = ACCENTS[a];
        }
        var m = Application.Properties.getValue("ChartMinutes");
        if (m instanceof Number && m > 0) {
            _chartMinutes = m;
        }
        _lastMinute = -1;   // force data refresh
    }

    function onLayout(dc) {
        _w = dc.getWidth();
        _h = dc.getHeight();
        _cx = _w / 2;
        _cy = _h / 2;
    }

    function onExitSleep() {
        _awake = true;
        WatchUi.requestUpdate();
    }

    function onEnterSleep() {
        _awake = false;
        WatchUi.requestUpdate();
    }

    // ------------------------------------------------------------------ draw

    function onUpdate(dc) {
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();

        var clock = System.getClockTime();
        var ds = System.getDeviceSettings();

        if (_burnIn && !_awake) {
            drawAlwaysOn(dc, clock, ds);
            return;
        }

        if (clock.min != _lastMinute) {
            _lastMinute = clock.min;
            refreshData(clock);
        }

        var act = ActivityMonitor.getInfo();

        drawDayArc(dc, clock);
        drawStepArc(dc, act);

        if (ds.phoneConnected) {
            drawBluetooth(dc, _cx, (_h * 0.115).toNumber(), (_h * 0.05).toNumber());
        }
        drawSunRow(dc, ds, (_h * 0.205).toNumber());
        drawDateWeatherRow(dc, (_h * 0.295).toNumber());
        drawTimeBlock(dc, clock, ds);
        drawStatsRow(dc, act, (_h * 0.655).toNumber());
        drawChartRow(dc, act);
    }

    // AMOLED always-on: dim, small, and shifted every minute to avoid burn-in.
    function drawAlwaysOn(dc, clock, ds) {
        var shift = (clock.min % 5 - 2) * 4;
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(_cx + shift, _cy + shift, Graphics.FONT_NUMBER_MEDIUM,
                    formatHourMin(clock.hour, clock.min, ds.is24Hour, false),
                    Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // Top arc: the full 24 h of today. Accent = daylight, gray = night, white tick = now.
    function drawDayArc(dc, clock) {
        var r = _cx - pen() / 2 - 1;
        dc.setPenWidth(pen());
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawArc(_cx, _cy, r, Graphics.ARC_CLOCKWISE, 150, 30);
        if (_sun != null && _sun[0] < _sun[1]) {
            dc.setColor(_accent, Graphics.COLOR_TRANSPARENT);
            dc.drawArc(_cx, _cy, r, Graphics.ARC_CLOCKWISE,
                       dayAngle(_sun[0]).toNumber(), dayAngle(_sun[1]).toNumber());
        }
        var a = Math.toRadians(dayAngle(clock.hour * 60 + clock.min));
        var r1 = r - pen() * 2;
        var r2 = r + pen();
        dc.setPenWidth(3);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawLine((_cx + r1 * Math.cos(a)).toNumber(), (_cy - r1 * Math.sin(a)).toNumber(),
                    (_cx + r2 * Math.cos(a)).toNumber(), (_cy - r2 * Math.sin(a)).toNumber());
        dc.setPenWidth(1);
    }

    // minute of day -> arc angle (150° at midnight, 30° at next midnight)
    function dayAngle(minuteOfDay) {
        return 150 - (120 * minuteOfDay / 1440.0);
    }

    // Bottom arc: progress toward the daily step goal.
    function drawStepArc(dc, act) {
        var r = _cx - pen() / 2 - 1;
        dc.setPenWidth(pen());
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawArc(_cx, _cy, r, Graphics.ARC_COUNTER_CLOCKWISE, 210, 330);
        var steps = act.steps;
        var goal = act.stepGoal;
        if (steps != null && goal != null && goal > 0 && steps > 0) {
            var p = steps.toFloat() / goal;
            if (p > 1.0) { p = 1.0; }
            var end = (210 + 120 * p).toNumber();
            if (end - 210 >= 1) {
                dc.setColor(p >= 1.0 ? _accent : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
                dc.drawArc(_cx, _cy, r, Graphics.ARC_COUNTER_CLOCKWISE, 210, end);
            }
        }
        dc.setPenWidth(1);
    }

    function drawSunRow(dc, ds, y) {
        var font = Graphics.FONT_XTINY;
        var s = iconSize(dc);
        var rise = "--:--";
        var set = "--:--";
        if (_sun != null) {
            rise = formatMinuteOfDay(_sun[0], ds.is24Hour);
            set = formatMinuteOfDay(_sun[1], ds.is24Hour);
        }
        var gap = 4;
        var rw = dc.getTextWidthInPixels(rise, font);
        // left group: [icon] rise   (ends just left of center)
        var right = _cx - gap * 2;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(right, y, font, rise, Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
        drawSunIcon(dc, right - rw - gap - s, y - s / 2, s, true);
        // right group: [icon] set   (starts just right of center)
        var left = _cx + gap * 2;
        drawSunIcon(dc, left, y - s / 2, s, false);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(left + s + gap, y, font, set, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    function drawDateWeatherRow(dc, y) {
        var font = Graphics.FONT_XTINY;
        var info = Gregorian.info(Time.now(), Time.FORMAT_MEDIUM);
        var date = Lang.format("$1$, $2$ $3$", [info.day_of_week, info.day, info.month]);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(_cx - 6, y, font, date, Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
        if (_condition != null) {
            var maxW = (_w * 0.42).toNumber();
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(_cx + 6, y, font, fit(dc, _condition, font, maxW),
                        Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        }
    }

    function drawTimeBlock(dc, clock, ds) {
        var timeFont = Graphics.FONT_NUMBER_HOT;
        var small = Graphics.FONT_XTINY;
        var timeStr = formatHourMin(clock.hour, clock.min, ds.is24Hour, false);
        var timeW = dc.getTextWidthInPixels(timeStr, timeFont);
        var timeH = dc.getFontHeight(timeFont);
        var cy = (_h * 0.455).toNumber();
        var right = (_w * 0.64).toNumber();
        var top = cy - timeH / 2;

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(right, cy, timeFont, timeStr, Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);

        // Number fonts carry internal padding; nudge the small labels inward.
        var pad = timeH / 5;
        if (_awake) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(right + 2, top + pad, small, clock.sec.format("%02d"), Graphics.TEXT_JUSTIFY_LEFT);
        }
        if (!ds.is24Hour) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(right + 2, top + timeH - pad - dc.getFontHeight(small), small,
                        clock.hour < 12 ? "a" : "p", Graphics.TEXT_JUSTIFY_LEFT);
        }

        // Temperature and location to the right of the time.
        var x = (_w * 0.71).toNumber();
        if (_tempC != null) {
            var t = _tempC;
            var unit = "C";
            if (ds.temperatureUnits == System.UNIT_STATUTE) {
                t = t * 9.0 / 5.0 + 32;
                unit = "F";
            }
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, (_h * 0.425).toNumber(), Graphics.FONT_MEDIUM,
                        Math.round(t).toNumber().toString() + "°" + unit,
                        Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        }
        if (_place != null) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, (_h * 0.525).toNumber(), small, fit(dc, _place, small, _w - x - (_w * 0.06).toNumber()),
                        Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        }
    }

    function drawStatsRow(dc, act, y) {
        var font = Graphics.FONT_XTINY;
        var s = iconSize(dc);

        // floors climbed (only on devices with a barometer)
        if (act has :floorsClimbed && act.floorsClimbed != null) {
            var fx = (_w * 0.20).toNumber();
            drawStairs(dc, fx, y - s / 2, s);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(fx + s + 4, y, font, act.floorsClimbed.toString(),
                        Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        }

        // heart rate
        var hx = (_w * 0.42).toNumber();
        drawHeart(dc, hx, y - s / 2, s);
        var hr = currentHeartRate();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(hx + s + 4, y, font, hr == null ? "--" : hr.toString(),
                    Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

        // battery
        var batt = System.getSystemStats().battery;
        var bx = (_w * 0.64).toNumber();
        var pct = Math.round(batt).toNumber().toString() + "%";
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(bx, y, font, pct, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        drawBattery(dc, bx + dc.getTextWidthInPixels(pct, font) + 4, y - s / 3, s + s / 4, (s * 2) / 3, batt);
    }

    function drawChartRow(dc, act) {
        var font = Graphics.FONT_XTINY;
        var left = (_w * 0.36).toNumber();
        var right = (_w * 0.66).toNumber();
        var top = (_h * 0.705).toNumber();
        var bottom = (_h * 0.855).toNumber();
        var midY = (top + bottom) / 2;

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        var steps = act.steps == null ? 0 : act.steps;
        var goal = act.stepGoal == null ? 0 : act.stepGoal;
        dc.drawText(left - 6, midY, font, steps.toString(), Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(right + 6, midY, font, goal.toString(), Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

        // frame
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(left, top, left, bottom + 1);
        dc.drawLine(right, top, right, bottom + 1);

        var n = _hrValues.size();
        if (n < 2) {
            return;
        }
        var lo = _hrValues[0];
        var hi = lo;
        for (var i = 1; i < n; i++) {
            var hv = _hrValues[i];
            if (hv < lo) { lo = hv; }
            if (hv > hi) { hi = hv; }
        }
        var floor = lo - 5;
        var span = (hi + 5) - floor;
        var cw = right - left - 2;
        var ch = bottom - top;

        dc.setColor(_accent, Graphics.COLOR_TRANSPARENT);
        for (var px = 0; px < cw; px++) {
            var v = _hrValues[(px * (n - 1)) / (cw - 1)];
            var barTop = bottom - ((v - floor) * ch) / span;
            dc.drawLine(left + 1 + px, barTop, left + 1 + px, bottom);
        }

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText((left + right) / 2, bottom - dc.getFontHeight(font), font,
                    lo.toString() + "-" + hi.toString(), Graphics.TEXT_JUSTIFY_CENTER);
    }

    // ---------------------------------------------------------------- data

    function refreshData(clock) {
        refreshHeartRateHistory();
        refreshWeather();

        var now = Time.now().value();
        var day = (now + clock.timeZoneOffset) / 86400;
        if (_lat != null && _lon != null && (day != _sunDay || _sun == null)) {
            _sunDay = day;
            _sun = SunCalc.compute(_lat, _lon, now, clock.timeZoneOffset);
        }
    }

    function refreshHeartRateHistory() {
        _hrValues = [];
        if (!(Toybox has :SensorHistory) || !(SensorHistory has :getHeartRateHistory)) {
            return;
        }
        var it = SensorHistory.getHeartRateHistory({
            :period => new Time.Duration(_chartMinutes * 60),
            :order => SensorHistory.ORDER_OLDEST_FIRST
        });
        if (it == null) {
            return;
        }
        var sample = it.next();
        while (sample != null) {
            if (sample.data != null) {
                _hrValues.add(sample.data.toNumber());
            }
            sample = it.next();
        }
    }

    function refreshWeather() {
        if (!(Toybox has :Weather)) {
            return;
        }
        var cc = Weather.getCurrentConditions();
        if (cc != null) {
            _tempC = cc.temperature;
            var c = cc.condition;
            _condition = (c != null && c >= 0 && c < CONDITIONS.size()) ? CONDITIONS[c] : null;
            if (_condition != null && _condition.length() == 0) { _condition = null; }
            _place = cc.observationLocationName;
            if (_place != null) {
                // "Olathe, KS" -> "Olathe"
                var comma = _place.find(",");
                if (comma != null) { _place = _place.substring(0, comma); }
            }
            if (cc.observationLocationPosition != null) {
                setLocation(cc.observationLocationPosition.toDegrees());
            }
        }
        // A GPS fix from a recent activity is more precise; use it if present.
        var ai = Activity.getActivityInfo();
        if (ai != null && ai.currentLocation != null) {
            setLocation(ai.currentLocation.toDegrees());
        }
    }

    function setLocation(deg) {
        var lat = deg[0];
        var lon = deg[1];
        if (lat == null || lon == null || (lat == 0 && lon == 0)) {
            return;
        }
        // Only store / recompute on a meaningful move (~10 km).
        if (_lat == null || absf(_lat - lat) > 0.1 || absf(_lon - lon) > 0.1) {
            _lat = lat;
            _lon = lon;
            _sun = null;
            Application.Storage.setValue("loc", [lat.toFloat(), lon.toFloat()]);
        }
    }

    function currentHeartRate() {
        var ai = Activity.getActivityInfo();
        if (ai != null && ai.currentHeartRate != null) {
            return ai.currentHeartRate;
        }
        if (ActivityMonitor has :getHeartRateHistory) {
            var s = ActivityMonitor.getHeartRateHistory(1, true).next();
            if (s != null && s.heartRate != ActivityMonitor.INVALID_HR_SAMPLE) {
                return s.heartRate;
            }
        }
        return null;
    }

    // -------------------------------------------------------------- format

    function formatHourMin(hour, min, is24, compact) {
        var h = hour;
        if (!is24) {
            h = hour % 12;
            if (h == 0) { h = 12; }
        }
        var s = (is24 ? h.format("%02d") : h.toString()) + ":" + min.format("%02d");
        if (compact && !is24) {
            s += hour < 12 ? "a" : "p";
        }
        return s;
    }

    function formatMinuteOfDay(m, is24) {
        return formatHourMin(m / 60, m % 60, is24, true);
    }

    function fit(dc, text, font, maxW) {
        if (maxW <= 0) { return ""; }
        var t = text;
        while (t.length() > 1 && dc.getTextWidthInPixels(t, font) > maxW) {
            t = t.substring(0, t.length() - 1);
        }
        return t;
    }

    function absf(x) {
        return x < 0 ? -x : x;
    }

    function pen() {
        var p = _w / 55;
        return p < 3 ? 3 : p;
    }

    function iconSize(dc) {
        return (dc.getFontHeight(Graphics.FONT_XTINY) * 0.6).toNumber();
    }

    // --------------------------------------------------------------- icons
    // All icons are drawn with primitives inside an s x s box at (x, y).

    function drawSunIcon(dc, x, y, s, rising) {
        var cx = x + s / 2;
        var base = y + (s * 3) / 4;
        var r = s / 3;
        dc.setColor(rising ? _accent : Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawArc(cx, base, r, Graphics.ARC_COUNTER_CLOCKWISE, 0, 180);
        dc.drawLine(x, base, x + s + 1, base);
        // rays
        dc.setPenWidth(1);
        dc.drawLine(cx, base - r - 2, cx, y);
        dc.drawLine(cx - r - 2, base - r, cx - r - 4, base - r - 2);
        dc.drawLine(cx + r + 2, base - r, cx + r + 4, base - r - 2);
        // direction arrow under the horizon
        var ay = base + 2;
        if (rising) {
            dc.fillPolygon([[cx - 3, ay + 3], [cx + 3, ay + 3], [cx, ay]]);
        } else {
            dc.fillPolygon([[cx - 3, ay], [cx + 3, ay], [cx, ay + 3]]);
        }
    }

    function drawHeart(dc, x, y, s) {
        var r = s / 4 + 1;
        dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x + r, y + r, r);
        dc.fillCircle(x + s - r, y + r, r);
        dc.fillPolygon([[x, y + r + 1], [x + s, y + r + 1], [x + s / 2, y + s]]);
    }

    function drawStairs(dc, x, y, s) {
        var st = s / 3;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([
            [x, y + s], [x, y + 2 * st], [x + st, y + 2 * st], [x + st, y + st],
            [x + 2 * st, y + st], [x + 2 * st, y], [x + s, y], [x + s, y + s]
        ]);
    }

    function drawBattery(dc, x, y, w, h, pct) {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawRectangle(x, y, w, h);
        dc.fillRectangle(x + w, y + h / 4, 2, h / 2);
        var fill = ((w - 4) * pct / 100).toNumber();
        if (fill > 0) {
            dc.setColor(pct <= 20 ? Graphics.COLOR_RED : Graphics.COLOR_GREEN, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(x + 2, y + 2, fill, h - 4);
        }
    }

    function drawBluetooth(dc, cx, cy, s) {
        var t = cy - s / 2;
        var b = cy + s / 2;
        var q = s / 4;
        dc.setColor(Graphics.COLOR_BLUE, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawLine(cx, t, cx, b);
        dc.drawLine(cx, t, cx + q, t + q);
        dc.drawLine(cx + q, t + q, cx - q, b - q);
        dc.drawLine(cx, b, cx + q, b - q);
        dc.drawLine(cx + q, b - q, cx - q, t + q);
        dc.setPenWidth(1);
    }
}
