import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

// (:background) because the background service (PlaceService) runs inside this app class.
(:background)
class DataLiturgyDialApp extends Application.AppBase {
    private var _view = null;

    function initialize() {
        AppBase.initialize();
    }

    function getInitialView() {
        // A failure message from before this start (or before an update) is stale;
        // show the weather station name until the next lookup answers.
        Application.Storage.deleteValue("placeStatus");
        _view = new DataLiturgyDialView();
        // Look up the town name every 30 minutes; the first time, after 5 minutes.
        if (Toybox has :Background) {
            try {
                if (Application.Storage.getValue("place") == null) {
                    Background.registerForTemporalEvent(Time.now().add(new Time.Duration(5 * 60)));
                } else {
                    Background.registerForTemporalEvent(new Time.Duration(30 * 60));
                }
            } catch (e) {
                Background.registerForTemporalEvent(new Time.Duration(30 * 60));
            }
        }
        return [_view];
    }

    function getServiceDelegate() {
        return [new PlaceService()];
    }

    // Result from PlaceService: {"name" => town} or {"status" => why it failed}.
    function onBackgroundData(data) {
        if (data instanceof Dictionary) {
            var name = data["name"];
            if (name instanceof String && name.length() > 0) {
                Application.Storage.setValue("place", name);
                Application.Storage.deleteValue("placeStatus");
                if (_view != null) {
                    _view.setPlace(name);
                }
            } else if (data["status"] instanceof String) {
                Application.Storage.setValue("placeStatus", data["status"]);
                if (_view != null) {
                    _view.setPlaceStatus(data["status"]);
                }
                // Failed: try again in 10 minutes rather than 30.
                Background.registerForTemporalEvent(new Time.Duration(10 * 60));
                WatchUi.requestUpdate();
                return;
            }
        }
        // Regular 30-minute schedule after a successful lookup.
        Background.registerForTemporalEvent(new Time.Duration(30 * 60));
        WatchUi.requestUpdate();
    }

    // Called when the user changes settings in Garmin Connect / Connect IQ app.
    function onSettingsChanged() {
        if (_view != null) {
            _view.loadSettings();
        }
        WatchUi.requestUpdate();
    }
}
