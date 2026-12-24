# Qt Kiosk Browser

The _Qt Kiosk Browser_ provides a simple browser which offers a nice set of features for use on a Kiosk device. It supports:

* Out of box screen saver
* Virtual Keyboard
* Highly configurable

Below is a screenshot of it showing the Qt website:

<p align="center">
    <img align="center" src="screenshot.png" height="480px"/>
</p>

## Settings

The settings file must be a JSON file.

### Available settings

#### ScreenSaverTimeout

Enter in screen saving mode after X milliseconds (0 to disable).

Defaults to 20 minutes.

#### RestartTimeout

After entering in screen saving mode, restart browser after X milliseconds (0 to disable).

Defaults to 3 minutes

#### WebEngineSettings

Configure browser properties and generic attributes, such as JavaScript support, focus behavior, and access to remote content.

Se all available properties at: https://doc.qt.io/qt-5.11/qml-qtwebengine-webenginesettings.html#properties

Example:

```json
{
    "ScreenSaverTimeout": 10000,
    "RestartTimeout": 2000,

    "WebEngineSettings": {
        "javascriptEnabled": false
    }
}
```

#### SplashScreen

Image shown until the page (or the `SplashURL` page) has painted its first frame, e.g. `file:/usr/share/fancom/logo.png`.

#### SplashURL

Web page shown during startup, on top of the main URL, while the main URL is loading or retried. The `SplashScreen` image stays on top until the splash page has painted; a splash page can delay that by setting `window.splash.ready = false` and later `true`. When the main page has loaded, the splash page fades out and is unloaded. Load failures do not show the error page while the splash page is up.

#### SplashReadyCheck

JavaScript expression evaluated in the main page after it has painted. The `SplashURL` page stays on screen until it is true, e.g. until the application has left its own loading state. Without it, the splash page is removed as soon as the main page has painted.

#### SplashLoadDelay

Milliseconds after the `SplashURL` page has painted before the main URL starts loading, so the splash animation can start without competing with the page load.

Defaults to 0 (load immediately).

#### SplashReadyDelay

Milliseconds to keep the `SplashURL` page on screen after `SplashReadyCheck` became true, e.g. to let the page load its remaining content. At that moment the browser calls `window.splash.settle()` in the splash page, if it exists, so it can switch to a lighter animation while the main page is busy.

Defaults to 0.

#### SplashFailCheck

JavaScript expression evaluated together with `SplashReadyCheck`. When it is true, the page failed to start (for example an error screen of the web application); the browser reloads it after 2 seconds while the splash stays on screen.

Not set by default.

#### SplashTimeout

After X milliseconds of showing `SplashURL`, load failures show the error page again and a loaded page is shown even if `SplashReadyCheck` is not yet true.

Defaults to 4 minutes.

#### BootSplashSignal

Path of a file the browser creates just before its window is shown for the first time, so a boot splash (psplash) can finish its progress bar and fade it out. The window is then shown after `BootSplashDelay`. If the file already exists, for example after a browser restart, the window is shown immediately.

Not set by default.

#### BootSplashDelay

Milliseconds between creating `BootSplashSignal` and showing the window.

Defaults to 900.

Example:

```json
{
    "URL": "https://192.168.138.1",
    "SplashScreen": "file:/usr/share/fancom/logo.png",
    "SplashURL": "file:///usr/share/fancom/splash.html"
}
```
