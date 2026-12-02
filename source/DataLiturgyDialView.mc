import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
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
class DataLiturgyDialView extends WatchUi.WatchFace {

    // Colors chosen from the 64-color MIP palette (channels 00/55/AA/FF).
    private const PINK = 0xFFAAAA;
    private const TEAL = 0x00AAAA;
    private const HEART = 0xAA55AA;

    private var ACCENTS = [
        Graphics.COLOR_ORANGE, Graphics.COLOR_RED, Graphics.COLOR_GREEN,
        Graphics.COLOR_BLUE, Graphics.COLOR_YELLOW, Graphics.COLOR_PURPLE, 0xFFAAAA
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
    private var _accent = 0xFFAAAA;
    private var _timeFont = Graphics.FONT_NUMBER_HOT;
    private var _baseAccent = 0xFFAAAA;
    private var _litAccent = false;
    private var _showOptional = false;

    // Cached data, refreshed once per minute (cheap to draw, expensive to fetch).
    private var _lastMinute = -1;
    private var _lit = null;        // today's liturgical day (see Liturgy.forDate)
    private var _litDay = -1;
    private var _weekday = "";
    private var _tempC = null;
    private var _condition = null;
    private var _condIdx = -1;
    private var _moon = null;       // phase 0..1 (0 new, 0.5 full)
    private var _place = null;      // weather station name (fallback)
    private var _town = null;       // town from PlaceService
    private var _placeStatus = null; // why the town lookup failed, until it succeeds
    private var _geo = null;        // [lat, lon] last sent for lookup
    private var _lat = null;
    private var _lon = null;
    private var _sunDay = -1;
    private var _sun = null;        // [riseMin, setMin] or null

    function initialize() {
        WatchFace.initialize();
        loadSettings();
        var ds = System.getDeviceSettings();
        _burnIn = (ds has :requiresBurnInProtection) && ds.requiresBurnInProtection;
        var town = Application.Storage.getValue("place");
        if (town instanceof String) {
            _town = town;
        }
        _geo = Application.Storage.getValue("geo");
        var status = Application.Storage.getValue("placeStatus");
        if (status instanceof String) {
            _placeStatus = status;
        }
        var loc = Application.Storage.getValue("loc");
        if (loc instanceof Array && loc.size() == 2) {
            _lat = loc[0];
            _lon = loc[1];
        }
    }

    function loadSettings() {
        var a = Application.Properties.getValue("AccentColor");
        if (a instanceof Number && a >= 0 && a < ACCENTS.size()) {
            _baseAccent = ACCENTS[a];
        }
        _litAccent = Application.Properties.getValue("LiturgicalAccent") == true;
        var showOptional = Application.Properties.getValue("OptionalMemorials") == true;
        if (showOptional != _showOptional) {
            _showOptional = showOptional;
            _litDay = -1;   // reload today's entry with or without the optional memorial
        }
        applyAccent();
        _lastMinute = -1;   // force data refresh
    }

    // Accent is the chosen color, or today's liturgical color when that setting is on.
    // White days use gold so the daylight arc still stands out on the white arc.
    function applyAccent() {
        _accent = _baseAccent;
        if (_litAccent && _lit != null) {
            _accent = _lit[:color] == Liturgy.COLOR_WHITE_INDEX ? 0xFFAA00 : Liturgy.color(_lit[:color]);
        }
    }

    function onLayout(dc) {
        _w = dc.getWidth();
        _h = dc.getHeight();
        _cx = _w / 2;
        _cy = _h / 2;
        // Largest number font whose widest time still leaves room for the temperature.
        _timeFont = Graphics.FONT_NUMBER_THAI_HOT;
        if (dc.getTextWidthInPixels("00:00", _timeFont) > _w * 0.50) {
            _timeFont = Graphics.FONT_NUMBER_HOT;
        }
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
        drawStatusIcons(dc, ds, (_h * 0.115).toNumber());
        drawSunRow(dc, ds, (_h * 0.195).toNumber());
        drawDateWeatherRow(dc, (_h * 0.285).toNumber());
        drawTimeBlock(dc, clock, ds);
        drawStatsRow(dc, act, (_h * 0.62).toNumber());
        drawLiturgyRow(dc, act);
    }

    // AMOLED always-on: dim, small, and shifted every minute to avoid burn-in.
    function drawAlwaysOn(dc, clock, ds) {
        var shift = (clock.min % 5 - 2) * 4;
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(_cx + shift, _cy + shift, Graphics.FONT_NUMBER_MEDIUM,
                    formatHourMin(clock.hour, clock.min, ds.is24Hour, false),
                    Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // Top arc: the full 24 h of today. White = night, accent = daylight, tick = now.
    function drawDayArc(dc, clock) {
        var r = _cx - pen() / 2 - 1;
        dc.setPenWidth(pen());
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawArc(_cx, _cy, r, Graphics.ARC_CLOCKWISE, 150, 30);
        if (_sun != null && _sun[0] < _sun[1]) {
            dc.setColor(_accent, Graphics.COLOR_TRANSPARENT);
            dc.drawArc(_cx, _cy, r, Graphics.ARC_CLOCKWISE,
                       dayAngle(_sun[0]).toNumber(), dayAngle(_sun[1]).toNumber());
        }
        var a = Math.toRadians(dayAngle(clock.hour * 60 + clock.min));
        var r1 = r - pen() * 3;
        var r2 = r + pen() / 2 + 1;
        dc.setPenWidth(2);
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
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawArc(_cx, _cy, r, Graphics.ARC_COUNTER_CLOCKWISE, 210, 330);
        var steps = act.steps;
        var goal = act.stepGoal;
        if (steps != null && goal != null && goal > 0 && steps > 0) {
            var p = steps.toFloat() / goal;
            if (p > 1.0) { p = 1.0; }
            var end = (210 + 120 * p).toNumber();
            if (end - 210 >= 1) {
                // With "Accent follows liturgical color" on, step progress takes the
                // day's liturgical color too (gold on white days); otherwise teal.
                dc.setColor(_litAccent && _lit != null ? _accent : TEAL, Graphics.COLOR_TRANSPARENT);
                dc.drawArc(_cx, _cy, r, Graphics.ARC_COUNTER_CLOCKWISE, 210, end);
            }
        }
        dc.setPenWidth(1);
    }

    // Bluetooth (phone connected) and envelope (unread notifications), side by side.
    function drawStatusIcons(dc, ds, y) {
        var s = (_h * 0.065).toNumber();
        var bt = ds.phoneConnected;
        var mail = ds.notificationCount != null && ds.notificationCount > 0;
        if (bt && mail) {
            drawBluetooth(dc, _cx - s / 2, y, s);
            drawEnvelope(dc, _cx + 2, y - s / 3, s + s / 4, (s * 2) / 3);
        } else if (bt) {
            drawBluetooth(dc, _cx, y, s);
        } else if (mail) {
            drawEnvelope(dc, _cx - (s + s / 4) / 2, y - s / 3, s + s / 4, (s * 2) / 3);
        }
    }

    // [sunrise icon] 7:09a (moon) 4:16p [sunset icon]
    function drawSunRow(dc, ds, y) {
        var font = Graphics.FONT_XTINY;
        var s = iconSize(dc);
        var bs = bigIconSize(dc);
        var r = s / 2;
        var gap = 4;
        var rise = "--:--";
        var set = "--:--";
        if (_sun != null) {
            rise = formatMinuteOfDay(_sun[0], ds.is24Hour);
            set = formatMinuteOfDay(_sun[1], ds.is24Hour);
        }
        if (_moon != null) {
            drawMoon(dc, _cx, y, r, _moon);
        }
        var riseRight = _cx - r - gap;
        var rw = dc.getTextWidthInPixels(rise, font);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(riseRight, y, font, rise, Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
        drawSunIcon(dc, riseRight - rw - gap - bs, y - bs / 2 - 1, bs, true);

        var setLeft = _cx + r + gap;
        var sw = dc.getTextWidthInPixels(set, font);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(setLeft, y, font, set, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        drawSunIcon(dc, setLeft + sw + gap, y - bs / 2 - 1, bs, false);
    }

    // Date on the left, [weather icon] condition on the right.
    function drawDateWeatherRow(dc, y) {
        var font = Graphics.FONT_XTINY;
        var info = Gregorian.info(Time.now(), Time.FORMAT_MEDIUM);
        var date = Lang.format("$1$, $2$ $3$", [info.day_of_week, info.day, info.month]);
        var left = (_w * 0.13).toNumber();
        var right = (_w * 0.88).toNumber();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(left, y, font, date, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        if (_condition != null) {
            var s = bigIconSize(dc);
            var minX = left + dc.getTextWidthInPixels(date, font) + 6 + s + 4;
            var text = fit(dc, _condition, font, right - minX);
            var tw = dc.getTextWidthInPixels(text, font);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(right, y, font, text, Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
            drawWeatherIcon(dc, right - tw - 4 - s, y - s / 2, s, _condIdx);
        }
    }

    function drawTimeBlock(dc, clock, ds) {
        var timeFont = _timeFont;
        var small = Graphics.FONT_XTINY;
        var timeStr = formatHourMin(clock.hour, clock.min, ds.is24Hour, false);
        var timeH = dc.getFontHeight(timeFont);
        var cy = (_h * 0.44).toNumber();
        var right = (_w * 0.655).toNumber();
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
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(right + 2, top + timeH - pad - dc.getFontHeight(small), small,
                        clock.hour < 12 ? "a" : "p", Graphics.TEXT_JUSTIFY_LEFT);
        }

        // Big temperature number with a small unit, location underneath. It starts
        // after the seconds / am-pm column so wide times never run into it.
        var side = right + 2 + dc.getTextWidthInPixels("88", small) + 6;
        var x = (_w * 0.715).toNumber();
        if (side > x) {
            x = side;
        }
        if (_tempC != null) {
            var t = _tempC;
            var unit = "°C";
            if (ds.temperatureUnits == System.UNIT_STATUTE) {
                t = t * 9.0 / 5.0 + 32;
                unit = "°F";
            }
            var n = Math.round(t).toNumber();
            var digits = (n < 0 ? -n : n).toString();
            var tx = x;
            var ty = (_h * 0.405).toNumber();
            if (n < 0) {
                dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
                dc.drawText(tx, ty, Graphics.FONT_MEDIUM, "-", Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
                tx += dc.getTextWidthInPixels("-", Graphics.FONT_MEDIUM);
            }
            var unitW = dc.getTextWidthInPixels(unit, small);
            // Visible right edge at this height of the round screen.
            var dy = (ty - _cy).abs();
            var maxX = _cx + Math.sqrt(_cx * _cx - dy * dy).toNumber() - 6;
            var nf = Graphics.FONT_NUMBER_MEDIUM;
            if (tx + dc.getTextWidthInPixels(digits, nf) + unitW > maxX) {
                nf = Graphics.FONT_NUMBER_MILD;
            }
            if (tx + dc.getTextWidthInPixels(digits, nf) + unitW > maxX) {
                unit = "°";       // no room for the letter: show just the degree sign
                unitW = dc.getTextWidthInPixels(unit, small);
            }
            if (tx + dc.getTextWidthInPixels(digits, nf) + unitW > maxX) {
                nf = Graphics.FONT_NUMBER_MILD;
                tx = maxX - dc.getTextWidthInPixels(digits, nf) - unitW;   // nudge left to fit
            }
            var nh = dc.getFontHeight(nf);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(tx, ty, nf, digits, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
            dc.drawText(tx + dc.getTextWidthInPixels(digits, nf) + 1, ty - nh / 2 + nh / 6, small, unit,
                        Graphics.TEXT_JUSTIFY_LEFT);
        }
        var place = _town != null ? _town : (_placeStatus != null ? _placeStatus : _place);
        if (place != null) {
            dc.setColor(_town == null && _placeStatus != null ? Graphics.COLOR_LT_GRAY : Graphics.COLOR_WHITE,
                        Graphics.COLOR_TRANSPARENT);
            // No arc at 3 o'clock, so the name can run almost to the edge.
            dc.drawText(x, (_h * 0.535).toNumber(), small, fit(dc, place, small, _w - x - (_w * 0.025).toNumber()),
                        Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        }
    }

    function drawStatsRow(dc, act, y) {
        var font = Graphics.FONT_XTINY;
        var s = iconSize(dc);

        // floors climbed (only on devices with a barometer)
        if (act has :floorsClimbed && act.floorsClimbed != null) {
            var fx = (_w * 0.21).toNumber();
            drawStairs(dc, fx, y - s / 2, s);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(fx + s + 6, y, font, act.floorsClimbed.toString(),
                        Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        }

        // heart rate
        var hx = (_w * 0.42).toNumber();
        drawHeart(dc, hx, y - s / 2, s);
        var hr = currentHeartRate();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(hx + s + 8, y, font, hr == null ? "--" : hr.toString(),
                    Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

        // battery
        var batt = System.getSystemStats().battery;
        var bx = (_w * 0.64).toNumber();
        var pct = Math.round(batt).toNumber().toString() + "%";
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(bx, y, font, pct, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        drawBattery(dc, bx + dc.getTextWidthInPixels(pct, font) + 6, y - s / 3, s + s / 3, (s * 2) / 3, batt);
    }

    // Steps and goal sit at the two ends of the step-progress arc, so the arc reads
    // from one to the other. The liturgy box above them gets the full width.
    function drawStepsRow(dc, act) {
        var font = Graphics.FONT_XTINY;
        var y = (_h * 0.885).toNumber();
        var steps = act.steps == null ? 0 : act.steps;
        var goal = act.stepGoal == null ? 0 : act.stepGoal;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText((_w * 0.27).toNumber(), y, font, steps.toString(),
                    Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText((_w * 0.73).toNumber(), y, font, goal.toString(),
                    Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // [color bar] season + week, cycles / celebration (or optional memorial, or weekday), tag
    function drawLiturgyRow(dc, act) {
        drawStepsRow(dc, act);
        var font = Graphics.FONT_XTINY;
        var fh = dc.getFontHeight(font);
        var left = (_w * 0.17).toNumber();
        var top = (_h * 0.665).toNumber();
        var y1 = top + fh / 2;
        var y2 = y1 + fh;
        // Line 2 sits lower on the round screen, so it stops further from the edge.
        var right1 = (_w * 0.84).toNumber();
        var right2 = (_w * 0.81).toNumber();

        if (_lit == null) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(_cx, y1, font, "Update face", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            return;
        }

        dc.setColor(Liturgy.color(_lit[:color]), Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(left, top + 2, 4, fh * 2 - 4);
        var x = left + 9;

        var cycle = _lit[:sunday] + "/" + _lit[:weekday] + "  Ps " + _lit[:psalter];
        var cw = dc.getTextWidthInPixels(cycle, font);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(right1, y1, font, cycle, Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y1, font, fit(dc, Liturgy.seasonLabel(_lit[:season], _lit[:week]), font, right1 - cw - 6 - x),
                    Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

        var maxW = right2 - x;
        var tag = Liturgy.tag(_lit[:flags]);
        if (tag != null) {
            dc.setColor(0xFFAA00, Graphics.COLOR_TRANSPARENT);
            dc.drawText(right2, y2, font, tag, Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
            maxW -= dc.getTextWidthInPixels(tag, font) + 6;
        }
        // Today's celebration (or optional memorial); otherwise the next one and when.
        var name = _lit[:name];
        if (name == null) {
            name = _lit[:optional];
        }
        if (name != null) {
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        } else if (_lit[:next] != null) {
            name = _lit[:next];
            var days = _lit[:nextDays];
            var when = days == 1 ? "tmrw" : "in " + days.toString() + "d";
            if (tag == null) {
                dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
                dc.drawText(right2, y2, font, when, Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
                maxW -= dc.getTextWidthInPixels(when, font) + 6;
            }
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        } else {
            name = _weekday;
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        }
        dc.drawText(x, y2, font, fit(dc, name, font, maxW), Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // ---------------------------------------------------------------- data

    function refreshData(clock) {
        refreshWeather();
        refreshLiturgy();
        // Moon age from a known new moon (2000-01-06 18:14 UTC), synodic month 29.530589 d.
        var age = (Time.now().value() - 947182440).toDouble() / 2551442.9d;
        _moon = age - age.toLong();

        var now = Time.now().value();
        var day = (now + clock.timeZoneOffset) / 86400;
        if (_lat != null && _lon != null && (day != _sunDay || _sun == null)) {
            _sunDay = day;
            _sun = SunCalc.compute(_lat, _lon, now, clock.timeZoneOffset);
        }
    }

    // Recompute the liturgical day when the local date changes.
    function refreshLiturgy() {
        var now = Time.now();
        var info = Gregorian.info(now, Time.FORMAT_SHORT);
        var key = info.year * 400 + info.month * 32 + info.day;
        if (key == _litDay) {
            return;
        }
        _litDay = key;
        _lit = Liturgy.forDate(info.year, info.month, info.day, _showOptional);
        var dow = Gregorian.info(now, Time.FORMAT_SHORT).day_of_week;   // 1 = Sunday
        _weekday = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][dow - 1];
        applyAccent();
    }

    function refreshWeather() {
        if (!(Toybox has :Weather)) {
            return;
        }
        var cc = Weather.getCurrentConditions();
        if (cc != null) {
            _tempC = cc.temperature;
            var c = cc.condition;
            _condIdx = (c != null) ? c : -1;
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
        // The watch's own last known position is better than the weather station's.
        refreshPosition();
    }

    // Screenshot builds (sim.jungle) pin the location to Neenah, WI so store images
    // show realistic sun times. Normal builds exclude the (:demo) version.
    (:demo)
    function demoLocation() {
        _town = "Neenah";
        setLocation([44.1858d, -88.4626d]);
        return true;
    }

    (:nodemo)
    function demoLocation() {
        return false;
    }

    function setPlace(name) {
        _town = name;
        _placeStatus = null;
    }

    function setPlaceStatus(status) {
        _placeStatus = status;
    }

    // Save the watch's last known position for PlaceService (when it moved ~1 km)
    // and use it for sunrise/sunset.
    function refreshPosition() {
        if (demoLocation()) {
            return;
        }
        var deg = null;
        var info = Position.getInfo();
        if (info != null && info.position != null && info.accuracy != Position.QUALITY_NOT_AVAILABLE) {
            deg = info.position.toDegrees();
        } else {
            var ai = Activity.getActivityInfo();
            if (ai != null && ai.currentLocation != null) {
                deg = ai.currentLocation.toDegrees();
            }
        }
        if (deg == null || deg[0] == null || deg[1] == null || (deg[0] == 0 && deg[1] == 0)) {
            return;
        }
        setLocation(deg);
        if (!(_geo instanceof Array) || absf(_geo[0] - deg[0]) > 0.01 || absf(_geo[1] - deg[1]) > 0.01) {
            _geo = [deg[0].toFloat(), deg[1].toFloat()];
            Application.Storage.setValue("geo", _geo);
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
        var p = _w / 40;
        return p < 4 ? 4 : p;
    }

    function iconSize(dc) {
        return (dc.getFontHeight(Graphics.FONT_XTINY) * 0.72).toNumber();
    }

    // Sun-row and weather icons match the text height, like the reference.
    function bigIconSize(dc) {
        return (dc.getFontHeight(Graphics.FONT_XTINY) * 0.95).toNumber();
    }

    function iconPen(s) {
        return s >= 16 ? 2 : 1;
    }

    // --------------------------------------------------------------- icons
    // Simple outline icons drawn with primitives inside an s x s box at (x, y).

    // Half sun on the horizon with rays. Sunset adds two short lines under the horizon.
    function drawSunIcon(dc, x, y, s, rising) {
        var cx = x + s / 2;
        var base = y + (s * 72) / 100;
        var r = (s * 26) / 100;
        dc.setColor(rising ? 0xFFAA00 : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(iconPen(s));
        dc.drawArc(cx, base, r, Graphics.ARC_COUNTER_CLOCKWISE, 0, 180);
        dc.drawLine(x, base, x + s + 1, base);
        var angles = [10, 50, 90, 130, 170];
        for (var i = 0; i < angles.size(); i++) {
            var a = Math.toRadians(angles[i]);
            var r1 = r + 2;
            var r2 = r + 2 + (s * 22) / 100;
            dc.drawLine((cx + r1 * Math.cos(a)).toNumber(), (base - r1 * Math.sin(a)).toNumber(),
                        (cx + r2 * Math.cos(a)).toNumber(), (base - r2 * Math.sin(a)).toNumber());
        }
        if (!rising) {
            dc.drawLine(x + s / 5, base + 3, x + (s * 4) / 5 + 1, base + 3);
            dc.drawLine(x + (s * 2) / 5, base + 6, x + (s * 3) / 5 + 1, base + 6);
        }
        dc.setPenWidth(1);
    }

    // Classic solid heart: two round lobes and a point, joined at the lobes' tangents.
    function drawHeart(dc, x, y, s) {
        var r = (s * 28) / 100;
        var cy = y + r;
        var lx = x + r;
        var rx = x + s - r;
        var k = (r * 71) / 100;          // r * cos(45°)
        dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(lx, cy, r);
        dc.fillCircle(rx, cy, r);
        dc.fillPolygon([[lx - k, cy + k], [lx, cy - r / 2], [x + s / 2, cy], [rx, cy - r / 2],
                        [rx + k, cy + k], [x + s / 2, y + s]]);
    }

    // Three solid steps.
    function drawStairs(dc, x, y, s) {
        var st = s / 3;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([
            [x, y + s], [x, y + s - st], [x + st, y + s - st], [x + st, y + s - 2 * st],
            [x + 2 * st, y + s - 2 * st], [x + 2 * st, y], [x + s, y], [x + s, y + s]
        ]);
    }

    // White outline, green fill (red when low), small terminal.
    function drawBattery(dc, x, y, w, h, pct) {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawRectangle(x, y, w, h);
        dc.fillRectangle(x + w, y + h / 4, 2, h / 2 + 1);
        var fill = ((w - 4) * pct / 100).toNumber();
        if (fill > 0) {
            dc.setColor(pct <= 20 ? Graphics.COLOR_RED : Graphics.COLOR_GREEN, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(x + 2, y + 2, fill, h - 4);
        }
    }

    // Moon drawn row by row: each row is lit from the limb to the terminator
    // (northern-hemisphere view; waxing lit on the right). No clipping needed.
    function drawMoon(dc, cx, cy, r, phase) {
        var k = Math.cos(2 * Math.PI * phase);   // 1 = new, -1 = full
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, r);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        for (var y = -r; y <= r; y++) {
            var w = Math.sqrt(r * r - y * y);
            var x1;
            var x2;
            if (phase < 0.5) {
                x1 = w * k;
                x2 = w;
            } else {
                x1 = -w;
                x2 = -w * k;
            }
            if (x2 - x1 >= 0.5) {
                dc.drawLine(cx + x1.toNumber(), cy + y, cx + x2.toNumber() + 1, cy + y);
            }
        }
    }

    function drawEnvelope(dc, x, y, w, h) {
        dc.setColor(PINK, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(x, y, w, h);
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawLine(x, y, x + w / 2, y + h / 2 + 1);
        dc.drawLine(x + w / 2, y + h / 2 + 1, x + w, y);
    }

    // Outline cloud: small left bump, big middle bump, right bump, flat base.
    function drawCloud(dc, x, y, s, color) {
        var b = y + (s * 3) / 4;
        var r1 = (s * 2) / 10;
        var r2 = (s * 3) / 10;
        var r3 = (s * 17) / 100;
        var lx = x + r1 + 1;
        var mx = x + (s * 52) / 100;
        var rx = x + s - r3 - 1;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(iconPen(s));
        dc.drawArc(lx, b - r1, r1, Graphics.ARC_COUNTER_CLOCKWISE, 90, 270);
        dc.drawArc(mx, b - r2 - 1, r2, Graphics.ARC_CLOCKWISE, 160, 15);
        dc.drawArc(rx, b - r3, r3, Graphics.ARC_CLOCKWISE, 90, 270);
        dc.drawLine(lx, b, rx + 1, b);
        dc.setPenWidth(1);
    }

    function drawSmallSun(dc, cx, cy, r) {
        dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawCircle(cx, cy, r);
        for (var i = 0; i < 8; i++) {
            var a = Math.toRadians(i * 45);
            dc.drawLine((cx + (r + 2) * Math.cos(a)).toNumber(), (cy - (r + 2) * Math.sin(a)).toNumber(),
                        (cx + (r + 4) * Math.cos(a)).toNumber(), (cy - (r + 4) * Math.sin(a)).toNumber());
        }
    }

    function drawWeatherIcon(dc, x, y, s, idx) {
        var sunny = [0, 23, 40];
        var partly = [1, 22, 52];
        var rain = [3, 11, 14, 15, 24, 25, 26, 27, 31, 45, 49];
        var snow = [4, 7, 10, 16, 17, 18, 19, 21, 34, 43, 44, 46, 47, 48, 50, 51];
        var storm = [6, 12, 28, 32, 36, 41, 42];
        if (sunny.indexOf(idx) >= 0) {
            drawSmallSun(dc, x + s / 2, y + s / 2, s / 5);
            return;
        }
        if (partly.indexOf(idx) >= 0) {
            drawSmallSun(dc, x + (s * 7) / 10, y + s / 4, s / 7);
            // clear the sun behind the cloud
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x + (s * 45) / 100, y + (s * 45) / 100, (s * 3) / 10);
        }
        drawCloud(dc, x, y, s, Graphics.COLOR_WHITE);
        var base = y + (s * 3) / 4 + 2;
        if (rain.indexOf(idx) >= 0) {
            dc.setColor(0x00AAFF, Graphics.COLOR_TRANSPARENT);
            for (var i = 1; i <= 3; i++) {
                var dx = x + (s * i) / 4;
                dc.drawLine(dx, base, dx - 2, base + s / 4);
            }
        } else if (snow.indexOf(idx) >= 0) {
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            for (var j = 1; j <= 3; j++) {
                dc.fillCircle(x + (s * j) / 4, base + s / 8 + (j % 2) * 2, 1);
            }
        } else if (storm.indexOf(idx) >= 0) {
            dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
            var bx = x + s / 2;
            dc.fillPolygon([[bx + 1, base], [bx - 3, base + s / 6], [bx, base + s / 6],
                            [bx - 2, base + s / 3], [bx + 3, base + s / 8], [bx, base + s / 8]]);
        }
    }

    // Blue badge with a white Bluetooth rune.
    function drawBluetooth(dc, cx, cy, s) {
        var w = (s * 7) / 10;
        dc.setColor(0x0055FF, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(cx - w / 2, cy - s / 2, w, s, w / 2);
        var t = cy - (s * 3) / 10;
        var b = cy + (s * 3) / 10;
        var q = s / 6;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawLine(cx, t, cx, b);
        dc.drawLine(cx, t, cx + q, t + q);
        dc.drawLine(cx + q, t + q, cx - q, b - q);
        dc.drawLine(cx, b, cx + q, b - q);
        dc.drawLine(cx + q, b - q, cx - q, t + q);
    }
}
