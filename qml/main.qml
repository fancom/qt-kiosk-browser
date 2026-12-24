/*
 * qt-kiosk-browser
 * Copyright (C) 2018
 * O.S. Systems Sofware LTDA: contato@ossystems.com.br
 *
 * SPDX-License-Identifier:     GPL-3.0
 */

import QtQuick 2.15
import QtQuick.Window 2.15

import QtWebEngine 6.3

import Browser 1.0


Window {
    id: window
    color: "black"

    property bool splashBooting: false
    property bool contentReady: false
    property string splashReadyCheck: ""
    property string splashFailCheck: ""
    property int splashLoadDelay: 0

    function removeSplash() {
        readyPoll.stop();
        splashPaint.stop();
        splash.visible = false;
        if (splashLoader.active && !splashFade.running) {
            splashFade.start();
        }
    }

    function contentShown(view) {
        if (readyPoll.running) {
            readyPoll.view = view;
        }
        if (contentReady) {
            return;
        }
        contentReady = true;
        if (splashReadyCheck.length === 0) {
            splashBooting = false;
            splashTimeout.stop();
        }
        contentPaint.watch(view);
    }

    component PaintWatcher: Timer {
        property var view: null
        property int ticks: 0
        property string readyCheck: "window.__kioskPainted === true"
        signal painted()
        interval: 100
        repeat: true

        function watch(target) {
            view = target;
            ticks = 0;
            target.runJavaScript("window.__kioskPainted = false; requestAnimationFrame(function () { requestAnimationFrame(function () { window.__kioskPainted = true; }); });");
            restart();
        }

        onTriggered: {
            ticks++;
            if (ticks > 100) {
                stop();
                painted();
                return;
            }
            view.runJavaScript(readyCheck, function(result) {
                if (result && running) {
                    stop();
                    painted();
                }
            });
        }
    }

    WebEngineView {
        id: webViewException
        backgroundColor: "black"
        url: ""
        property int errorCode
        anchors.fill: parent
        visible: false
        onRenderProcessTerminated: { Qt.exit(1) }
        onLoadingChanged: function(loadingInfo) {
            switch (loadingInfo.status) {
            case WebEngineLoadingInfo.LoadSucceededStatus:
                webViewException.runJavaScript("document.getElementById('custom-error-content').innerHTML = document.getElementById('custom-error-content').innerHTML.replace('%CODE%'," + errorCode + ");");
                break
            case WebEngineView.LoadFailedStatus:
                console.log("exception page loading failure: ", loadingInfo.errorString)
                break
            }
        }
    }

    WebEngineView {
        id: webView
        backgroundColor: "black"
        url: ""
        property bool errorLoading: false
        property int loadStage: 0          // 0 = HTTPS active, 1 = HTTP fallback active, 2 = error page
        property url primaryUrl: ""
        property bool fallbackToHttp: false
        signal showErrorPage(int requestErrorCode)
        anchors.fill: parent
        profile.httpCacheType: WebEngineProfile.NoCache
        visible: false
        property bool disableContextMenu: false

        function handleLoadFailure(errorCode) {
            if (webView.loadStage === 0 && webView.fallbackToHttp) {
                console.log("HTTPS failed (code " + errorCode + "), falling back to HTTP");
                webView.loadStage = 1;
                webView.visible = false;
                httpsStabilityTimer.stop();

                var httpUrl = webView.primaryUrl.toString().replace(/^https:/i, "http:");

                if (!httpFallbackLoader.active) {
                    httpFallbackLoader.active = true; // synchronous - item is ready right after this
                }

                if (httpFallbackLoader.item) {
                    httpFallbackLoader.item.url = httpUrl;
                    httpFallbackLoader.item.visible = true;
                } else {
                    console.error("httpFallbackLoader.item unavailable after activation");
                }
            } else if (webView.loadStage !== 2) {
                webView.loadStage = 2;
                showErrorPage(errorCode);
            }
        }

        onRenderProcessTerminated: { Qt.exit(1) }
        onLoadingChanged: function(loadingInfo) {
            switch (loadingInfo.status) {
            case WebEngineView.LoadStartedStatus:
                errorLoading = false
                break
            case WebEngineLoadingInfo.LoadSucceededStatus:
                errorLoading = false
                if (webView.loadStage === 1) {
                    // Background recovery check succeeded - HTTPS is back.
                    console.log("HTTPS reachable again, switching display back from HTTP");
                    webView.loadStage = 0;
                    webView.visible = true;
                    window.contentShown(webView);
                    if (httpFallbackLoader.item) {
                        // Kill JS timers/websockets on the HTTP page immediately,
                        // but keep the renderer process warm in case HTTPS flaps.
                        httpFallbackLoader.item.url = "about:blank";
                        httpFallbackLoader.item.visible = false;
                    }
                    httpsStabilityTimer.restart(); // only free the renderer after this elapses
                } else {
                    webView.visible = true;
                    window.contentShown(webView);
                }
                break
            case WebEngineView.LoadStoppedStatus:
            case WebEngineLoadingInfo.LoadFailedStatus:
                if (webView.loadStage === 1) {
                    // Background HTTPS recheck failed - stay on HTTP fallback, try again later.
                    console.log("HTTPS recheck failed, staying on HTTP fallback");
                    httpsStabilityTimer.stop();
                } else {
                    handleLoadFailure(loadingInfo.errorCode);
                }
                break
            }
        }
        onContextMenuRequested: {
            request.accepted = disableContextMenu;
        }
        onTouchSelectionMenuRequested: function(request) {
                request.accepted =disableContextMenu;
        }
        onJavaScriptConsoleMessage: {
            if (level === WebEngineView.ErrorMessageLevel) {
                if (webView.loadStage === 0 && webViewException.url.toString() !== "" && message.indexOf("ChunkLoadError") >= 0) {
                    console.error("Show errorpage due to JS error")
                    handleLoadFailure(500);
                }
            }
        }

        onCertificateError: function(error) {
            error.acceptCertificate();
        }

        onShowErrorPage: function(requestErrorCode) {
            if (window.splashBooting) {
                httpFallbackLoader.active = false;
                splashRetry.restart();
                return;
            }
            errorLoading = true
            // The page is loaded once at startup, reload it to show the new code
            if (webViewException.errorCode !== requestErrorCode) {
                webViewException.errorCode = requestErrorCode
                webViewException.reload()
            }
            if (webViewException.url.toString().length > 0) {
                splash.visible = false;
                splashLoader.active = false;
                webView.visible = false
                httpFallbackLoader.active = false
                webViewException.visible = true
                reloader.restart()
            }
        }
    }

    Loader {
        id: httpFallbackLoader
        anchors.fill: parent
        active: false

        sourceComponent: WebEngineView {
            id: webViewHttp
            backgroundColor: "black"
            url: "" // set explicitly by webView.handleLoadFailure() on (re)activation
            profile.httpCacheType: WebEngineProfile.NoCache
            visible: true

            onRenderProcessTerminated: { Qt.exit(1) }

            onLoadingChanged: function(loadingInfo) {
                switch (loadingInfo.status) {
                case WebEngineLoadingInfo.LoadSucceededStatus:
                    if (webViewHttp.url.toString() !== "about:blank") {
                        webViewHttp.visible = true;
                        window.contentShown(webViewHttp);
                    }
                    break
                case WebEngineView.LoadStoppedStatus:
                case WebEngineLoadingInfo.LoadFailedStatus:
                    if (webViewHttp.url.toString() !== "about:blank") {
                        console.log("HTTP fallback failed: ", loadingInfo.errorString)
                        webView.loadStage = 2;
                        webView.showErrorPage(loadingInfo.errorCode);
                    }
                    break
                }
            }

            onContextMenuRequested: {
                request.accepted = webView.disableContextMenu;
            }
            onTouchSelectionMenuRequested: function(request) {
                request.accepted = webView.disableContextMenu;
            }
        }
    }

    Loader {
        id: splashLoader
        anchors.fill: parent
        active: false
        property url url

        sourceComponent: WebEngineView {
            id: splashView
            backgroundColor: "black"
            url: splashLoader.url

            onLoadingChanged: function(loadingInfo) {
                if (loadingInfo.status === WebEngineLoadingInfo.LoadSucceededStatus) {
                    splashPaint.watch(splashView);
                }
            }
            onRenderProcessTerminated: { splashLoader.active = false }
            onJavaScriptConsoleMessage: function(level, message, lineNumber, sourceID) {
                console.log("splash: " + message);
            }
            onContextMenuRequested: {
                request.accepted = true;
            }
            onTouchSelectionMenuRequested: function(request) {
                request.accepted = true;
            }
        }
    }

    NumberAnimation {
        id: splashFade
        target: splashLoader
        property: "opacity"
        to: 0
        duration: 600
        onFinished: splashLoader.active = false
    }

    PaintWatcher {
        id: splashPaint
        readyCheck: "window.__kioskPainted === true && !(window.splash && window.splash.ready === false)"
        onPainted: {
            console.log("Splash page painted");
            if (!window.contentReady) {
                splash.visible = false;
            }
            if (mainLoadTimer.running) {
                mainLoadTimer.interval = window.splashLoadDelay;
                mainLoadTimer.restart();
            }
        }
    }

    PaintWatcher {
        id: contentPaint
        onPainted: {
            if (window.splashReadyCheck.length > 0 && window.splashBooting) {
                console.log("Page painted, waiting for ready check");
                readyPoll.view = view;
                readyPoll.start();
                return;
            }
            console.log("Page painted, removing splash");
            window.removeSplash();
        }
    }

    Timer {
        id: readyPoll
        property var view: null
        interval: 250
        repeat: true
        onTriggered: {
            if (!view) {
                return;
            }
            var check = "!!(" + window.splashReadyCheck + ")";
            if (window.splashFailCheck.length > 0) {
                check = "(" + window.splashFailCheck + ") ? \"failed\" : " + check;
            }
            view.runJavaScript(check, function(result) {
                if (result === "failed" && readyPoll.running) {
                    readyPoll.stop();
                    console.log("Page reported a startup failure, reloading in " + failReload.interval + " ms");
                    window.contentReady = false;
                    failReload.view = readyPoll.view;
                    failReload.start();
                } else if (result && readyPoll.running) {
                    readyPoll.stop();
                    console.log("Page ready, removing splash in " + readyDelay.interval + " ms");
                    if (splashLoader.item) {
                        splashLoader.item.runJavaScript("window.splash && window.splash.settle && window.splash.settle()");
                    }
                    readyDelay.start();
                }
            });
        }
    }

    Timer {
        id: failReload
        property var view: null
        interval: 2000
        onTriggered: {
            // Also after splashTimeout: skipping this reload would leave the
            // splash up forever, as nothing else would show the page again.
            if (view) {
                view.reloadAndBypassCache();
            }
        }
    }

    Timer {
        id: readyDelay
        interval: 0
        onTriggered: {
            // Startup is done: from here on a failure must show the error page,
            // not a black screen until splashTimeout.
            window.splashBooting = false;
            splashTimeout.stop();
            window.removeSplash();
        }
    }

    Timer {
        id: mainLoadTimer
        onTriggered: {
            if (webView.url.toString() === "") {
                console.log("Loading " + webView.primaryUrl);
                webView.url = webView.primaryUrl;
            }
        }
    }

    Timer {
        id: splashRetry
        interval: 2000
        onTriggered: {
            webView.loadStage = 0;
            if (webView.url == webView.primaryUrl) {
                webView.reloadAndBypassCache();
            } else {
                webView.url = webView.primaryUrl;
            }
        }
    }

    Timer {
        id: splashTimeout
        interval: 240000
        onTriggered: {
            console.log("Splash timeout reached, resuming normal error handling");
            window.splashBooting = false;
            if (window.contentReady) {
                window.removeSplash();
            }
        }
    }

    // Periodically re-checks whether HTTPS has become reachable again while
    // the HTTP fallback is what's actually on screen.
    Timer {
        id: httpsRecoveryTimer
        interval: 30000
        repeat: true
        running: webView.loadStage === 1
        onTriggered: {
            console.log("Checking whether HTTPS is available again...");
            webView.reloadAndBypassCache();
        }
    }

    // Grace period after HTTPS recovers before the HTTP fallback renderer is
    // actually torn down. Lets a flappy connection fall back to HTTP again
    // instantly (reusing the warm renderer) instead of paying process
    // spin-up cost on every blip.
    Timer {
        id: httpsStabilityTimer
        interval: 300000 // 5 minutes
        repeat: false
        onTriggered: {
            if (webView.loadStage === 0) {
                console.log("HTTPS stable for grace period, releasing HTTP fallback renderer");
                httpFallbackLoader.active = false;
            }
        }
    }

    Timer {
        id: reloader
        interval: 0
        onTriggered: {
            if (webView.errorLoading) {
                webView.loadStage = 0;
                if (webView.url == webView.primaryUrl) {
                    webView.reloadAndBypassCache();
                } else {
                    webView.url = webView.primaryUrl;
                }
            }
        }

        function start() {
            this.running = this.interval > 0;
        }
    }

    Component.onCompleted: {
        var xhr = new XMLHttpRequest();
        let conf = "file:" + (Qt.application.arguments.slice(1).find(arg => !arg.startsWith("--")) || "settings.json");
        console.log("Loading configuration from '" + conf + "'");
        xhr.open("GET", conf);
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                if (xhr.responseText.trim().length != 0) {
                    try {
                        var settings = JSON.parse(xhr.responseText);

                        if (typeof settings["RestartTimeout"] != "undefined") {
                            restartTimer.interval = parseInt(settings["RestartTimeout"]);
                        }

                        if (typeof settings["URL"] != "undefined") {
                            webView.primaryUrl = settings["URL"];
                        }

                        if (typeof settings["BootSplashSignal"] != "undefined") {
                            window.bootSplashSignal = settings["BootSplashSignal"];
                        }
                        if (typeof settings["BootSplashDelay"] != "undefined") {
                            bootSplashDelay.interval = settings["BootSplashDelay"];
                        }
                        if (typeof settings["FallbackToHttp"] != "undefined") {
                            webView.fallbackToHttp = settings["FallbackToHttp"];
                        }

                        if (typeof settings["HttpsRecoveryInterval"] != "undefined") {
                            httpsRecoveryTimer.interval = parseInt(settings["HttpsRecoveryInterval"]);
                        }

                        if (typeof settings["HttpsStabilityInterval"] != "undefined") {
                            httpsStabilityTimer.interval = parseInt(settings["HttpsStabilityInterval"]);
                        }

                        for (var key in settings["WebEngineSettings"]) {
                            if (typeof webView.settings[key] == "undefined") {
                                console.error("Invalid settings property: " + key);
                                continue;
                            }

                            webView.settings[key] = settings["WebEngineSettings"][key];
                        }

                        if (typeof settings["SplashScreen"] != "undefined") {
                            splash.source = settings["SplashScreen"];
                        }

                        if (typeof settings["SplashTimeout"] != "undefined") {
                            splashTimeout.interval = parseInt(settings["SplashTimeout"]);
                        }

                        if (typeof settings["SplashLoadDelay"] != "undefined") {
                            window.splashLoadDelay = parseInt(settings["SplashLoadDelay"]);
                        }

                        if (typeof settings["SplashReadyDelay"] != "undefined") {
                            readyDelay.interval = parseInt(settings["SplashReadyDelay"]);
                        }

                        if (typeof settings["SplashReadyCheck"] != "undefined") {
                            window.splashReadyCheck = settings["SplashReadyCheck"];
                        }
                        if (typeof settings["SplashFailCheck"] != "undefined") {
                            window.splashFailCheck = settings["SplashFailCheck"];
                        }

                        if (typeof settings["SplashURL"] != "undefined") {
                            splashLoader.url = settings["SplashURL"];
                            splashLoader.active = true;
                            window.splashBooting = true;
                            splashTimeout.start();
                        }

                        if (typeof settings["ErrorURL"] != "undefined") {
                            webViewException.url = settings["ErrorURL"];
                            webView.settings.errorPageEnabled = false
                            webViewException.settings.errorPageEnabled = false
                        }

                        if (typeof settings["RetryInterval"] != "undefined") {
                            reloader.interval = parseInt(settings["RetryInterval"]);
                        }

                        if (typeof settings["DisableContextMenu"] != "undefined") {
                            webView.disableContextMenu = settings["DisableContextMenu"];
                        }
                    } catch (e) {
                        console.error("Failed to parse settings file: " + e)
                    }
                }
                if (splashLoader.active && window.splashLoadDelay > 0) {
                    mainLoadTimer.interval = window.splashLoadDelay + 10000;
                    mainLoadTimer.start();
                } else if (webView.primaryUrl.toString() !== "") {
                    webView.url = webView.primaryUrl;
                }
                window.showAfterBootSplash();
            }
        }

        xhr.send();
    }

    Image {
        id: splash
        anchors.fill: parent
        visible: false

        onStatusChanged: {
            if (status === Image.Ready && !window.contentReady) {
                visible = true;
            }
        }
    }

    Image {
        id: fallbackIndicator
        source: "qrc:/icons/warning.svg"
        width: 32
        height: 32
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.margins: 20
        visible: webView.loadStage === 1 && !splashLoader.active
        z: 10
    }

    Timer {
        id: visibilityFallback
        interval: 3000
        running: true
        onTriggered: window.visibility = Window.FullScreen
    }

    property string bootSplashSignal: ""

    function showAfterBootSplash() {
        visibilityFallback.stop();
        if (bootSplashSignal === "") {
            window.visibility = Window.FullScreen;
            return;
        }
        var check = new XMLHttpRequest();
        check.onreadystatechange = function() {
            if (check.readyState !== XMLHttpRequest.DONE)
                return;
            if (check.status === 200 || check.responseText !== "") {
                window.visibility = Window.FullScreen;
                return;
            }
            var put = new XMLHttpRequest();
            put.open("PUT", "file://" + bootSplashSignal);
            put.send("1");
            console.log("Boot splash handover, showing window in " + bootSplashDelay.interval + " ms");
            bootSplashDelay.start();
        };
        check.open("GET", "file://" + bootSplashSignal);
        check.send();
    }

    Timer {
        id: bootSplashDelay
        interval: 900
        onTriggered: window.visibility = Window.FullScreen
    }

    Timer {
        id: restartTimer
        interval: 60000 * 3 // 3 minutes

        onTriggered: Browser.restart()

        function start() {
            this.running = this.interval > 0;
        }
    }
}