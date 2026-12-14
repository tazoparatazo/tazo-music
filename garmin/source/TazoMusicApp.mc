using Toybox.Application;
using Toybox.WatchUi;
using Toybox.Graphics;
using Toybox.Communications;
using Toybox.Timer;
using Toybox.Lang;
using Toybox.System;
using Toybox.PersistedContent;
using Toybox.Time;
using Toybox.Time.Gregorian;

class TazoMusicApp extends Application.AppBase {
    var playerView = null;
    function onDisplayModeChanged() as Void {
        if (playerView != null) { playerView.syncDisplay(); }
    }
    function initialize() { AppBase.initialize(); }
    (:glance)
    function getGlanceView() as [WatchUi.GlanceView] or [WatchUi.GlanceView, WatchUi.GlanceViewDelegate] or Null {
        return [new TazoGlanceView()];
    }
    function getInitialView() {
        var v = new PlayerView();
        playerView = v;
        return [v, new PlayerDelegate(v)];
    }
}

(:glance)
class TazoGlanceView extends WatchUi.GlanceView {
    function initialize() { GlanceView.initialize(); }
    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        dc.setColor(0xFFFFFF, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, h * 2 / 5, Graphics.FONT_SMALL, "Tazo Music", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(0xA99AFF, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, h * 3 / 4, Graphics.FONT_XTINY, "Abrir player", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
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
    var cacheUrl1 = "";
    var cacheUrl2 = "";
    var cacheArt1 = null;
    var cacheArt2 = null;
    var diskCoverUrl = "";
    var diskCoverExpires = 0;
    var coverStarted = 0;
    var stateStarted = 0;
    var displayAwake = true;
    var artBusy = false;
    var trackUrl = "";
    var busy = false;
    var stateKnown = false;
    var retryCooldown = 0;
    var status = "DEMO";
    var timer;
    var seconds = 0;
    var demoIndex = 0;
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
        displayAwake = isDisplayAwake();
        if (!demo) { loadDiskCoverIndex(); }
        timer.start(method(:tick), 1000, true);
        if (!demo) { refresh(); }
    }
    function onHide() {
        active = false;
        timer.stop();
    }
    function drawHeader(dc) {
        var now = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        var clockLabel = now.hour.format("%02d") + ":" + now.min.format("%02d");
        textFit(dc, clockLabel, 31, 220, Graphics.FONT_XTINY, 0xFFFFFF);
    }
    function isDisplayAwake() {
        if (System has :getDisplayMode) {
            return System.getDisplayMode() == System.DISPLAY_MODE_HIGH_POWER;
        }
        return true;
    }
    function syncDisplay() {
        if (!active) { return; }
        var awake = isDisplayAwake();
        if (awake == displayAwake) { return; }
        displayAwake = awake;
        if (awake && !demo) {
            seconds = 0;
            requestCover();
            refresh();
        }
        WatchUi.requestUpdate();
    }
    function tick() {
        if (!active) { return; }
        if (playing && duration > 0) {
            position += 1000;
            if (position > duration) { position = duration; }
        }
        seconds += 1;
        if (retryCooldown > 0) { retryCooldown -= 1; }
        if (diskCoverExpires > 0 && Time.now().value() >= diskCoverExpires) { clearDiskCover(); }
        syncDisplay();
        var interval = displayAwake ? (stateKnown ? 8 : 4) : 30;
        if (!demo && seconds >= interval && !busy && retryCooldown == 0) { refresh(); }
        if (displayAwake) { WatchUi.requestUpdate(); }
    }
    function headers() { return {"Authorization" => "Bearer " + Config.WATCH_TOKEN, "Accept" => "application/json", "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON}; }
    function refresh() {
        if (busy || !active || retryCooldown > 0) { return; }
        seconds = 0;
        busy = true;
        stateStarted = System.getTimer();
        try {
            Communications.makeWebRequest(Config.BASE_URL + "/state", null,
                {:method=>Communications.HTTP_REQUEST_METHOD_GET, :headers=>headers(), :responseType=>Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON}, method(:onState));
        } catch (e) { busy = false; stateKnown = false; status = "SEM CONEXÃO"; if (trackUrl.length() == 0) { title = "Sem conexão"; artist = "Abra Garmin Connect"; } WatchUi.requestUpdate(); }
    }
    function onState(code as Lang.Number, data as Lang.Dictionary or Lang.String or Lang.ByteArray or PersistedContent.Iterator or Null) as Void {
        busy = false;
        stateKnown = false;
        seconds = 0;
        System.println("TAZO /state HTTP " + code.toString() + " in " + (System.getTimer() - stateStarted).toString() + "ms");
        if (code != 200) {
            status = code == 429 ? "AGUARDE" : "ERRO " + code.toString();
            if (code == 429) { retryCooldown = 60; }
            if (trackUrl.length() == 0) {
                title = "Sem conexão";
                artist = code == -104 || code == -101 || code == -300 ? "Abra Garmin Connect" : (code == 401 ? "Verifique a autorização" : "Falha na sincronização");
            }
            playing = false; volumeSupported = false; volume = null;
        } else if (data == null) {
            if (trackUrl.length() == 0) { title = "Sem dados"; }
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
                    stateKnown = true;
                    title = "Nada tocando"; artist = "Abra o Spotify no iPhone";
                    status = "SEM REPRODUÇÃO"; playing = false; position = 0; duration = 0;
                    art = null; coverUrl = ""; trackUrl = ""; volume = null; volumeSupported = false;
                    System.println("TAZO /state valid: inactive");
                } else {
                    title = payload["title"]; artist = payload["artist"]; playing = payload["playing"];
                    position = payload["position"]; duration = payload["duration"]; trackUrl = payload["url"];
                    status = "SPOTIFY";
                    stateKnown = true;
                    volume = payload["volume"]; volumeSupported = payload["volumeSupported"] == true;
                    if (!coverUrl.equals(payload["cover"])) { coverUrl = payload["cover"]; art = cachedCover(coverUrl); }
                    System.println("TAZO /state valid: active");
                    requestCover();
                }
            } catch (e) {
                stateKnown = false;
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
        if (active && displayAwake) { WatchUi.requestUpdate(); }
    }
    function clearDiskCover() {
        diskCoverUrl = ""; diskCoverExpires = 0;
        try {
            Application.Storage.deleteValue("coverUrl");
            Application.Storage.deleteValue("coverExpires");
            Application.Storage.deleteValue("coverImage");
        } catch (e) {}
    }
    function loadDiskCoverIndex() {
        try {
            var url = Application.Storage.getValue("coverUrl");
            var expiry = Application.Storage.getValue("coverExpires");
            if (url instanceof Lang.String && expiry instanceof Lang.Number && expiry > Time.now().value()) {
                diskCoverUrl = url; diskCoverExpires = expiry;
            } else { clearDiskCover(); }
        } catch (e) { clearDiskCover(); }
    }
    function saveDiskCover(url as Lang.String, image as Graphics.BitmapReference or WatchUi.BitmapResource) as Void {
        if (url.equals(diskCoverUrl) && diskCoverExpires > Time.now().value()) { return; }
        clearDiskCover();
        try {
            var expiry = Time.now().value() + 900;
            Application.Storage.setValue("coverImage", image);
            Application.Storage.setValue("coverExpires", expiry);
            Application.Storage.setValue("coverUrl", url);
            diskCoverUrl = url; diskCoverExpires = expiry;
        } catch (e) {
            clearDiskCover();
            System.println("TAZO cover persistent cache unavailable");
        }
    }
    function cachedCover(url) {
        if (url.length() == 0) { return null; }
        if (url.equals(cacheUrl1)) { return cacheArt1; }
        if (url.equals(cacheUrl2)) { return cacheArt2; }
        if (url.equals(diskCoverUrl) && diskCoverExpires > Time.now().value()) {
            try {
                var image = Application.Storage.getValue("coverImage");
                if (image instanceof Graphics.BitmapReference || image instanceof WatchUi.BitmapResource) {
                    rememberCover(url, image);
                    System.println("TAZO cover disk cache hit");
                    return image;
                }
            } catch (e) {}
            clearDiskCover();
        }
        return null;
    }
    function rememberCover(url, image) {
        if (url.equals(cacheUrl1)) { cacheArt1 = image; return; }
        cacheUrl2 = cacheUrl1; cacheArt2 = cacheArt1;
        cacheUrl1 = url; cacheArt1 = image;
    }
    function requestCover() {
        if (artBusy || art != null || coverUrl.length() == 0 || !active || !displayAwake) { return; }
        art = cachedCover(coverUrl);
        if (art != null) { return; }
        artBusy = true; pendingCover = coverUrl;
        coverStarted = System.getTimer();
        try {
            Communications.makeImageRequest(coverUrl, null,
                {:maxWidth=>196, :maxHeight=>196, :packingFormat=>Communications.PACKING_FORMAT_JPG}, method(:onCover));
        } catch (e) { artBusy = false; }
    }
    function onCover(code as Lang.Number, data as Graphics.BitmapReference or WatchUi.BitmapResource or Null) as Void {
        artBusy = false;
        System.println("TAZO cover HTTP " + code.toString() + " in " + (System.getTimer() - coverStarted).toString() + "ms");
        if (code == 200 && data != null) {
            rememberCover(pendingCover, data);
            if (pendingCover.equals(coverUrl)) {
                art = data;
                if (active && displayAwake) { WatchUi.requestUpdate(); }
                saveDiskCover(pendingCover, data);
            }
        }
        if (!pendingCover.equals(coverUrl)) { requestCover(); }
        if (active && displayAwake) { WatchUi.requestUpdate(); }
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
        if (!isDisplayAwake()) { return; }
        if (volumeMode) { drawVolume(dc); return; }
        drawHeader(dc);
        dc.setColor(0x181722, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(97, 49, 196, 196, 5);
        if (art != null) {
            var bitmap = art;
            if (art has :get) { bitmap = art.get(); }
            if (bitmap != null) { dc.drawBitmap(195 - bitmap.getWidth()/2, 147 - bitmap.getHeight()/2, bitmap); }
        } else {
            dc.setColor(Config.ACCENT, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(195, 147, 35);
            dc.setColor(0x181722, Graphics.COLOR_TRANSPARENT); dc.fillCircle(195, 147, 11);
        }
        textFit(dc, title, 257, 290, Graphics.FONT_XTINY, 0xDCDCE4);
        textFit(dc, artist, 277, 270, Graphics.FONT_XTINY, 0x9997A5);
        dc.setColor(0x34333E, Graphics.COLOR_TRANSPARENT); dc.fillRoundedRectangle(83, 294, 224, 5, 2);
        if (duration > 0) {
            var w = (224.0 * position / duration).toNumber();
            if (w > 224) { w = 224; } if (w < 0) { w = 0; }
            dc.setColor(Config.ACCENT, Graphics.COLOR_TRANSPARENT); if (w > 0) { dc.fillRoundedRectangle(83, 294, w, 5, 2); }
            dc.fillCircle(83+w, 296, 4);
        }
        dc.setColor(0xAAA8B5, Graphics.COLOR_TRANSPARENT);
        dc.drawText(83, 302, Graphics.FONT_XTINY, timeLabel(position), Graphics.TEXT_JUSTIFY_LEFT);
        dc.drawText(307, 302, Graphics.FONT_XTINY, timeLabel(duration), Graphics.TEXT_JUSTIFY_RIGHT);
        dc.setColor(Config.ACCENT, Graphics.COLOR_TRANSPARENT); dc.fillCircle(195, 342, 23);
        dc.setColor(0x13121C, Graphics.COLOR_TRANSPARENT);
        if (playing) { dc.fillRoundedRectangle(185, 332, 7, 20, 2); dc.fillRoundedRectangle(198, 332, 7, 20, 2); }
        else { dc.fillPolygon([[188,331],[188,353],[207,342]]); }
        dc.setColor(0xF2F1F5, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(124, 333, 4, 18); dc.fillPolygon([[143,332],[143,352],[128,342]]);
        dc.fillRectangle(262, 333, 4, 18); dc.fillPolygon([[247,332],[247,352],[262,342]]);
        if (!(status.equals("SPOTIFY") || status.equals("DEMO"))) {
            textFit(dc, status, 373, 135, Graphics.FONT_XTINY, 0x777586);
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
        if (p[1] < 49 && !view.demo) { view.refresh(); return true; }
        if (p[1] >= 366 && p[0] > 120 && p[0] < 270) { view.toggleVolume(); return true; }
        if (p[1] >= 320 && p[1] < 366) {
            if (p[0] < 156) { view.command("previous"); }
            else if (p[0] > 234) { view.command("next"); }
            else { view.command("toggle"); }
            return true;
        }
        if (p[1] >= 49 && p[1] < 288) { view.openSpotify(); return true; }
        return false;
    }
}
