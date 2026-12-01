import Toybox.Lang;
import Toybox.Math;

// Sunrise / sunset from the standard "sunrise equation".
// Uses Doubles throughout: Julian dates need more precision than 32-bit Floats.
module SunCalc {

    // lat/lon in degrees (east positive), nowUnix = Time.now().value(),
    // tzOffsetSec = System.getClockTime().timeZoneOffset.
    // Returns [riseMinuteOfDay, setMinuteOfDay] in local time, or null
    // during polar day/night.
    function compute(lat, lon, nowUnix, tzOffsetSec) {
        var localDays = (nowUnix + tzOffsetSec) / 86400;          // days since 1970-01-01
        var n = (localDays - 10957).toDouble() + 0.0008d;         // days since J2000
        var jStar = n - lon.toDouble() / 360.0d;
        var m = mod(357.5291d + 0.98560028d * jStar, 360.0d);
        var mr = Math.toRadians(m);
        var c = 1.9148d * Math.sin(mr) + 0.02d * Math.sin(2 * mr) + 0.0003d * Math.sin(3 * mr);
        var lam = mod(m + c + 180.0d + 102.9372d, 360.0d);
        var lr = Math.toRadians(lam);
        var jTransit = jStar + 0.0053d * Math.sin(mr) - 0.0069d * Math.sin(2 * lr);

        var sinDec = Math.sin(lr) * Math.sin(Math.toRadians(23.4397d));
        var cosDec = Math.sqrt(1.0d - sinDec * sinDec);
        var latR = Math.toRadians(lat.toDouble());
        var cosW = (Math.sin(Math.toRadians(-0.833d)) - Math.sin(latR) * sinDec)
                 / (Math.cos(latR) * cosDec);
        if (cosW < -1.0d || cosW > 1.0d) {
            return null;
        }
        var w0 = Math.toDegrees(Math.acos(cosW)) / 360.0d;
        return [toLocalMinutes(jTransit - w0, tzOffsetSec),
                toLocalMinutes(jTransit + w0, tzOffsetSec)];
    }

    // jRel = days since J2000 (2000-01-01 12:00 UTC == unix 946728000).
    function toLocalMinutes(jRel, tzOffsetSec) {
        var secs = (jRel + 10957.5d) * 86400.0d + tzOffsetSec;
        return (mod(secs, 86400.0d) / 60.0d + 0.5d).toNumber() % 1440;
    }

    function mod(a, b) {
        var r = a - (a / b).toLong() * b;
        if (r < 0) {
            r += b;
        }
        return r;
    }
}
