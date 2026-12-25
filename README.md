# Notch Clock

A tiny macOS app that shows the time on the left of the MacBook notch and the battery level on the right.

<img width="1513" height="982" alt="SCR-20261222-sqhm" src="https://github.com/user-attachments/assets/d4062d1b-1c00-403b-8212-a31d3719f451" />

## Install

You need an Apple silicon MacBook with a notch, running macOS 13 or later.

1. Download **[Notch-Clock.zip](https://github.com/TawfiqAbubaker/notch-clock/releases/latest/download/Notch-Clock.zip)** and unzip it.
2. Move **Notch Clock.app** to your Applications folder and open it.
3. macOS will block it the first time, because the app isn't notarized by Apple. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. You only need to do this once.

To start it automatically, add it in **System Settings → General → Login Items**.

## Use

- **Hide:** move the pointer over the strip. It comes back when you move away.
- **Quit:** hold **⌥ Option** while moving onto the strip, then right-click and choose **Quit Notch Clock**. There is no Dock icon.

## Build it yourself

This needs Apple's Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/TawfiqAbubaker/notch-clock.git
cd notch-clock
./build.sh
open "Notch Clock.app"
```

To change the look, edit `wingWidth` and `stripOpacity` at the top of `main.swift`, then build again.
