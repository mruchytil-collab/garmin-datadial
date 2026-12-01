import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Position;
import Toybox.System;

// Background service: turns the watch's last known position into a town name with
// Photon reverse geocoding (photon.komoot.io, OpenStreetMap data). The request goes
// through the phone; the reply is ~0.5 KB, small enough for background memory.
// Exits with {"name" => town} on success or {"status" => reason} on failure.
(:background)
class PlaceService extends System.ServiceDelegate {
    // Search radii in km: the nearest place within 10 km, widening until one is found.
    private const RADII = [10, 50, 250, 1000];
    private var _geo = null;
    private var _try = 0;

    function initialize() {
        ServiceDelegate.initialize();
    }

    function onTemporalEvent() {
        _geo = savedPosition();
        if (_geo == null) {
            Background.exit({"status" => "no GPS fix"});
            return;
        }
        _try = 0;
        lookUp();
    }

    function lookUp() {
        var geo = _geo;
        Communications.makeWebRequest(
            "https://photon.komoot.io/reverse",
            {
                "lat" => geo[0].format("%.4f"),
                "lon" => geo[1].format("%.4f"),
                "limit" => "1",
                "layer" => "city",
                "radius" => RADII[_try].toString(),
                "lang" => "en"
            },
            {
                :method => Communications.HTTP_REQUEST_METHOD_GET,
                :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
            },
            method(:onResponse)
        );
    }

    // Position saved by the view; if this device can't read Storage in the background,
    // ask the position module directly.
    function savedPosition() {
        var geo = null;
        try {
            geo = Application.Storage.getValue("geo");
        } catch (e) {
            geo = null;
        }
        if (geo instanceof Array && geo.size() == 2) {
            return geo;
        }
        try {
            var info = Position.getInfo();
            if (info != null && info.position != null && info.accuracy != Position.QUALITY_NOT_AVAILABLE) {
                var deg = info.position.toDegrees();
                if (!(deg[0] == 0 && deg[1] == 0)) {
                    return deg;
                }
            }
        } catch (e) {
        }
        return null;
    }

    function onResponse(code as Number, data as Dictionary or String or Null) as Void {
        if (code != 200) {
            // -104: no Bluetooth connection to the phone
            Background.exit({"status" => code == -104 ? "no phone" : "lookup err " + code.toString()});
            return;
        }
        var name = null;
        if (data instanceof Dictionary) {
            var features = data["features"];
            if (features instanceof Array && features.size() > 0) {
                var props = features[0]["properties"];
                if (props instanceof Dictionary) {
                    name = props["name"];
                    if (name == null) {
                        name = props["city"];
                    }
                }
            }
        }
        if (name == null && _try + 1 < RADII.size()) {
            _try += 1;          // nothing nearby: search further out for the nearest town
            lookUp();
            return;
        }
        if (name != null) {
            name = stripPrefix(name);
        }
        Background.exit(name != null ? {"name" => name} : {"status" => "no town here"});
    }

    // "Town of Vinland" -> "Vinland" (Wisconsin townships, villages) to fit the watch.
    function stripPrefix(name) {
        var prefixes = ["Town of ", "Village of ", "City of "];
        for (var i = 0; i < prefixes.size(); i++) {
            var p = prefixes[i];
            if (name.length() > p.length() && name.substring(0, p.length()).equals(p)) {
                return name.substring(p.length(), name.length());
            }
        }
        return name;
    }
}
