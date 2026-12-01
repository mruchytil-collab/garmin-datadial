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
        _view = new DataLiturgyDialView();
        // Look up the town name for the watch's position every 30 minutes.
        if (Toybox has :Background) {
            Background.registerForTemporalEvent(new Time.Duration(30 * 60));
        }
        return [_view];
    }

    function getServiceDelegate() {
        return [new PlaceService()];
    }

    // Town name returned by PlaceService (null when the lookup failed).
    function onBackgroundData(data) {
        if (data instanceof String && data.length() > 0) {
            Application.Storage.setValue("place", data);
            if (_view != null) {
                _view.setPlace(data);
            }
            WatchUi.requestUpdate();
        }
    }

    // Called when the user changes settings in Garmin Connect / Connect IQ app.
    function onSettingsChanged() {
        if (_view != null) {
            _view.loadSettings();
        }
        WatchUi.requestUpdate();
    }
}
