using Toybox.Application;
using Toybox.WatchUi;
using Toybox.Graphics;
using Toybox.Communications;
using Toybox.Timer;
using Toybox.Lang;
using Toybox.System;
using Toybox.PersistedContent;
using Toybox.Sensor;
using Toybox.Weather;
using Toybox.Time;
using Toybox.Time.Gregorian;

class TazoMusicApp extends Application.AppBase {
    function initialize() { AppBase.initialize(); }
    function getInitialView() {
        var v = new PlayerView();
        return [v, new PlayerDelegate(v)];
    }
}

class PlayerView extends WatchUi.View {
    var demo = true;
    var active = false;
    var playing = true;
    var title = "Midnight Drive";
    var artist = "Tazo Sessions";
    var position = 72000;
    var duration = 243000;
    var art = null;
    var coverUrl = "";
    var pendingCover = "";
    var artBusy = false;
    var trackUrl = "";
    var busy = false;
    var status = "DEMO";
    var timer;
    var seconds = 0;
    var demoIndex = 0;
    var heartRate = null;
    var airTemperature = null;
    var weatherSeconds = 0;
    var weekdays = ["DOM", "SEG", "TER", "QUA", "QUI", "SEX", "SAB"];
    var volumeMode = false;
    var volume = 50;
    var volumeSupported = true;
    var volumeMessage = "";
    var demoNames = ["Midnight Drive", "Violet Horizon", "After Hours"];
    var demoDurations = [243000, 200000, 215000];

    function initialize() {
        View.initialize();
        demo = Config.BASE_URL.length() == 0 || Config.WATCH_TOKEN.length() == 0;
        timer = new Timer.Timer();
        if (demo) { art = WatchUi.loadResource(Rez.Drawables.DemoArt); }
        else { volumeSupported = false; volume = null; title = "Conectando..."; artist = ""; status = "CONECTANDO"; playing = false; position = 0; duration = 0; }
    }
    function onShow() {
        active = true;
        seconds = 0;
        weatherSeconds = 0;
        heartRate = null;
        try {
            Sensor.setEnabledSensors([Sensor.SENSOR_HEARTRATE]);
            Sensor.enableSensorEvents(method(:onSensor));
        } catch (e) { heartRate = null; }
        updateWeather();
        timer.start(method(:tick), 1000, true);
        if (!demo) { refresh(); }
    }
    function onHide() {
        active = false;
        timer.stop();
        try {
            Sensor.enableSensorEvents(null);
            Sensor.setEnabledSensors([]);
        } catch (e) {}
        heartRate = null;
    }
    function onSensor(info as Sensor.Info) as Void {
        if (!active) { return; }
        var hr = info.heartRate;
        heartRate = (hr != null && hr > 0) ? hr : null;
    }
    function updateWeather() {
        airTemperature = null;
        try {
            var conditions = Weather.getCurrentConditions();
            if (conditions != null && conditions.temperature != null) {
                airTemperature = conditions.temperature.toNumber();
            }
        } catch (e) {}
    }
    function drawHeader(dc) {
        var now = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        var dayName = weekdays[now.day_of_week - 1].substring(0, 1);
        var dateLabel = now.hour.format("%02d") + ":" + now.min.format("%02d") + " " + dayName + "-" + now.day.format("%02d") + "/" + now.month.format("%02d");
        textFit(dc, dateLabel, 28, 204, Graphics.FONT_XTINY, 0xFFFFFF);
        var hrLabel = (heartRate == null ? "--" : heartRate.toString());
        var tempLabel = (airTemperature == null ? "--" : airTemperature.toString()) + "°C";
        dc.setColor(0xFF7D92, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(137, 48, 4);
        dc.fillCircle(144, 48, 4);
        dc.fillPolygon([[133,49],[148,49],[140,57]]);
        dc.drawText(154, 52, Graphics.FONT_XTINY, hrLabel, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(0x777586, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(200, 44, 200, 59);
        dc.setColor(Config.ACCENT, Graphics.COLOR_TRANSPARENT);
        dc.drawText(213, 52, Graphics.FONT_XTINY, tempLabel, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }
    function tick() {
        if (!active) { return; }
        if (playing && duration > 0) {
            position += 1000;
            if (position > duration) { position = duration; }
        }
        seconds += 1;
        weatherSeconds += 1;
        if (weatherSeconds >= 60) { weatherSeconds = 0; updateWeather(); }
        if (!demo && seconds >= 15) { seconds = 0; refresh(); }
        WatchUi.requestUpdate();
    }
    function headers() { return {"Authorization" => "Bearer " + Config.WATCH_TOKEN, "Accept" => "application/json", "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON}; }
    function refresh() {
        if (busy || !active) { return; }
        busy = true;
        try {
            Communications.makeWebRequest(Config.BASE_URL + "/state", null,
                {:method=>Communications.HTTP_REQUEST_METHOD_GET, :headers=>headers(), :responseType=>Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON}, method(:onState));
        } catch (e) { busy = false; status = "SEM CONEXÃO"; }
    }
    function onState(code as Lang.Number, data as Lang.Dictionary or Lang.String or Lang.ByteArray or PersistedContent.Iterator or Null) as Void {
        busy = false;
        System.println("TAZO /state HTTP " + code.toString());
        if (code != 200) {
            status = code == 429 ? "AGUARDE" : "ERRO " + code.toString();
            playing = false; volumeSupported = false; volume = null;
        } else if (data == null) {
            System.println("TAZO /state response body: null");
            status = "SEM DADOS 200";
            artist = "Resposta vazia";
            playing = false; volumeSupported = false; volume = null;
        } else {
            try {
                // JSON responses are documented as dictionaries. Read the
                // expected keys directly, while guarding malformed responses.
                var payload = data as Lang.Dictionary;
                if (!payload.hasKey("active")) {
                    status = "JSON INVÁLIDO";
                    artist = "Resposta sem estado";
                    playing = false; volumeSupported = false; volume = null;
                    System.println("TAZO /state missing active field");
                } else if (payload["active"] != true) {
                    title = "Nada tocando"; artist = "Abra o Spotify no iPhone";
                    status = "SEM REPRODUÇÃO"; playing = false; position = 0; duration = 0;
                    art = null; coverUrl = ""; trackUrl = ""; volume = null; volumeSupported = false;
                    System.println("TAZO /state valid: inactive");
                } else {
                    title = payload["title"]; artist = payload["artist"]; playing = payload["playing"];
                    position = payload["position"]; duration = payload["duration"]; trackUrl = payload["url"];
                    status = "SPOTIFY";
                    volume = payload["volume"]; volumeSupported = payload["volumeSupported"] == true;
                    if (!coverUrl.equals(payload["cover"])) { coverUrl = payload["cover"]; art = null; }
                    System.println("TAZO /state valid: active");
                    requestCover();
                }
            } catch (e) {
                status = "JSON INVÁLIDO";
                artist = "Formato inesperado";
                playing = false; volumeSupported = false; volume = null;
                if (data instanceof Lang.String) {
                    status = "TEXTO 200";
                    System.println("TAZO /state body type: string");
                } else if (data instanceof Lang.ByteArray) {
                    status = "BYTES 200";
                    System.println("TAZO /state body type: bytes");
                } else {
                    System.println("TAZO /state unable to read JSON object");
                }
            }
        }
        if (active) { WatchUi.requestUpdate(); }
    }
    function requestCover() {
        if (artBusy || art != null || coverUrl.length() == 0 || !active) { return; }
        artBusy = true; pendingCover = coverUrl;
        try {
            Communications.makeImageRequest(coverUrl, null,
                {:maxWidth=>144, :maxHeight=>144, :packingFormat=>Communications.PACKING_FORMAT_DEFAULT}, method(:onCover));
        } catch (e) { artBusy = false; }
    }
    function onCover(code as Lang.Number, data as Graphics.BitmapReference or WatchUi.BitmapResource or Null) as Void {
        artBusy = false;
        if (code == 200 && data != null && pendingCover.equals(coverUrl)) { art = data; }
        else if (!pendingCover.equals(coverUrl)) { requestCover(); }
        if (active) { WatchUi.requestUpdate(); }
    }
    function toggleVolume() { volumeMode = !volumeMode; volumeMessage = ""; WatchUi.requestUpdate(); }
    function changeVolume(direction) {
        if (busy) { return; }
        if (!volumeSupported || volume == null) { volumeMessage = "Indisponível neste dispositivo"; WatchUi.requestUpdate(); return; }
        volumeMessage = "";
        if (demo) {
            volume += direction * 5;
            if (volume < 0) { volume = 0; } if (volume > 100) { volume = 100; }
            WatchUi.requestUpdate(); return;
        }
        command(direction > 0 ? "volume-up" : "volume-down");
    }
    function command(action) {
        if (demo) {
            if (action.equals("toggle")) { playing = !playing; }
            else {
                demoIndex = (demoIndex + (action.equals("next") ? 1 : 2)) % 3;
                title = demoNames[demoIndex]; duration = demoDurations[demoIndex]; position = 0;
            }
            WatchUi.requestUpdate(); return;
        }
        if (busy || !active) { return; }
        if (action.equals("toggle")) { action = playing ? "pause" : "play"; }
        busy = true; status = "ENVIANDO"; WatchUi.requestUpdate();
        try {
            Communications.makeWebRequest(Config.BASE_URL + "/command/" + action, {},
                {:method=>Communications.HTTP_REQUEST_METHOD_POST, :headers=>headers(), :responseType=>Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON}, method(:onCommand));
        } catch (e) { busy = false; status = "SEM CONEXÃO"; WatchUi.requestUpdate(); }
    }
    function onCommand(code as Lang.Number, data as Lang.Dictionary or Lang.String or Lang.ByteArray or PersistedContent.Iterator or Null) as Void {
        busy = false;
        if (code == 200) { refresh(); }
        else { status = "ERRO " + code.toString(); if (volumeMode) { volumeMessage = code == 409 ? "Volume indisponível" : "Comando não aceito"; } WatchUi.requestUpdate(); }
    }
    function openSpotify() {
        if (!demo && trackUrl.length() > 0) { Communications.openWebPage(trackUrl, null, null); }
    }
    function timeLabel(ms) {
        var s = ms / 1000;
        return (s / 60).toString() + ":" + (s % 60).format("%02d");
    }
    function textFit(dc, value, y, maxWidth, font, color) {
        var str = value;
        if (dc.getTextWidthInPixels(str, font) > maxWidth) {
            while (str.length() > 1 && dc.getTextWidthInPixels(str + "…", font) > maxWidth) { str = str.substring(0, str.length()-1); }
            str += "…";
        }
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(195, y, font, str, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
    function onUpdate(dc) {
        dc.setColor(0x000000, 0x000000); dc.clear();
        if (volumeMode) { drawVolume(dc); return; }
        drawHeader(dc);
        dc.setColor(0x181722, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(123, 66, 144, 144, 5);
        if (art != null) {
            var bitmap = art;
            if (art has :get) { bitmap = art.get(); }
            if (bitmap != null) { dc.drawBitmap(195 - bitmap.getWidth()/2, 138 - bitmap.getHeight()/2, bitmap); }
        } else {
            dc.setColor(Config.ACCENT, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(195, 138, 28);
            dc.setColor(0x181722, Graphics.COLOR_TRANSPARENT); dc.fillCircle(195, 138, 9);
        }
        textFit(dc, title, 232, 300, Graphics.FONT_SMALL, 0xFFFFFF);
        textFit(dc, artist, 258, 292, Graphics.FONT_XTINY, 0xB3B1BF);
        dc.setColor(0x34333E, Graphics.COLOR_TRANSPARENT); dc.fillRoundedRectangle(83, 277, 224, 5, 2);
        if (duration > 0) {
            var w = (224.0 * position / duration).toNumber();
            if (w > 224) { w = 224; } if (w < 0) { w = 0; }
            dc.setColor(Config.ACCENT, Graphics.COLOR_TRANSPARENT); if (w > 0) { dc.fillRoundedRectangle(83, 277, w, 5, 2); }
            dc.fillCircle(83+w, 279, 4);
        }
        dc.setColor(0xAAA8B5, Graphics.COLOR_TRANSPARENT);
        dc.drawText(83, 286, Graphics.FONT_XTINY, timeLabel(position), Graphics.TEXT_JUSTIFY_LEFT);
        dc.drawText(307, 286, Graphics.FONT_XTINY, timeLabel(duration), Graphics.TEXT_JUSTIFY_RIGHT);
        dc.setColor(Config.ACCENT, Graphics.COLOR_TRANSPARENT); dc.fillCircle(195, 329, 26);
        dc.setColor(0x13121C, Graphics.COLOR_TRANSPARENT);
        if (playing) { dc.fillRoundedRectangle(185, 318, 7, 22, 2); dc.fillRoundedRectangle(198, 318, 7, 22, 2); }
        else { dc.fillPolygon([[188,317],[188,341],[207,329]]); }
        dc.setColor(0xF2F1F5, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(117, 320, 4, 18); dc.fillPolygon([[136,319],[136,339],[121,329]]);
        dc.fillRectangle(269, 320, 4, 18); dc.fillPolygon([[254,319],[254,339],[269,329]]);
        if (!(status.equals("SPOTIFY") || status.equals("DEMO"))) {
            textFit(dc, status, 363, 160, Graphics.FONT_XTINY, 0x777586);
        }
    }
    function drawVolume(dc) {
        textFit(dc, "V O L U M E", 67, 240, Graphics.FONT_SMALL, Config.ACCENT);
        var label = volume == null ? "--" : volume.toString() + "%";
        textFit(dc, label, 145, 250, Graphics.FONT_LARGE, 0xFFFFFF);
        dc.setColor(0x34333E, Graphics.COLOR_TRANSPARENT); dc.fillRoundedRectangle(73, 193, 244, 12, 6);
        if (volume != null && volume > 0) {
            dc.setColor(Config.ACCENT, Graphics.COLOR_TRANSPARENT); dc.fillRoundedRectangle(73, 193, (244.0 * volume / 100).toNumber(), 12, 3);
        }
        dc.setColor(volumeSupported ? Config.ACCENT : 0x34333E, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(130, 255, 30); dc.fillCircle(260, 255, 30);
        dc.setColor(0x13121C, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(118, 252, 24, 6); dc.fillRectangle(248, 252, 24, 6); dc.fillRectangle(257, 243, 6, 24);
        var msg = volumeMessage;
        if (msg.length() == 0) { msg = busy ? "Enviando..." : (volumeSupported ? "UP + / DOWN -" : "Volume não suportado"); }
        textFit(dc, msg, 305, 270, Graphics.FONT_XTINY, 0xB3B1BF);
        textFit(dc, "VOLTAR", 345, 180, Graphics.FONT_SMALL, Config.ACCENT);
    }
}

class PlayerDelegate extends WatchUi.InputDelegate {
    var view;
    function initialize(v) { InputDelegate.initialize(); view = v; }
    function onKey(event) {
        var key = event.getKey();
        if (view.volumeMode) {
            if (key == WatchUi.KEY_UP) { view.changeVolume(1); return true; }
            if (key == WatchUi.KEY_DOWN) { view.changeVolume(-1); return true; }
            if (key == WatchUi.KEY_ENTER || key == WatchUi.KEY_ESC || key == WatchUi.KEY_MENU) { view.toggleVolume(); return true; }
            return false;
        }
        if (key == WatchUi.KEY_ENTER) { view.command("toggle"); return true; }
        if (key == WatchUi.KEY_UP) { view.command("previous"); return true; }
        if (key == WatchUi.KEY_DOWN) { view.command("next"); return true; }
        if (key == WatchUi.KEY_MENU) { view.toggleVolume(); return true; }
        return false;
    }
    function onTap(event) {
        var p = event.getCoordinates();
        if (view.volumeMode) {
            if (p[1] >= 220 && p[1] <= 290) { if (p[0] < 180) { view.changeVolume(-1); } else if (p[0] > 210) { view.changeVolume(1); } return true; }
            if (p[1] > 325) { view.toggleVolume(); return true; }
            return false;
        }
        if (p[1] >= 356 && p[0] > 120 && p[0] < 270) { view.toggleVolume(); return true; }
        if (p[1] > 307 && p[1] < 356) {
            if (p[0] < 156) { view.command("previous"); }
            else if (p[0] > 234) { view.command("next"); }
            else { view.command("toggle"); }
            return true;
        }
        if (p[1] >= 66 && p[1] < 272) { view.openSpotify(); return true; }
        return false;
    }
}
