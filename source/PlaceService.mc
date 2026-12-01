import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.System;

// Background service: turns the watch's last known position (saved by the view as
// Storage "geo") into a town name with Photon reverse geocoding (photon.komoot.io,
// OpenStreetMap data). The request goes through the phone. The reply is ~0.5 KB,
// small enough for background memory.
(:background)
class PlaceService extends System.ServiceDelegate {
    function initialize() {
        ServiceDelegate.initialize();
    }

    function onTemporalEvent() {
        var geo = Application.Storage.getValue("geo");
        if (!(geo instanceof Array) || geo.size() != 2) {
            Background.exit(null);
            return;
        }
        Communications.makeWebRequest(
            "https://photon.komoot.io/reverse",
            {
                "lat" => geo[0].format("%.4f"),
                "lon" => geo[1].format("%.4f"),
                "limit" => "1",
                "layer" => "city",
                "lang" => "en"
            },
            {
                :method => Communications.HTTP_REQUEST_METHOD_GET,
                :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
            },
            method(:onResponse)
        );
    }

    function onResponse(code as Number, data as Dictionary or String or Null) as Void {
        var name = null;
        if (code == 200 && data instanceof Dictionary) {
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
        Background.exit(name);
    }
}
